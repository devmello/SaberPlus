import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/audio/audio_recording.dart';
import 'package:saber/data/audio/whisper/log_mel.dart';
import 'package:saber/data/audio/whisper/whisper.dart';
import 'package:saber/data/audio/whisper/whisper_model.dart';
import 'package:saber/data/math/onnx_runtime.dart';

/// News from a transcription.
sealed class TranscriptionEvent {
  const new();
}

/// Another window is done.
class TranscriptionProgress extends TranscriptionEvent {
  const new({required this.segments, required this.upTo, required this.total});

  /// The window's segments, after the ones already sent.
  final List<TranscriptSegment> segments;

  /// How far transcription got.
  final Duration upTo;

  /// The length of the audio.
  final Duration total;
}

class TranscriptionDone extends TranscriptionEvent {
  const new();
}

class TranscriptionFailed extends TranscriptionEvent {
  const new(this.message);

  final String message;
}

/// Transcribes audio with Whisper and ONNX Runtime, in a background
/// isolate. Nothing leaves the device.
///
/// The audio is read in 30 s windows from a file of 16-bit little-endian
/// PCM (see `AudioDecoding`), so long recordings don't fill the memory.
abstract final class WhisperTranscriber {
  /// Whether this device can run the model. Only the Android app
  /// ships ONNX Runtime.
  static final bool isSupported =
      Platform.isAndroid && OnnxRuntime.isAvailable();

  /// Threads for ONNX Runtime: some cores stay free for the UI, since
  /// this runs while the user writes.
  static int get defaultThreads =>
      max(1, min(3, Platform.numberOfProcessors ~/ 2));

  /// Transcribes [pcmPath] from [from]. Cancelling the subscription stops
  /// after the current decoding step and frees the model.
  static Stream<TranscriptionEvent> transcribe({
    required String pcmPath,
    required int sampleRate,
    required int channels,
    required String modelDirectory,
    Duration from = Duration.zero,
    String? libraryPath,
    int? threads,
  }) {
    late final StreamController<TranscriptionEvent> controller;
    final cancelFlag = calloc<Int32>();
    ReceivePort? port;
    var freed = false;
    void free() {
      if (freed) return;
      freed = true;
      port?.close();
      calloc.free(cancelFlag);
    }

    controller = StreamController(
      onListen: () async {
        port = ReceivePort();
        final exitPort = ReceivePort();
        port!.listen((message) {
          if (message is TranscriptionEvent && !controller.isClosed) {
            controller.add(message);
          }
        });
        exitPort.listen((_) {
          exitPort.close();
          free();
          if (!controller.isClosed) controller.close();
        });
        try {
          await Isolate.spawn(
            _run,
            _Request(
              sendPort: port!.sendPort,
              cancelFlag: cancelFlag.address,
              pcmPath: pcmPath,
              sampleRate: sampleRate,
              channels: channels,
              modelDirectory: modelDirectory,
              fromMilliseconds: from.inMilliseconds,
              libraryPath: libraryPath,
              threads: threads ?? defaultThreads,
            ),
            onExit: exitPort.sendPort,
            debugName: 'whisper',
          );
        } catch (e) {
          exitPort.close();
          free();
          controller
            ..add(TranscriptionFailed('$e'))
            ..close();
        }
      },
      onCancel: () {
        // The isolate frees the model and exits; the flag is freed then.
        if (!freed) cancelFlag.value = 1;
      },
    );
    return controller.stream;
  }

