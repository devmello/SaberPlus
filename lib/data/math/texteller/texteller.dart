import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:saber/data/math/onnx_runtime.dart';
import 'package:saber/data/math/texteller/texteller_image.dart';

/// TexTeller's token ids.
abstract final class TexTellerTokens {
  static const start = 0; // <s>, the decoder's first input
  static const pad = 1;
  static const end = 2; // </s>
  static const unknown = 3;

  static const special = {start, pad, end, unknown};
}

/// Turns TexTeller's token ids back into text: a byte-level BPE
/// vocabulary (vocab.json) plus LaTeX tokens (added_tokens.json).
class TexTellerTokenizer {
  new({required Map<String, int> vocab, required Map<String, int> addedTokens})
    : _tokens = {
        for (final MapEntry(:key, :value) in vocab.entries) value: key,
      },
      _added = {
        for (final MapEntry(:key, :value) in addedTokens.entries) value: key,
      };

  factory fromJson({required String vocab, required String addedTokens}) =>
      TexTellerTokenizer(
        vocab: (jsonDecode(vocab) as Map).cast<String, int>(),
        addedTokens: (jsonDecode(addedTokens) as Map).cast<String, int>(),
      );

  final Map<int, String> _tokens;
  final Map<int, String> _added;

  String decode(Iterable<int> ids) {
    final text = StringBuffer();
    final bytes = <int>[];
    void flush() {
      if (bytes.isEmpty) return;
      text.write(utf8.decode(bytes, allowMalformed: true));
      bytes.clear();
    }

    for (final id in ids) {
      if (TexTellerTokens.special.contains(id)) continue;
      final added = _added[id];
      if (added != null) {
        flush();
        text.write(added);
        continue;
      }
      for (final char in (_tokens[id] ?? '').runes) {
        final byte = _byteDecoder[char];
        if (byte != null) bytes.add(byte);
      }
    }
    flush();
    return text.toString().trim();
  }

  /// GPT-2's table from printable characters back to bytes.
  static final Map<int, int> _byteDecoder = () {
    final bytes = [
      for (var b = 0x21; b <= 0x7E; b++) b,
      for (var b = 0xA1; b <= 0xAC; b++) b,
      for (var b = 0xAE; b <= 0xFF; b++) b,
    ];
    final chars = [...bytes];
    var n = 0;
    for (var b = 0; b < 256; b++) {
      if (!bytes.contains(b)) {
        bytes.add(b);
        chars.add(256 + n++);
      }
    }
    return {for (var i = 0; i < bytes.length; i++) chars[i]: bytes[i]};
  }();
}

/// One run of TexTeller's encoder and decoder.
///
/// [H] holds the encoder's output; [S] the decoder's cache between steps.
abstract interface class TexTellerBackend<H, S> {
  H encode(Float32List pixels);

  /// Runs the decoder on [token]. Returns the scores for the next token
  /// and the cache for the following step. [cache] is null on the first
  /// step; the backend releases it once it has made the new one.
  (Float32List logits, S cache) decode(int token, H encoded, S? cache);

  void releaseEncoded(H encoded);

  void releaseCache(S cache);
}

class TexTellerResult {
  const new(this.ids, {required this.confidence, required this.complete});

  final List<int> ids;

  /// The geometric mean of the chosen tokens' probabilities.
  final double confidence;

  /// False if generation stopped at the token limit.
  final bool complete;
}

/// Greedy decoding, as TexTeller does by default (one beam).
TexTellerResult generateTexTeller<H, S>(
  TexTellerBackend<H, S> backend,
  Float32List pixels, {
  int maxTokens = 512,
}) {
  final encoded = backend.encode(pixels);
  S? cache;
  try {
    final ids = <int>[];
    var logProbability = 0.0;
    var token = TexTellerTokens.start;
    for (var step = 0; step < maxTokens; step++) {
      final (logits, next) = backend.decode(token, encoded, cache);
      cache = next;
      final (best, logProb) = _argmax(logits);
      logProbability += logProb;
      if (best == TexTellerTokens.end) {
        return TexTellerResult(
          ids,
          confidence: exp(logProbability / (ids.length + 1)),
          complete: true,
        );
      }
      ids.add(best);
      token = best;
    }
    return TexTellerResult(
      ids,
      confidence: exp(logProbability / max(ids.length, 1)),
      complete: false,
    );
  } finally {
    if (cache != null) backend.releaseCache(cache as S);
    backend.releaseEncoded(encoded);
  }
}

