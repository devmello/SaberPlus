import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/math/on_device_math_recognizer.dart';

/// One file of the on-device model.
class TexTellerModelFile {
  const new(this.remotePath, this.name, this.size, this.sha256);

  /// Its path in the Hugging Face repository.
  final String remotePath;

  /// Its name on this device.
  final String name;

  final int size;
  final String sha256;
}

/// TexTeller (Apache-2.0), quantized to int8 by onnx-community.
///
/// It's downloaded once, only when the user asks, from a fixed revision,
/// and each file is checked against its SHA-256.
abstract final class TexTellerModel {
  static const repository = 'onnx-community/TexTeller3-ONNX';
  static const revision = 'ed90c6164810242882ca90863bb85697a76f4841';

  static const encoder = TexTellerModelFile(
    'onnx/encoder_model_int8.onnx',
    'encoder.onnx',
    88188694,
    '4b478e6dbc05b83615e1760b625b20a42648c36ace766682a247dacba8ceab27',
  );
  static const decoder = TexTellerModelFile(
    'onnx/decoder_model_merged_int8.onnx',
    'decoder.onnx',
    229140257,
    '1e26574671fdbff033c1e213b23a4ad2f9afef24e1b227709fd6daf3ccd67aa1',
  );
  static const vocab = TexTellerModelFile(
    'vocab.json',
    'vocab.json',
    146663,
    '6c5fdc7c688b7da8ca9f6abca73ff2c12c08e14386461daf9af1f0716b31e359',
  );
  static const addedTokens = TexTellerModelFile(
    'added_tokens.json',
    'added_tokens.json',
    56003,
    '7e88a0bc018da0461d442e43efdb9c36d0c9ccee4ee77040435a6393c4dc0f0e',
  );

  static const files = [encoder, decoder, vocab, addedTokens];

  static final totalBytes = files.fold(0, (sum, file) => sum + file.size);

  static Uri urlOf(TexTellerModelFile file) => Uri.https(
    'huggingface.co',
    '/$repository/resolve/$revision/${file.remotePath}',
  );

  static Future<Directory> defaultDirectory() async => Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'math',
      'texteller3-int8',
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
  /// Throws [TexTellerDownloadException] if a file can't be downloaded
  /// or doesn't match; nothing partial is left behind.
  static Future<void> download(
    Directory directory, {
    http.Client? client,
    @visibleForTesting List<TexTellerModelFile> files = TexTellerModel.files,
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
            throw TexTellerDownloadException(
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
            throw TexTellerDownloadException(
              '${file.remotePath} is not the expected file',
            );
          }
          await part.rename(local.path);
          received += file.size;
        } on SocketException catch (e) {
          throw TexTellerDownloadException(e.message);
        } on http.ClientException catch (e) {
          throw TexTellerDownloadException(e.message);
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

class TexTellerDownloadException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'TexTellerDownloadException: $message';
}

/// The model's state on this device, for the settings page.
class TexTellerModelStatus extends ChangeNotifier {
  new _();

  static final instance = TexTellerModelStatus._();

  /// Null until checked.
  bool? installed;

  /// From 0 to 1 while downloading, otherwise null.
  double? progress;

  /// The last download's error, if it failed.
  String? error;

  Future<void> refresh() async {
    installed = await TexTellerModel.isInstalled(
      await TexTellerModel.defaultDirectory(),
    );
    notifyListeners();
  }

  Future<void> download() async {
    if (progress != null) return;
    progress = 0;
    error = null;
    notifyListeners();
    try {
      await TexTellerModel.download(
        await TexTellerModel.defaultDirectory(),
        onProgress: (received, total) {
          final next = received / total;
          // Repaint at most every 0.5%.
          if (next - (progress ?? 0) >= 0.005 || received == total) {
            progress = next;
            notifyListeners();
          }
        },
      );
    } on TexTellerDownloadException catch (e) {
      error = e.message;
    } on Exception catch (e) {
      error = '$e';
    } finally {
      progress = null;
      await refresh();
    }
  }

  Future<void> delete() async {
    OnDeviceMathRecognizer.release();
    await TexTellerModel.delete(await TexTellerModel.defaultDirectory());
    await refresh();
  }

  var _triedDownload = false;

  /// Downloads the model if it's missing, at most once per app run,
  /// so a failed or deleted download isn't retried behind the user's back.
  Future<void> downloadOnce() async {
    if (_triedDownload) return;
    _triedDownload = true;
    if (installed == null) await refresh();
    if (installed!) return;
    await download();
  }
}
