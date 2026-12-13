"""Reference Whisper transcription with plain ONNX Runtime + transformers'
feature extractor and tokenizer. Mirrors the algorithm in
lib/data/audio/whisper/ (greedy, timestamp rules, sequential 30 s windows).

Usage: python -I whisper_reference.py <model_dir> <encoder.onnx> <audio.wav|.pcm> [out.json]
"""
import json
import sys
import time
import wave

import numpy as np
import onnxruntime as ort
from transformers import WhisperFeatureExtractor, WhisperTokenizer

model_dir, encoder_name, audio_path = sys.argv[1:4]
out_path = sys.argv[4] if len(sys.argv) > 4 else None

EOT = 50257
SOT = 50258
LANG0 = 50259
LANG_END = 50358  # exclusive: translate
TRANSLATE = 50358
TRANSCRIBE = 50359
NO_SPEECH = 50362
NO_TIMESTAMPS = 50363
TS_BEGIN = 50364
N_SAMPLES = 480000
MAX_TOKENS = 224
MAX_INITIAL_TS = 50

gen = json.load(open(f'{model_dir}/generation_config.json'))
SUPPRESS = gen['suppress_tokens']
BEGIN_SUPPRESS = gen['begin_suppress_tokens']


def read_audio(path):
    if path.endswith('.pcm'):
        data = np.fromfile(path, dtype='<i2')
    else:
        with wave.open(path) as w:
            assert w.getframerate() == 16000 and w.getnchannels() == 1
            data = np.frombuffer(w.readframes(w.getnframes()), dtype='<i2')
    return data.astype(np.float32) / 32768.0


fe = WhisperFeatureExtractor.from_pretrained(model_dir)
tok = WhisperTokenizer.from_pretrained(model_dir)
opts = ort.SessionOptions()
opts.intra_op_num_threads = 4
enc = ort.InferenceSession(f'{model_dir}/{encoder_name}', opts, providers=['CPUExecutionProvider'])
dec = ort.InferenceSession(f'{model_dir}/decoder_model_merged_int8.onnx', opts, providers=['CPUExecutionProvider'])
cfg = json.load(open(f'{model_dir}/config.json'))
LAYERS = cfg['decoder_layers']
HEADS = cfg['decoder_attention_heads']
HEAD = cfg['d_model'] // HEADS
names = [f'{i}.{kind}.{kv}' for i in range(LAYERS) for kind in ('decoder', 'encoder') for kv in ('key', 'value')]


def decode_step(token, hidden, cache):
    first = cache is None
    feeds = {
        'input_ids': np.array([[token]], dtype=np.int64),
        'encoder_hidden_states': hidden,
        'use_cache_branch': np.array([not first]),
    }
    empty = np.zeros((1, HEADS, 0, HEAD), dtype=np.float32)
    for n in names:
        feeds[f'past_key_values.{n}'] = empty if first else cache[n]
    outs = dec.run(None, feeds)
    out_names = [o.name for o in dec.get_outputs()]
    res = dict(zip(out_names, outs))
    new = {}
    for n in names:
        if '.encoder.' in n and not first:
            new[n] = cache[n]
        else:
            new[n] = res[f'present.{n}']
    return res['logits'][0, -1].astype(np.float64), new


def log_softmax(x):
    m = x.max()
    return x - m - np.log(np.exp(x - m).sum())