  static Future<void> _run(_Request request) async {
    final send = request.sendPort.send;
    final cancelled = Pointer<Int32>.fromAddress(request.cancelFlag);
    bool isCancelled() => cancelled.value != 0;

    OnnxRuntime? runtime;
    OrtSession? encoder, decoder;
    PcmReader? audio;
    try {
      runtime = OnnxRuntime.open(request.libraryPath);
      final directory = request.modelDirectory;
      encoder = runtime.openSession(
        p.join(directory, WhisperModel.encoder.name),
        threads: request.threads,
      );
      decoder = runtime.openSession(
        p.join(directory, WhisperModel.decoder.name),
        threads: request.threads,
      );
      final tokenizer = WhisperTokenizer.fromJson(
        File(p.join(directory, WhisperModel.vocab.name)).readAsStringSync(),
      );
      final backend = OrtWhisperBackend(
        runtime,
        encoder: encoder,
        decoder: decoder,
        layers: WhisperModel.layers,
        heads: WhisperModel.heads,
      );
      audio = PcmReader.open(
        request.pcmPath,
        sampleRate: request.sampleRate,
        channels: request.channels,
      );
      transcribePcm(
        audio,
        backend,
        tokenizer,
        from: Duration(milliseconds: request.fromMilliseconds),
        isCancelled: isCancelled,
        onProgress: send,
      );
      if (!isCancelled()) send(const TranscriptionDone());
    } on OnnxRuntimeException catch (e) {
      send(TranscriptionFailed(e.message));
    } on FileSystemException catch (e) {
      send(TranscriptionFailed(e.message));
    } catch (e) {
      send(TranscriptionFailed('$e'));
    } finally {
      audio?.close();
      encoder?.close();
      decoder?.close();
      runtime?.close();
    }
  }
}

/// Transcribes [audio] window by window, like OpenAI's `transcribe`.
void transcribePcm<H, S>(
  PcmReader audio,
  WhisperBackend<H, S> backend,
  WhisperTokenizer tokenizer, {
  Duration from = Duration.zero,
  bool Function()? isCancelled,
  required void Function(TranscriptionProgress) onProgress,
}) {
  const rate = WhisperLogMel.sampleRate;
  final total = audio.length;
  final totalDuration = Duration(milliseconds: total * 1000 ~/ rate);
  var seek = min(from.inMilliseconds * rate ~/ 1000, total);
  int? language;
  while (seek < total) {
    if (isCancelled?.call() ?? false) return;
    final window = audio.read(
      seek,
      min(WhisperLogMel.windowSamples, total - seek),
    );
    // Whisper writes "Thank you." for silence, and is sure of it, so a
    // silent window isn't decoded at all.
    final result = hasSound(window)
        ? decodeWhisperWindow(
            backend,
            WhisperLogMel.compute(window),
            language: language,
            isCancelled: isCancelled,
          )
        : null;
    // A cancelled window is incomplete: it's done again next time.
    if (isCancelled?.call() ?? false) return;

    final WhisperWindowSegments split;
    if (result == null ||
        result.isSilent ||
        isNoiseLoop(result, tokenizer.decode(result.tokens))) {
      split = WhisperWindowSegments(const [], window.length);
    } else {
      language ??= result.language;
      split = splitWhisperWindow(
        result.tokens,
        offset: Duration(milliseconds: seek * 1000 ~/ rate),
        samples: window.length,
        tokenizer: tokenizer,
      );
    }
    seek = min(seek + split.advance, total);
    onProgress(
      TranscriptionProgress(
        segments: split.segments,
        upTo: Duration(milliseconds: seek * 1000 ~/ rate),
        total: totalDuration,
      ),
    );
  }
}

/// Whether any 100 ms of [samples] is louder than about -50 dBFS, which
/// speech is, even from across a room, and a quiet room isn't.
bool hasSound(Float32List samples) {
  const frame = WhisperLogMel.sampleRate ~/ 10;
  const threshold = 0.003;
  for (var start = 0; start < samples.length; start += frame) {
    final end = min(start + frame, samples.length);
    var sum = 0.0;
    for (var i = start; i < end; i++) {
      sum += samples[i] * samples[i];
    }
    if (sum / (end - start) >= threshold * threshold) return true;
  }
  return false;
}

