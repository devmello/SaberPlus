import 'dart:io';

import 'package:flutter/services.dart';

/// Decodes a recording to raw 16-bit little-endian PCM for transcription,
/// with Android's MediaCodec (android/.../AudioDecoder.kt).
///
/// Only Android has it, like ONNX Runtime, which transcription needs too.
abstract final class AudioDecoding {
  static const _channel = MethodChannel('com.adilhanney.saber/audio_decoder');

  static bool get isSupported => Platform.isAndroid;

  /// Decodes [input] into [output], and returns the PCM's format.
  static Future<({int sampleRate, int channels})> decodeToPcm(
    String input,
    String output,
  ) async {
    try {
      final format = await _channel.invokeMapMethod<String, int>(
        'decodeToPcm',
        {'input': input, 'output': output},
      );
      final sampleRate = format?['sampleRate'];
      final channels = format?['channels'];
      if (sampleRate == null || channels == null) {
        throw const AudioDecodingException('No audio format');
      }
      return (sampleRate: sampleRate, channels: channels);
    } on PlatformException catch (e) {
      throw AudioDecodingException(e.message ?? e.code);
    } on MissingPluginException {
      throw const AudioDecodingException('Not supported on this device');
    }
  }
}

class AudioDecodingException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'AudioDecodingException: $message';
}
