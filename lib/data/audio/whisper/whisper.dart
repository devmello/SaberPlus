import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:saber/data/audio/audio_recording.dart';
import 'package:saber/data/audio/whisper/log_mel.dart';
import 'package:saber/data/math/onnx_runtime.dart';

/// Token ids of multilingual Whisper (tiny to large-v2; not large-v3,
/// which has one more language).
abstract final class WhisperTokens {
  static const endOfText = 50257;
  static const startOfTranscript = 50258;

  /// The first language token, `<|en|>`.
  static const firstLanguage = 50259;

  /// One past the last language token, `<|su|>`.
  static const endLanguages = 50358;
  static const translate = 50358;
  static const transcribe = 50359;
  static const noSpeech = 50362;
  static const noTimestamps = 50363;

  /// `<|0.00|>`; each next token is 0.02 s later, up to `<|30.00|>`.
  static const firstTimestamp = 50364;

  static const vocabSize = 51865;

  /// Tokens Whisper never generates: symbols that aren't speech, and
  /// special tokens (generation_config.json's `suppress_tokens`).
  static const suppressed = [
    1, 2, 7, 8, 9, 10, 14, 25, 26, 27, 28, 29, 31, 58, 59, 60, 61, 62, 63, //
    90, 91, 92, 93, 359, 503, 522, 542, 873, 893, 902, 918, 922, 931, 1350,
    1853, 1982, 2460, 2627, 3246, 3253, 3268, 3536, 3846, 3961, 4183, 4667,
    6585, 6647, 7273, 9061, 9383, 10428, 10929, 11938, 12033, 12331, 12562,
    13793, 14157, 14635, 15265, 15618, 16553, 16604, 18362, 18956, 20075,
    21675, 22520, 26130, 26161, 26435, 28279, 29464, 31650, 32302, 32470,
    36865, 42863, 47425, 49870, 50254, 50258, 50358, 50359, 50360, 50361,
    50362,
  ];

  /// Not allowed as the first token: a space, or the end.
  static const suppressedAtStart = [220, endOfText];

  /// The first timestamp can't be later than 1 s.
  static const maxInitialTimestamp = 50;

  static bool isTimestamp(int token) => token >= firstTimestamp;
}

/// Turns Whisper's token ids back into text (GPT-2's byte-level BPE).
class WhisperTokenizer {
  new(Map<String, int> vocab)
    : _tokens = {
        for (final MapEntry(:key, :value) in vocab.entries) value: key,
      };

  factory fromJson(String vocabJson) =>
      WhisperTokenizer((jsonDecode(vocabJson) as Map).cast<String, int>());

  final Map<int, String> _tokens;