/// Whether [window] is Whisper going round in circles over noise: it
/// doubts there's speech, and its [text] repeats itself (like OpenAI's
/// no_speech_threshold and compression_ratio_threshold).
bool isNoiseLoop(WhisperWindow window, String text) {
  if (window.noSpeechProbability <= 0.6 || text.isEmpty) return false;
  final bytes = utf8.encode(text);
  return bytes.length / zlib.encode(bytes).length > 2.4;
}

/// Reads 16-bit little-endian PCM as 16 kHz mono, mixing channels down
/// and resampling if needed.
class PcmReader {
  new _(this._file, {required this.sampleRate, required this.channels})
    : _frames = _file.lengthSync() ~/ (2 * channels);

  factory open(String path, {required int sampleRate, required int channels}) {
    if (sampleRate <= 0 || channels <= 0) {
      throw FileSystemException('Unsupported audio format', path);
    }
    return PcmReader._(
      File(path).openSync(),
      sampleRate: sampleRate,
      channels: channels,
    );
  }

  final RandomAccessFile _file;
  final int sampleRate;
  final int channels;
  final int _frames;

  static const _rate = WhisperLogMel.sampleRate;

  /// Zero crossings of the resampling filter on each side.
  static const _taps = 16;

  /// The number of 16 kHz samples.
  int get length => _frames * _rate ~/ sampleRate;

  /// [count] 16 kHz samples from [start], between -1 and 1.
  Float32List read(int start, int count) {
    if (sampleRate == _rate) return _readMono(start, count);

    final ratio = sampleRate / _rate;
    // Low-pass at the lower of the two Nyquist frequencies.
    final cutoff = min(1.0, 1 / ratio);
    final halfWidth = (_taps / cutoff).ceil();
    final first = max(0, (start * ratio).floor() - halfWidth);
    final last = min(_frames, ((start + count) * ratio).ceil() + halfWidth);
    final source = _readMono(first, last - first);

    final output = Float32List(count);
    for (var n = 0; n < count; n++) {
      final center = (start + n) * ratio - first;
      final from = max(0, (center - halfWidth).ceil());
      final to = min(source.length - 1, (center + halfWidth).floor());
      var sum = 0.0;
      for (var k = from; k <= to; k++) {
        final t = (k - center) * cutoff;
        final window = 0.5 + 0.5 * cos(pi * (k - center) / halfWidth);
        final sinc = t == 0 ? 1.0 : sin(pi * t) / (pi * t);
        sum += source[k] * cutoff * sinc * window;
      }
      output[n] = sum;
    }
    return output;
  }

  /// [count] frames from [start] at the file's rate, mixed down to mono.
  Float32List _readMono(int start, int count) {
    count = max(0, min(count, _frames - start));
    final output = Float32List(count);
    if (count == 0) return output;
    _file.setPositionSync(start * 2 * channels);
    final bytes = _file.readSync(count * 2 * channels);
    final samples = ByteData.sublistView(bytes);
    final frames = bytes.length ~/ (2 * channels);
    for (var i = 0; i < frames; i++) {
      var sum = 0;
      for (var c = 0; c < channels; c++) {
        sum += samples.getInt16((i * channels + c) * 2, Endian.little);
      }
      output[i] = sum / (channels * 32768);
    }
    return output;
  }

  void close() => _file.closeSync();
}

class _Request {
  const new({
    required this.sendPort,
    required this.cancelFlag,
    required this.pcmPath,
    required this.sampleRate,
    required this.channels,
    required this.modelDirectory,
    required this.fromMilliseconds,
    required this.libraryPath,
    required this.threads,
  });

  final SendPort sendPort;

  /// The address of an Int32 that becomes 1 to cancel.
  final int cancelFlag;
  final String pcmPath;
  final int sampleRate;
  final int channels;
  final String modelDirectory;
  final int fromMilliseconds;
  final String? libraryPath;
  final int threads;
}