def apply_rules(logits, seq):
    logits = logits.copy()
    logits[SUPPRESS] = -np.inf
    if len(seq) == 0:
        logits[BEGIN_SUPPRESS] = -np.inf
    logits[NO_TIMESTAMPS] = -np.inf
    last_ts = len(seq) >= 1 and seq[-1] >= TS_BEGIN
    pen_ts = len(seq) < 2 or seq[-2] >= TS_BEGIN
    if last_ts:
        if pen_ts:
            logits[TS_BEGIN:] = -np.inf
        else:
            logits[:EOT] = -np.inf
    ts = [t for t in seq if t >= TS_BEGIN]
    if ts:
        last = ts[-1] if (last_ts and not pen_ts) else ts[-1] + 1
        logits[TS_BEGIN:last] = -np.inf
    if len(seq) == 0:
        logits[:TS_BEGIN] = -np.inf
        logits[TS_BEGIN + MAX_INITIAL_TS + 1:] = -np.inf
    lp = log_softmax(logits)
    ts_lp = np.logaddexp.reduce(lp[TS_BEGIN:])
    if ts_lp > lp[:TS_BEGIN].max():
        logits[:TS_BEGIN] = -np.inf
    return logits


def transcribe(audio):
    total = len(audio)
    seek = 0
    language = None
    segments = []
    windows = []
    while seek < total:
        window = audio[seek:seek + N_SAMPLES]
        seg_samples = len(window)
        feats = fe(window, sampling_rate=16000, return_tensors='np').input_features.astype(np.float32)
        hidden = enc.run(None, {'input_features': feats})[0]
        logits, cache = decode_step(SOT, hidden, None)
        probs = np.exp(log_softmax(logits))
        no_speech = probs[NO_SPEECH]
        if language is None:
            language = LANG0 + int(np.argmax(logits[LANG0:LANG_END]))
        logits, cache = decode_step(language, hidden, cache)
        logits, cache = decode_step(TRANSCRIBE, hidden, cache)
        seq = []
        sum_lp = 0.0
        for _ in range(MAX_TOKENS):
            ruled = apply_rules(logits, seq)
            t = int(np.argmax(ruled))
            sum_lp += log_softmax(ruled)[t] if np.isfinite(ruled[t]) else 0
            if t == EOT:
                break
            seq.append(t)
            logits, cache = decode_step(t, hidden, cache)
        avg_lp = sum_lp / (len(seq) + 1)
        windows.append({'seek': seek, 'tokens': seq, 'noSpeech': float(no_speech), 'avgLogProb': float(avg_lp)})
        if no_speech > 0.6 and avg_lp < -1:
            seek += seg_samples
            continue
        offset = seek / 16000
        mask = [t >= TS_BEGIN for t in seq]
        single_end = len(seq) >= 2 and not mask[-2] and mask[-1]
        consecutive = [i for i in range(1, len(seq)) if mask[i - 1] and mask[i]]
        if consecutive:
            slices = consecutive + ([len(seq)] if single_end else [])
            last = 0
            for cur in slices:
                part = seq[last:cur]
                start = (part[0] - TS_BEGIN) * 0.02
                end = (part[-1] - TS_BEGIN) * 0.02
                text = tok.decode([t for t in part if t < EOT]).strip()
                segments.append({'start': round(offset + start, 2), 'end': round(offset + end, 2), 'text': text})
                last = cur
            if single_end:
                seek += seg_samples
            else:
                seek += (seq[last - 1] - TS_BEGIN) * 320
        else:
            duration = seg_samples / 16000
            ts = [t for t in seq if t >= TS_BEGIN]
            if ts and ts[-1] != TS_BEGIN:
                duration = (ts[-1] - TS_BEGIN) * 0.02
            text = tok.decode([t for t in seq if t < EOT]).strip()
            segments.append({'start': round(offset, 2), 'end': round(offset + duration, 2), 'text': text})
            seek += seg_samples
    return language, segments, windows


audio = read_audio(audio_path)
t0 = time.time()
language, segments, windows = transcribe(audio)
print(f'{time.time() - t0:.1f}s for {len(audio) / 16000:.1f}s audio, language {tok.decode([language])}')
for s in segments:
    print(f"[{s['start']:6.2f} - {s['end']:6.2f}] {s['text']}")
if out_path:
    json.dump({'language': language, 'segments': segments, 'windows': windows}, open(out_path, 'w'), indent=1)
