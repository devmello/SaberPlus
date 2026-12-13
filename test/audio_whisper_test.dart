import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/audio/audio_recording.dart';
import 'package:saber/data/audio/whisper/log_mel.dart';
import 'package:saber/data/audio/whisper/whisper.dart';
import 'package:saber/data/audio/whisper/whisper_model.dart';
import 'package:saber/data/audio/whisper/whisper_transcriber.dart';
import 'package:saber/data/math/onnx_runtime.dart';

/// Set these to run the real model: onnxruntime.dll from the Python
/// onnxruntime package, a folder with [WhisperModel.files] (named as on
/// the device), 16 kHz mono s16le audio, and the output of
/// test/audio_fixtures/whisper_reference.py for that audio.
final _library = Platform.environment['SABER_ONNXRUNTIME'];
final _modelDirectory = Platform.environment['SABER_WHISPER_MODEL'];
final _audio = Platform.environment['SABER_WHISPER_AUDIO'];
final _reference = Platform.environment['SABER_WHISPER_REFERENCE'];

/// The signal test/audio_fixtures/whisper_log_mel.json was made from
/// with Hugging Face's WhisperFeatureExtractor (make_whisper_log_mel.py).
Float32List _syntheticSignal(int length) {
  final samples = Float32List(length);
  var state = 12345;
  for (var i = 0; i < length; i++) {
    final t = i / 16000;
    state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
    final noise = (state / 2147483648.0 - 0.5) * 0.02;
    var x = 0.3 * sin(2 * pi * 440 * t);
    if (t < 3) x += 0.2 * sin(2 * pi * (200 + 300 * t) * t);
    x += 0.05 * sin(2 * pi * 3100 * t + 0.5) + noise;
    samples[i] = x;
  }
  return samples;
}

const _ts = WhisperTokens.firstTimestamp;

/// Text tokens of [_tokenizer] (not in [WhisperTokens.suppressed]).
const _hello = 100, _world = 101, _cafe = 102;

final _tokenizer = WhisperTokenizer({
  'Hello': _hello,
  'Ġworld': _world,
  'ĠcafÃ©': _cafe,
});

/// Says [script] after the prompt, then ends.
class _ScriptedBackend implements WhisperBackend<int, List<int>> {
  new(this.script, {this.noSpeech = -10});

  final List<int> script;

  /// The logit of no-speech at the first step.
  final double noSpeech;

  var encoded = 0, released = 0;
  final prompts = <List<int>>[];

  @override
  int encode(Float32List features) {
    expect(features, hasLength(WhisperLogMel.melBins * WhisperLogMel.frames));
    return encoded++;
  }

  @override
  (Float32List, List<int>) decode(int token, int encoded, List<int>? cache) {
    final history = [...?cache, token];
    final logits = Float32List(WhisperTokens.vocabSize)
      ..fillRange(0, WhisperTokens.vocabSize, -10);
    if (history.length == 1) {
      logits[WhisperTokens.firstLanguage + 1] = 5;
      logits[WhisperTokens.noSpeech] = noSpeech;
    } else if (history.length >= 3) {
      if (history.length == 3) prompts.add(history);
      final index = history.length - 3;
      logits[index < script.length ? script[index] : WhisperTokens.endOfText] =
          10;
    }
    return (logits, history);
  }

  @override
  void releaseEncoded(int encoded) => released++;

  @override
  void releaseCache(List<int> cache) {}
}