  /// The text of [ids], skipping special tokens and timestamps.
  String decode(Iterable<int> ids) {
    final bytes = <int>[];
    for (final id in ids) {
      if (id >= WhisperTokens.endOfText) continue;
      for (final char in (_tokens[id] ?? '').runes) {
        final byte = _byteDecoder[char];
        if (byte != null) bytes.add(byte);
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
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

/// Whisper's encoder and decoder.
///
/// [H] holds the encoder's output; [S] the decoder's cache between steps.
abstract interface class WhisperBackend<H, S> {
  /// Encodes `[80, 3000]` log-mel features (see [WhisperLogMel]).
  H encode(Float32List features);

  /// Runs the decoder on [token]. Returns the scores for the next token
  /// and the cache for the following step. [cache] is null on the first
  /// step; the backend releases it once it has made the new one.
  (Float32List logits, S cache) decode(int token, H encoded, S? cache);

  void releaseEncoded(H encoded);

  void releaseCache(S cache);
}

/// The result of decoding one 30 s window.
class WhisperWindow {
  const new({
    required this.tokens,
    required this.language,
    required this.noSpeechProbability,
    required this.averageLogProbability,
  });

  /// Text and timestamp tokens, without the prompt or the end.
  final List<int> tokens;
  final int language;
  final double noSpeechProbability;
  final double averageLogProbability;

  /// Whether this window is silence (like OpenAI's no_speech_threshold
  /// and logprob_threshold).
  bool get isSilent => noSpeechProbability > 0.6 && averageLogProbability < -1;
}

/// Most tokens generated for one window (half of Whisper's context).
const whisperMaxTokens = 224;

/// Decodes one window greedily, with timestamps, like OpenAI's
/// `transcribe` at temperature 0.
///
/// [language] is detected if null.
WhisperWindow decodeWhisperWindow<H, S>(
  WhisperBackend<H, S> backend,
  Float32List features, {
  int? language,
  bool Function()? isCancelled,
}) {
  final encoded = backend.encode(features);
  S? cache;
  try {
    var (logits, next) = backend.decode(
      WhisperTokens.startOfTranscript,
      encoded,
      null,
    );
    cache = next;
    final noSpeech = _softmaxAt(logits, WhisperTokens.noSpeech);
    language ??= _argmax(
      logits,
      WhisperTokens.firstLanguage,
      WhisperTokens.endLanguages,
    );
    for (final token in [language, WhisperTokens.transcribe]) {
      (logits, next) = backend.decode(token, encoded, cache);
      cache = next;
    }

    final tokens = <int>[];
    var sumLogProbability = 0.0;
    for (var step = 0; step < whisperMaxTokens; step++) {
      if (isCancelled?.call() ?? false) break;
      applyWhisperTimestampRules(logits, tokens);
      final token = _argmax(logits, 0, logits.length);
      sumLogProbability += _logSoftmaxAt(logits, token);
      if (token == WhisperTokens.endOfText) break;
      tokens.add(token);
      (logits, next) = backend.decode(token, encoded, cache);
      cache = next;
    }
    return WhisperWindow(
      tokens: tokens,
      language: language,
      noSpeechProbability: noSpeech,
      averageLogProbability: sumLogProbability / (tokens.length + 1),
    );
  } finally {
    if (cache != null) backend.releaseCache(cache as S);
    backend.releaseEncoded(encoded);
  }
}

/// Changes [logits] (in place) so that only tokens allowed after
/// [tokens] can be picked: OpenAI's `SuppressTokens`, `SuppressBlank`
/// and `ApplyTimestampRules`.
void applyWhisperTimestampRules(Float32List logits, List<int> tokens) {
  const ninf = double.negativeInfinity;
  const ts = WhisperTokens.firstTimestamp;
  for (final token in WhisperTokens.suppressed) {
    logits[token] = ninf;
  }
  if (tokens.isEmpty) {
    for (final token in WhisperTokens.suppressedAtStart) {
      logits[token] = ninf;
    }
  }
  logits[WhisperTokens.noTimestamps] = ninf;

  // Timestamps come in pairs, except directly before the end.
  final lastWasTimestamp =
      tokens.isNotEmpty && WhisperTokens.isTimestamp(tokens.last);
  final penultimateWasTimestamp =
      tokens.length < 2 || WhisperTokens.isTimestamp(tokens[tokens.length - 2]);
  if (lastWasTimestamp) {
    if (penultimateWasTimestamp) {
      logits.fillRange(ts, logits.length, ninf);
    } else {
      logits.fillRange(0, WhisperTokens.endOfText, ninf);
    }
  }

  // Timestamps never go back, and each segment has some length.
  final lastTimestamp = tokens.lastWhere(
    WhisperTokens.isTimestamp,
    orElse: () => -1,
  );
  if (lastTimestamp >= 0) {
    final end = lastWasTimestamp && !penultimateWasTimestamp
        ? lastTimestamp
        : lastTimestamp + 1;
    logits.fillRange(ts, end, ninf);
  }

  // Start with a timestamp, no later than 1 s.
  if (tokens.isEmpty) {
    logits.fillRange(0, ts, ninf);
    logits.fillRange(
      ts + WhisperTokens.maxInitialTimestamp + 1,
      logits.length,
      ninf,
    );
  }

  // A timestamp is due if they're likelier together than any text.
  final maxAll = _max(logits, 0, logits.length);
  var sumTimestamps = 0.0;
  for (var i = ts; i < logits.length; i++) {
    sumTimestamps += exp(logits[i] - maxAll);
  }
  final timestampLog = log(sumTimestamps) + maxAll;
  final maxText = _max(logits, 0, ts);
  if (timestampLog > maxText) logits.fillRange(0, ts, ninf);
}

/// Segments of one decoded window, and how far the next window starts.
class WhisperWindowSegments {
  const new(this.segments, this.advance);

  final List<TranscriptSegment> segments;

  /// Samples to move forward.
  final int advance;
}

/// Splits [tokens] at timestamps into segments, like OpenAI's
/// `transcribe`: if the window ends in the middle of a segment, the
/// next window starts at the last complete one.
///
/// [offset] is where the window starts in the recording, and [samples]
/// how much audio it had (less than 30 s for the last window).
WhisperWindowSegments splitWhisperWindow(
  List<int> tokens, {
  required Duration offset,
  required int samples,
  required WhisperTokenizer tokenizer,
}) {
  const ts = WhisperTokens.firstTimestamp;
  Duration at(int timestamp) =>
      offset + Duration(milliseconds: (timestamp - ts) * 20);
  const samplesPerTimestamp = WhisperLogMel.sampleRate ~/ 50;

  final isTimestamp = [for (final t in tokens) WhisperTokens.isTimestamp(t)];
  final singleTimestampEnding =
      tokens.length >= 2 &&
      !isTimestamp[tokens.length - 2] &&
      isTimestamp[tokens.length - 1];
  final consecutive = [
    for (var i = 1; i < tokens.length; i++)
      if (isTimestamp[i - 1] && isTimestamp[i]) i,
  ];

  final segments = <TranscriptSegment>[];
  void add(Duration start, Duration end, List<int> part) {
    final text = tokenizer.decode(part).trim();
    if (text.isNotEmpty) segments.add(TranscriptSegment(start, end, text));
  }

  if (consecutive.isNotEmpty) {
    final slices = [...consecutive, if (singleTimestampEnding) tokens.length];
    var last = 0;
    for (final current in slices) {
      final part = tokens.sublist(last, current);
      add(at(part.first), at(part.last), part);
      last = current;
    }
    if (singleTimestampEnding) {
      return WhisperWindowSegments(segments, samples);
    }
    final lastTimestamp = tokens[last - 1] - ts;
    return WhisperWindowSegments(
      segments,
      max(lastTimestamp * samplesPerTimestamp, 1),
    );
  }

  var end =
      offset +
      Duration(milliseconds: samples * 1000 ~/ WhisperLogMel.sampleRate);
  final timestamps = tokens.where(WhisperTokens.isTimestamp);
  if (timestamps.isNotEmpty && timestamps.last != ts) end = at(timestamps.last);
  add(offset, end, tokens);
  return WhisperWindowSegments(segments, samples);
}

int _argmax(Float32List values, int from, int to) {
  var best = from;
  for (var i = from + 1; i < to; i++) {
    if (values[i] > values[best]) best = i;
  }
  return best;
}

double _max(Float32List values, int from, int to) {
  var best = double.negativeInfinity;
  for (var i = from; i < to; i++) {
    if (values[i] > best) best = values[i];
  }
  return best;
}

double _logSumExp(Float32List logits) {
  final maximum = _max(logits, 0, logits.length);
  var sum = 0.0;
  for (final logit in logits) {
    sum += exp(logit - maximum);
  }
  return log(sum) + maximum;
}

double _logSoftmaxAt(Float32List logits, int index) =>
    logits[index] - _logSumExp(logits);

double _softmaxAt(Float32List logits, int index) =>
    exp(_logSoftmaxAt(logits, index));

/// [WhisperBackend] on ONNX Runtime, with the encoder and the merged
/// decoder (with and without cache) from onnx-community's Whisper models.
class OrtWhisperBackend
    implements WhisperBackend<OrtValue, Map<String, OrtValue>> {
  new(
    this.runtime, {
    required this.encoder,
    required this.decoder,
    required this.layers,
    required this.heads,
    this.headSize = 64,
  }) : _selfNames = [
         for (var i = 0; i < layers; i++)
           for (final kv in const ['key', 'value']) '$i.decoder.$kv',
       ],
       _crossNames = [
         for (var i = 0; i < layers; i++)
           for (final kv in const ['key', 'value']) '$i.encoder.$kv',
       ];

  final OnnxRuntime runtime;
  final OrtSession encoder;
  final OrtSession decoder;
  final int layers;
  final int heads;
  final int headSize;

  final List<String> _selfNames;
  final List<String> _crossNames;

  @override
  OrtValue encode(Float32List features) {
    final input = runtime.float32Tensor(features, const [
      1,
      WhisperLogMel.melBins,
      WhisperLogMel.frames,
    ]);
    try {
      return encoder
          .run({'input_features': input}, const ['last_hidden_state'])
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
        ? runtime.float32Tensor(Float32List(0), [1, heads, 0, headSize])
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
