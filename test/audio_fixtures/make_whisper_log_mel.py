"""Makes whisper_log_mel.json: Hugging Face's
WhisperFeatureExtractor applied to a synthetic signal that the Dart test
generates the same way (see test/audio_whisper_test.dart)."""
import json
import math
import sys

import numpy as np
from transformers import WhisperFeatureExtractor

out = sys.argv[1]
N = 16000 * 7
state = 12345
samples = np.zeros(N, dtype=np.float32)
for i in range(N):
    t = i / 16000
    state = (state * 1103515245 + 12345) & 0x7FFFFFFF
    noise = (state / 2147483648.0 - 0.5) * 0.02
    x = 0.3 * math.sin(2 * math.pi * 440 * t)
    if t < 3:
        x += 0.2 * math.sin(2 * math.pi * (200 + 300 * t) * t)
    x += 0.05 * math.sin(2 * math.pi * 3100 * t + 0.5) + noise
    samples[i] = x

fe = WhisperFeatureExtractor(feature_size=80, sampling_rate=16000, hop_length=160, chunk_length=30, n_fft=400)
features = fe(samples, sampling_rate=16000, return_tensors='np').input_features[0]
assert features.shape == (80, 3000), features.shape
frames = [0, 1, 2, 50, 99, 150, 299, 300, 499, 650, 699, 700, 701, 1500, 2999]
json.dump({
    'length': N,
    'frames': frames,
    'values': [[round(float(features[m, f]), 6) for m in range(80)] for f in frames],
    'mean': float(features.astype(np.float64).mean()),
}, open(out, 'w'))
print('mean', features.mean(), 'min', features.min(), 'max', features.max())
