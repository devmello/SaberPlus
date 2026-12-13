import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// One file of the speech-to-text model.
class WhisperModelFile {
  const new(this.remotePath, this.name, this.size, this.sha256);

  /// Its path in the Hugging Face repository.
  final String remotePath;

  /// Its name on this device.
  final String name;

  final int size;
  final String sha256;
}

/// OpenAI's Whisper small (MIT), multilingual, quantized to int8 by
/// onnx-community.
///
/// It's downloaded once, only when the user asks, from a fixed revision,
/// and each file is checked against its SHA-256.
abstract final class WhisperModel {
  static const repository = 'onnx-community/whisper-small';
  static const revision = '36050c46d777d46dc4b5f43f6d90574fc38f8732';

  /// Whisper small's decoder shape.
  static const layers = 12;
  static const heads = 12;

  static const encoder = WhisperModelFile(
    'onnx/encoder_model_int8.onnx',
    'encoder.onnx',
    92326127,
    '2601c9eb2d345c5916d4576d36f663a7c96589740fb2273828c48c3fc2c7db75',
  );
  static const decoder = WhisperModelFile(
    'onnx/decoder_model_merged_int8.onnx',
    'decoder.onnx',
    156750845,
    'ec07c3cbb64172c39791e26ee870a65ac22b458c36722bfe2776b3dbf741e0c9',
  );
  static const vocab = WhisperModelFile(
    'vocab.json',
    'vocab.json',
    1036584,
    '50d6a919f0a0601d56a04eb583c780d18553aa388254ba3158eb6a00f13e2c1a',
  );

  static const files = [encoder, decoder, vocab];

  static final totalBytes = files.fold(0, (sum, file) => sum + file.size);

  static Uri urlOf(WhisperModelFile file) => Uri.https(
    'huggingface.co',
    '/$repository/resolve/$revision/${file.remotePath}',
  );

  static Future<Directory> defaultDirectory() async => Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'audio',
      'whisper-small-int8',
    ),
  );

  /// Whether every file is in [directory] with the right size.
  static Future<bool> isInstalled(Directory directory) async {
    for (final file in files) {
      final local = File(p.join(directory.path, file.name));
      if (!local.existsSync() || local.lengthSync() != file.size) {
        return false;
      }
    }
    return true;
  }

  /// Downloads the missing files into [directory].
  ///
  /// Throws [WhisperDownloadException] if a file can't be downloaded
  /// or doesn't match; nothing partial is left behind.
  static Future<void> download(
    Directory directory, {
    http.Client? client,
    @visibleForTesting List<WhisperModelFile> files = WhisperModel.files,
    void Function(int received, int total)? onProgress,
  }) async {
    final ownClient = client == null;
    client ??= http.Client();
    await directory.create(recursive: true);
    final total = files.fold(0, (sum, file) => sum + file.size);
    var received = 0;
    try {
      for (final file in files) {
        final local = File(p.join(directory.path, file.name));
        if (local.existsSync() && local.lengthSync() == file.size) {
          received += file.size;
          onProgress?.call(received, total);
          continue;
        }
        final part = File('${local.path}.part');
        try {
          final response = await client.send(http.Request('GET', urlOf(file)));
          if (response.statusCode != 200) {
            throw WhisperDownloadException(
              'HTTP ${response.statusCode} for ${file.remotePath}',
            );
          }
          final digest = _DigestSink();
          final hasher = sha256.startChunkedConversion(digest);
          final sink = part.openWrite();
          var length = 0;
          try {
            await for (final chunk in response.stream) {
              hasher.add(chunk);
              sink.add(chunk);
              length += chunk.length;
              onProgress?.call(received + length, total);
            }
          } finally {
            hasher.close();
            await sink.close();
          }
          if (length != file.size || digest.value.toString() != file.sha256) {
            throw WhisperDownloadException(
              '${file.remotePath} is not the expected file',
            );
          }
          await part.rename(local.path);
          received += file.size;
        } on SocketException catch (e) {
          throw WhisperDownloadException(e.message);
        } on http.ClientException catch (e) {
          throw WhisperDownloadException(e.message);
        } finally {
          if (part.existsSync()) await part.delete();
        }
      }
    } finally {
      if (ownClient) client.close();
    }
  }

  static Future<void> delete(Directory directory) async {
    if (directory.existsSync()) await directory.delete(recursive: true);
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

class WhisperDownloadException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'WhisperDownloadException: $message';
}

/// The model's state on this device, for the settings page and editor.
class WhisperModelStatus extends ChangeNotifier {
  new _();

  static final instance = WhisperModelStatus._();

  /// Null until checked.
  bool? installed;

  /// From 0 to 1 while downloading, otherwise null.
  double? progress;

  /// The last download's error, if it failed.
  String? error;

  Future<void> refresh() async {
    installed = await WhisperModel.isInstalled(
      await WhisperModel.defaultDirectory(),
    );
    notifyListeners();
  }

  /// Downloads the model; returns whether it's installed afterwards.
  Future<bool> download() async {
    if (progress != null) {
      // Already downloading: wait for it.
      final done = Completer<void>();
      void listener() {
        if (progress == null && !done.isCompleted) done.complete();
      }

      addListener(listener);
      await done.future;
      removeListener(listener);
      return installed ?? false;
    }
    progress = 0;
    error = null;
    notifyListeners();
    try {
      await WhisperModel.download(
        await WhisperModel.defaultDirectory(),
        onProgress: (received, total) {
          final next = received / total;
          // Repaint at most every 0.5%.
          if (next - (progress ?? 0) >= 0.005 || received == total) {
            progress = next;
            notifyListeners();
          }
        },
      );
    } on WhisperDownloadException catch (e) {
      error = e.message;
    } on Exception catch (e) {
      error = '$e';
    } finally {
      progress = null;
      await refresh();
    }
    return installed ?? false;
  }

  Future<void> delete() async {
    await WhisperModel.delete(await WhisperModel.defaultDirectory());
    await refresh();
  }
}