void main() {
  group('WhisperLogMel', () {
    test('matches Hugging Face WhisperFeatureExtractor', () {
      final fixture = jsonDecode(
        File('test/audio_fixtures/whisper_log_mel.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final features = WhisperLogMel.compute(
        _syntheticSignal(fixture['length'] as int),
      );
      expect(features.length, WhisperLogMel.melBins * WhisperLogMel.frames);

      final frames = (fixture['frames'] as List).cast<int>();
      final values = fixture['values'] as List;
      var worst = 0.0;
      for (var f = 0; f < frames.length; f++) {
        final expected = (values[f] as List).cast<num>();
        for (var m = 0; m < WhisperLogMel.melBins; m++) {
          final actual = features[m * WhisperLogMel.frames + frames[f]];
          worst = max(worst, (actual - expected[m]).abs());
        }
      }
      expect(worst, lessThan(1e-4));

      var sum = 0.0;
      for (final value in features) {
        sum += value;
      }
      expect(sum / features.length, closeTo(fixture['mean'] as num, 1e-5));
    });

    test('pads short audio with silence', () {
      final features = WhisperLogMel.compute(Float32List(0));
      // All silence: every value is the floor, (log10(1e-10) + 4) / 4.
      expect(features.every((v) => (v - -1.5).abs() < 1e-6), isTrue);
    });
  });

  group('WhisperTokenizer', () {
    test('decodes byte-level BPE and skips special tokens', () {
      expect(
        _tokenizer.decode([
          WhisperTokens.startOfTranscript,
          _ts,
          _hello,
          _world,
          _cafe,
          _ts + 50,
          WhisperTokens.endOfText,
        ]),
        'Hello world café',
      );
    });
  });

  group('applyWhisperTimestampRules', () {
    /// Text is much likelier than timestamps.
    Float32List flat() => Float32List(WhisperTokens.vocabSize)
      ..fillRange(0, WhisperTokens.vocabSize, -20)
      ..[_hello] = 100
      ..[WhisperTokens.endOfText] = 50;
    bool allowed(Float32List logits, int token) => logits[token].isFinite;

    test('starts with a timestamp no later than 1 s', () {
      final logits = flat();
      applyWhisperTimestampRules(logits, []);
      expect(allowed(logits, _hello), isFalse);
      expect(allowed(logits, _ts), isTrue);
      expect(allowed(logits, _ts + 50), isTrue);
      expect(allowed(logits, _ts + 51), isFalse);
      expect(allowed(logits, WhisperTokens.endOfText), isFalse);
      expect(allowed(logits, WhisperTokens.noTimestamps), isFalse);
    });

    test('pairs timestamps and never goes back', () {
      // After text, any later timestamp (or text) may come.
      var logits = flat();
      applyWhisperTimestampRules(logits, [_ts + 10, _hello]);
      expect(allowed(logits, _ts + 10), isFalse);
      expect(allowed(logits, _ts + 11), isTrue);
      expect(allowed(logits, _world), isTrue);

      // A closing timestamp: the next is a timestamp or the end.
      logits = flat();
      applyWhisperTimestampRules(logits, [_ts, _hello, _ts + 10]);
      expect(allowed(logits, _hello), isFalse);
      expect(allowed(logits, WhisperTokens.endOfText), isTrue);
      expect(allowed(logits, _ts + 10), isTrue);
      expect(allowed(logits, _ts + 9), isFalse);

      // A pair: text comes next.
      logits = flat();
      applyWhisperTimestampRules(logits, [_ts, _hello, _ts + 10, _ts + 10]);
      expect(allowed(logits, _hello), isTrue);
      expect(allowed(logits, _ts + 20), isFalse);
    });

    test('forces a timestamp when timestamps are likelier', () {
      final logits = Float32List(WhisperTokens.vocabSize)
        ..fillRange(_ts, WhisperTokens.vocabSize, 1)
        ..[_hello] = 3;
      applyWhisperTimestampRules(logits, [_ts, _hello]);
      expect(allowed(logits, _hello), isFalse);
    });
  });

  group('splitWhisperWindow', () {
    test('splits at timestamps', () {
      final split = splitWhisperWindow(
        [_ts, _hello, _ts + 10, _ts + 10, _world, _ts + 25],
        offset: const Duration(seconds: 30),
        samples: 480000,
        tokenizer: _tokenizer,
      );
      expect(split.segments, const [
        TranscriptSegment(
          Duration(milliseconds: 30000),
          Duration(milliseconds: 30200),
          'Hello',
        ),
        TranscriptSegment(
          Duration(milliseconds: 30200),
          Duration(milliseconds: 30500),
          'world',
        ),
      ]);
      expect(split.advance, 480000);
    });

    test('starts the next window at the last complete segment', () {
      final split = splitWhisperWindow(
        [_ts, _hello, _ts + 10, _ts + 10, _world],
        offset: Duration.zero,
        samples: 480000,
        tokenizer: _tokenizer,
      );
      expect(split.segments.map((s) => s.text), ['Hello']);
      expect(split.advance, 10 * 320);
    });

    test('makes one segment without timestamp pairs', () {
      final split = splitWhisperWindow(
        [_ts, _hello, _world],
        offset: Duration.zero,
        samples: 16000 * 3,
        tokenizer: _tokenizer,
      );
      expect(split.segments, const [
        TranscriptSegment(Duration.zero, Duration(seconds: 3), 'Hello world'),
      ]);
      expect(split.advance, 16000 * 3);
    });
  });

  group('decodeWhisperWindow', () {
    test('detects the language and decodes greedily', () {
      final backend = _ScriptedBackend([_ts, _hello, _world, _ts + 30]);
      final result = decodeWhisperWindow(
        backend,
        Float32List(WhisperLogMel.melBins * WhisperLogMel.frames),
      );
      expect(result.language, WhisperTokens.firstLanguage + 1);
      expect(backend.prompts.single, [
        WhisperTokens.startOfTranscript,
        WhisperTokens.firstLanguage + 1,
        WhisperTokens.transcribe,
      ]);
      expect(result.tokens, [_ts, _hello, _world, _ts + 30]);
      expect(result.isSilent, isFalse);
      expect(result.averageLogProbability, closeTo(0, 0.01));
      expect(backend.released, 1);
    });

    test('measures how likely silence is', () {
      final result = decodeWhisperWindow(
        _ScriptedBackend(const [], noSpeech: 20),
        Float32List(WhisperLogMel.melBins * WhisperLogMel.frames),
      );
      expect(result.noSpeechProbability, greaterThan(0.99));
    });
  });

  group('transcribePcm', () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('saber_audio'));
    tearDown(() => directory.deleteSync(recursive: true));

    /// [frames] of a steady -30 dBFS, or of silence if [silent].
    File pcm(int frames, {int channels = 1, bool silent = false}) {
      final bytes = ByteData(frames * channels * 2);
      if (!silent) {
        for (var i = 0; i < frames * channels; i++) {
          bytes.setInt16(i * 2, 1036, Endian.little);
        }
      }
      return File(p.join(directory.path, 'audio.pcm'))
        ..writeAsBytesSync(bytes.buffer.asUint8List());
    }

    test('moves through the audio window by window', () {
      // 40 s: one full window, then the 10 s left.
      final reader = PcmReader.open(
        pcm(16000 * 40).path,
        sampleRate: 16000,
        channels: 1,
      );
      addTearDown(reader.close);
      final backend = _ScriptedBackend([_ts, _hello, _ts + 50]);
      final events = <TranscriptionProgress>[];
      transcribePcm(reader, backend, _tokenizer, onProgress: events.add);
      expect(events.map((e) => e.upTo), const [
        Duration(seconds: 30),
        Duration(seconds: 40),
      ]);
      expect(events.expand((e) => e.segments), const [
        TranscriptSegment(Duration.zero, Duration(seconds: 1), 'Hello'),
        TranscriptSegment(
          Duration(seconds: 30),
          Duration(seconds: 31),
          'Hello',
        ),
      ]);
      expect(events.first.total, const Duration(seconds: 40));
      // The language is detected once.
      expect(backend.prompts, hasLength(2));
    });

    test('resumes from where it stopped', () {
      final reader = PcmReader.open(
        pcm(16000 * 40).path,
        sampleRate: 16000,
        channels: 1,
      );
      addTearDown(reader.close);
      final events = <TranscriptionProgress>[];
      transcribePcm(
        reader,
        _ScriptedBackend([_ts, _hello, _ts + 50]),
        _tokenizer,
        from: const Duration(seconds: 30),
        onProgress: events.add,
      );
      expect(events.single.segments.single.start, const Duration(seconds: 30));
    });

    test('stops when cancelled', () {
      final reader = PcmReader.open(
        pcm(16000 * 40).path,
        sampleRate: 16000,
        channels: 1,
      );
      addTearDown(reader.close);
      final events = <TranscriptionProgress>[];
      transcribePcm(
        reader,
        _ScriptedBackend([_ts, _hello, _ts + 50]),
        _tokenizer,
        isCancelled: () => true,
        onProgress: events.add,
      );
      expect(events, isEmpty);
    });

    test("doesn't decode silence", () {
      final reader = PcmReader.open(
        pcm(16000 * 40, silent: true).path,
        sampleRate: 16000,
        channels: 1,
      );
      addTearDown(reader.close);
      final backend = _ScriptedBackend([_ts, _hello, _ts + 50]);
      final events = <TranscriptionProgress>[];
      transcribePcm(reader, backend, _tokenizer, onProgress: events.add);
      expect(events.map((e) => e.upTo), const [
        Duration(seconds: 30),
        Duration(seconds: 40),
      ]);
      expect(events.expand((e) => e.segments), isEmpty);
      expect(backend.encoded, 0);
    });

    test('drops a loop the model thinks is noise', () {
      final reader = PcmReader.open(
        pcm(16000 * 20).path,
        sampleRate: 16000,
        channels: 1,
      );
      addTearDown(reader.close);
      final events = <TranscriptionProgress>[];
      transcribePcm(
        reader,
        _ScriptedBackend([
          for (var i = 0; i < 20; i++) ...[
            _ts + i * 50,
            _hello,
            _ts + i * 50 + 50,
          ],
        ], noSpeech: 10),
        _tokenizer,
        onProgress: events.add,
      );
      expect(events.single.upTo, const Duration(seconds: 20));
      expect(events.single.segments, isEmpty);
    });
  });

  group('hasSound', () {
    test('is false for silence and a quiet room', () {
      expect(hasSound(Float32List(16000)), isFalse);
      // -70 dBFS, like the emulator's microphone
      expect(
        hasSound(Float32List(16000)..fillRange(0, 16000, 0.0003)),
        isFalse,
      );
    });

    test('is true for 100 ms of sound', () {
      expect(
        hasSound(Float32List(16000 * 30)..fillRange(16000, 17600, 0.01)),
        isTrue,
      );
    });
  });

  group('isNoiseLoop', () {
    WhisperWindow window(double noSpeech) => WhisperWindow(
      tokens: const [],
      language: WhisperTokens.firstLanguage,
      noSpeechProbability: noSpeech,
      averageLogProbability: -0.2,
    );
    final loop = List.filled(20, ' Thank you.').join();

    test('is true for a repeated phrase the model doubts', () {
      expect(isNoiseLoop(window(0.74), loop), isTrue);
    });

    test('keeps speech the model is sure of, even if it repeats', () {
      expect(isNoiseLoop(window(0.1), loop), isFalse);
    });

    test("keeps text that doesn't repeat", () {
      expect(
        isNoiseLoop(window(0.74), ' The mitochondria is the powerhouse.'),
        isFalse,
      );
    });
  });

  group('PcmReader', () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('saber_audio'));
    tearDown(() => directory.deleteSync(recursive: true));

    /// [seconds] of a 1 kHz sine at [rate] Hz, the same in every channel.
    String sine(int rate, int channels, {double seconds = 1}) {
      final frames = (rate * seconds).round();
      final data = ByteData(frames * channels * 2);
      for (var i = 0; i < frames; i++) {
        final value = (16384 * sin(2 * pi * 1000 * i / rate)).round();
        for (var c = 0; c < channels; c++) {
          data.setInt16((i * channels + c) * 2, value, Endian.little);
        }
      }
      final file = File(p.join(directory.path, '$rate-$channels.pcm'))
        ..writeAsBytesSync(data.buffer.asUint8List());
      return file.path;
    }

    void expectSine(Float32List samples) {
      // Skip the edges, where the filter runs out of input.
      for (var n = 100; n < samples.length - 100; n++) {
        expect(
          samples[n],
          closeTo(0.5 * sin(2 * pi * 1000 * n / 16000), 0.01),
          reason: 'sample $n',
        );
      }
    }

    test('reads 16 kHz mono as it is', () {
      final reader = PcmReader.open(
        sine(16000, 1),
        sampleRate: 16000,
        channels: 1,
      );
      addTearDown(reader.close);
      expect(reader.length, 16000);
      expectSine(reader.read(0, 16000));
      expect(reader.read(15990, 100), hasLength(10));
    });

    test('mixes down and resamples 48 kHz stereo', () {
      final reader = PcmReader.open(
        sine(48000, 2),
        sampleRate: 48000,
        channels: 2,
      );
      addTearDown(reader.close);
      expect(reader.length, 16000);
      expectSine(reader.read(0, 16000));
    });

    test('resamples 44.1 kHz from the middle', () {
      final reader = PcmReader.open(
        sine(44100, 1),
        sampleRate: 44100,
        channels: 1,
      );
      addTearDown(reader.close);
      final part = reader.read(8000, 4000);
      for (var n = 0; n < part.length; n++) {
        expect(
          part[n],
          closeTo(0.5 * sin(2 * pi * 1000 * (8000 + n) / 16000), 0.01),
        );
      }
    });
  });

  group('WhisperModel.download', () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('saber_audio'));
    tearDown(() => directory.deleteSync(recursive: true));

    final content = utf8.encode('model bytes');
    final file = WhisperModelFile(
      'onnx/model.onnx',
      'model.onnx',
      content.length,
      sha256.convert(content).toString(),
    );

    test('downloads from the pinned revision and verifies', () async {
      final requested = <Uri>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        return http.Response.bytes(content, 200);
      });
      await WhisperModel.download(directory, client: client, files: [file]);
      expect(
        requested.single.toString(),
        'https://huggingface.co/onnx-community/whisper-small/resolve/'
        '${WhisperModel.revision}/onnx/model.onnx',
      );
      expect(
        File(p.join(directory.path, 'model.onnx')).readAsBytesSync(),
        content,
      );

      await WhisperModel.download(directory, client: client, files: [file]);
      expect(requested, hasLength(1));
    });

    test('rejects a file with the wrong contents', () async {
      final client = MockClient(
        (request) async => http.Response.bytes(utf8.encode('model bytez'), 200),
      );
      await expectLater(
        WhisperModel.download(directory, client: client, files: [file]),
        throwsA(isA<WhisperDownloadException>()),
      );
      expect(directory.listSync(), isEmpty);
    });

    test('pins every file', () {
      for (final file in WhisperModel.files) {
        expect(file.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(file.size, greaterThan(0));
      }
      expect(WhisperModel.revision, matches(RegExp(r'^[0-9a-f]{40}$')));
    });
  });

  group(
    'with the real model',
    skip:
        _library == null ||
            _modelDirectory == null ||
            _audio == null ||
            _reference == null
        ? 'Set SABER_ONNXRUNTIME, SABER_WHISPER_MODEL, SABER_WHISPER_AUDIO '
              'and SABER_WHISPER_REFERENCE to run'
        : false,
    () {
      test('transcribes like the Python reference', () {
        final reference = jsonDecode(
          File(_reference!).readAsStringSync(),
        ) as Map<String, dynamic>;
        final runtime = OnnxRuntime.open(_library);
        final encoder = runtime.openSession(
          p.join(_modelDirectory!, WhisperModel.encoder.name),
          threads: 4,
        );
        final decoder = runtime.openSession(
          p.join(_modelDirectory!, WhisperModel.decoder.name),
          threads: 4,
        );
        final reader = PcmReader.open(_audio!, sampleRate: 16000, channels: 1);
        try {
          final backend = OrtWhisperBackend(
            runtime,
            encoder: encoder,
            decoder: decoder,
            layers: WhisperModel.layers,
            heads: WhisperModel.heads,
          );
          final tokenizer = WhisperTokenizer.fromJson(
            File(p.join(_modelDirectory!, WhisperModel.vocab.name))
                .readAsStringSync(),
          );
          final segments = <TranscriptSegment>[];
          final stopwatch = Stopwatch()..start();
          transcribePcm(
            reader,
            backend,
            tokenizer,
            onProgress: (event) => segments.addAll(event.segments),
          );
          // ignore: avoid_print
          print('Transcribed in ${stopwatch.elapsed}');
          final expected = (reference['segments'] as List)
              .cast<Map<String, dynamic>>();
          expect(
            segments.map((s) => s.text).toList(),
            expected.map((s) => s['text']).toList(),
          );
          for (var i = 0; i < segments.length; i++) {
            expect(
              segments[i].start.inMilliseconds,
              closeTo((expected[i]['start'] as num) * 1000, 1),
            );
            expect(
              segments[i].end.inMilliseconds,
              closeTo((expected[i]['end'] as num) * 1000, 1),
            );
          }
        } finally {
          reader.close();
          encoder.close();
          decoder.close();
          runtime.close();
        }
      }, timeout: const Timeout(Duration(minutes: 10)));

      test('runs in a background isolate, and can be cancelled', () async {
        final reference = jsonDecode(
          File(_reference!).readAsStringSync(),
        ) as Map<String, dynamic>;
        Stream<TranscriptionEvent> transcribe() =>
            WhisperTranscriber.transcribe(
              pcmPath: _audio!,
              sampleRate: 16000,
              channels: 1,
              modelDirectory: _modelDirectory!,
              libraryPath: _library,
              threads: 4,
              from: const Duration(seconds: 30),
            );

        final events = await transcribe().toList();
        expect(events.last, isA<TranscriptionDone>());
        final segments = events
            .whereType<TranscriptionProgress>()
            .expand((e) => e.segments)
            .toList();
        expect(segments.first.start, const Duration(seconds: 30));
        // Windows start elsewhere, so the text may differ a little.
        expect(
          segments.last.text,
          ((reference['segments'] as List).last as Map)['text'],
        );

        final first = await transcribe().first;
        expect(first, isA<TranscriptionProgress>());
      }, timeout: const Timeout(Duration(minutes: 10)));
    },
  );
}