/// The best token and its log probability.
(int, double) _argmax(Float32List logits) {
  var best = 0;
  for (var i = 1; i < logits.length; i++) {
    if (logits[i] > logits[best]) best = i;
  }
  var sum = 0.0;
  final top = logits[best];
  for (final logit in logits) {
    sum += exp(logit - top);
  }
  return (best, -log(sum));
}

/// [TexTellerBackend] on ONNX Runtime, with the encoder and the merged
/// decoder (with and without cache) from onnx-community/TexTeller3-ONNX.
class OrtTexTellerBackend
    implements TexTellerBackend<OrtValue, Map<String, OrtValue>> {
  new(this.runtime, {required this.encoder, required this.decoder});

  final OnnxRuntime runtime;
  final OrtSession encoder;
  final OrtSession decoder;

  static const layers = 12;
  static const heads = 16;
  static const headSize = 64;

  static final _selfNames = [
    for (var i = 0; i < layers; i++)
      for (final kv in const ['key', 'value']) '$i.decoder.$kv',
  ];
  static final _crossNames = [
    for (var i = 0; i < layers; i++)
      for (final kv in const ['key', 'value']) '$i.encoder.$kv',
  ];

  @override
  OrtValue encode(Float32List pixels) {
    final input = runtime.float32Tensor(pixels, const [
      1,
      1,
      TexTellerImage.size,
      TexTellerImage.size,
    ]);
    try {
      return encoder
          .run({'pixel_values': input}, const ['last_hidden_state'])
          .single;
    } finally {
      input.release();
    }
  }

  @override
  (Float32List, Map<String, OrtValue>) decode(
    int token,
    OrtValue encoded,
    Map<String, OrtValue>? cache,
  ) {
    final firstStep = cache == null;
    final inputIds = runtime.int64Tensor(Int64List.fromList([token]), const [
      1,
      1,
    ]);
    final useCache = runtime.boolTensor([!firstStep], const [1]);
    final empty = firstStep
        ? runtime.float32Tensor(Float32List(0), const [1, heads, 0, headSize])
        : null;
    // The cross-attention cache comes from the first step only.
    final outputNames = [
      'logits',
      for (final name in _selfNames) 'present.$name',
      if (firstStep)
        for (final name in _crossNames) 'present.$name',
    ];
    final List<OrtValue> outputs;
    try {
      outputs = decoder.run({
        'input_ids': inputIds,
        'encoder_hidden_states': encoded,
        'use_cache_branch': useCache,
        for (final name in [..._selfNames, ..._crossNames])
          'past_key_values.$name': cache?[name] ?? empty!,
      }, outputNames);
    } finally {
      inputIds.release();
      useCache.release();
      empty?.release();
    }

    final logitsValue = outputs.first;
    final Float32List logits;
    try {
      final all = logitsValue.toFloat32List();
      final vocabSize = logitsValue.shape.last;
      logits = Float32List.sublistView(all, all.length - vocabSize);
    } catch (_) {
      for (final value in outputs.skip(1)) {
        value.release();
      }
      rethrow;
    } finally {
      logitsValue.release();
    }
    final next = <String, OrtValue>{
      for (var i = 0; i < _selfNames.length; i++) _selfNames[i]: outputs[1 + i],
      if (firstStep)
        for (var i = 0; i < _crossNames.length; i++)
          _crossNames[i]: outputs[1 + _selfNames.length + i]
      else
        for (final name in _crossNames) name: cache[name]!,
    };
    if (!firstStep) {
      for (final name in _selfNames) {
        cache[name]!.release();
      }
    }
    return (logits, next);
  }

  @override
  void releaseEncoded(OrtValue encoded) => encoded.release();

  @override
  void releaseCache(Map<String, OrtValue> cache) {
    for (final value in cache.values) {
      value.release();
    }
  }
}
