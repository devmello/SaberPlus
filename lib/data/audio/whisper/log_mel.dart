import 'dart:math';
import 'dart:typed_data';

/// Whisper's input: an 80-band log-mel spectrogram of 30 s of 16 kHz
/// audio, computed like Hugging Face's `WhisperFeatureExtractor`
/// (and OpenAI's `log_mel_spectrogram`).
abstract final class WhisperLogMel {
  static const sampleRate = 16000;
  static const fftSize = 400;
  static const hopLength = 160;
  static const melBins = 80;

  /// Samples in one window (30 s).
  static const windowSamples = 30 * sampleRate;

  /// Frames in one window.
  static const frames = windowSamples ~/ hopLength;

  static const _frequencyBins = fftSize ~/ 2 + 1;

  /// Returns `[melBins, frames]` values, row by row, for [samples]
  /// (at most [windowSamples], padded with silence to 30 s).
  static Float32List compute(Float32List samples) {
    assert(samples.length <= windowSamples);
    final padded = Float64List(windowSamples + fftSize);
    // center=True: reflect the edges by fftSize / 2.
    const pad = fftSize ~/ 2;
    final audio = Float64List(windowSamples)..setAll(0, samples);
    for (var i = 0; i < windowSamples; i++) {
      padded[pad + i] = audio[i];
    }
    for (var i = 1; i <= pad; i++) {
      padded[pad - i] = audio[i];
      padded[pad + windowSamples - 1 + i] = audio[windowSamples - 1 - i];
    }

    final window = _hann;
    final filters = _melFilters;
    final fft = _Fft.instance;
    final re = Float64List(fftSize), im = Float64List(fftSize);
    final power = Float64List(_frequencyBins);
    final logMel = Float64List(melBins * frames);
    var maximum = double.negativeInfinity;

    for (var frame = 0; frame < frames; frame++) {
      final start = frame * hopLength;
      for (var i = 0; i < fftSize; i++) {
        re[i] = padded[start + i] * window[i];
        im[i] = 0;
      }
      fft.transform(re, im);
      for (var k = 0; k < _frequencyBins; k++) {
        power[k] = re[k] * re[k] + im[k] * im[k];
      }
      for (var m = 0; m < melBins; m++) {
        final filter = filters[m];
        var sum = 0.0;
        for (
          var k = filter.first;
          k < filter.first + filter.weights.length;
          k++
        ) {
          sum += filter.weights[k - filter.first] * power[k];
        }
        final value = log(max(sum, 1e-10)) / ln10;
        logMel[m * frames + frame] = value;
        if (value > maximum) maximum = value;
      }
    }

    final floor = maximum - 8;
    final features = Float32List(melBins * frames);
    for (var i = 0; i < features.length; i++) {
      features[i] = (max(logMel[i], floor) + 4) / 4;
    }
    return features;
  }

  /// A periodic Hann window.
  static final _hann = Float64List.fromList([
    for (var i = 0; i < fftSize; i++) 0.5 - 0.5 * cos(2 * pi * i / fftSize),
  ]);

  /// Slaney-style mel filters from 0 to 8 kHz, with Slaney normalization,
  /// like librosa's default. Each keeps only its non-zero weights.
  static final List<({int first, Float64List weights})> _melFilters = () {
    final mels = [
      for (var i = 0; i < melBins + 2; i++)
        _hertzToMel(0) +
            (_hertzToMel(8000) - _hertzToMel(0)) * i / (melBins + 1),
    ];
    final edges = mels.map(_melToHertz).toList();
    final bins = [
      for (var k = 0; k < _frequencyBins; k++)
        (sampleRate / 2) * k / (_frequencyBins - 1),
    ];
    return [
      for (var m = 0; m < melBins; m++)
        () {
          final weights = <double>[];
          int? first;
          final norm = 2 / (edges[m + 2] - edges[m]);
          for (var k = 0; k < _frequencyBins; k++) {
            final down = (bins[k] - edges[m]) / (edges[m + 1] - edges[m]);
            final up = (edges[m + 2] - bins[k]) / (edges[m + 2] - edges[m + 1]);
            final weight = max(0.0, min(down, up)) * norm;
            if (weight > 0) {
              first ??= k;
              // Keep zeros between non-zero weights.
              while (first + weights.length < k) {
                weights.add(0);
              }
              weights.add(weight);
            }
          }
          return (first: first ?? 0, weights: Float64List.fromList(weights));
        }(),
    ];
  }();

  static const _minLogHertz = 1000.0;
  static const _minLogMel = 15.0;
  static final _logStep = log(6.4) / 27;

  static double _hertzToMel(double hertz) => hertz >= _minLogHertz
      ? _minLogMel + log(hertz / _minLogHertz) / _logStep
      : 3 * hertz / 200;

  static double _melToHertz(double mel) => mel >= _minLogMel
      ? _minLogHertz * exp(_logStep * (mel - _minLogMel))
      : 200 * mel / 3;
}

/// A mixed-radix complex FFT of [WhisperLogMel.fftSize] (400 = 4·4·5·5)
/// points, in place, using the Stockham algorithm.
class _Fft {
  new _(this.size) : _factors = _factorize(size) {
    _cos = Float64List(size);
    _sin = Float64List(size);
    for (var i = 0; i < size; i++) {
      _cos[i] = cos(2 * pi * i / size);
      _sin[i] = -sin(2 * pi * i / size);
    }
    _re = Float64List(size);
    _im = Float64List(size);
  }

  static final instance = _Fft._(WhisperLogMel.fftSize);

  final int size;
  final List<int> _factors;

  /// e^(-2πi·k/size), split into parts.
  late final Float64List _cos, _sin;

  /// Scratch space.
  late final Float64List _re, _im;

  static List<int> _factorize(int n) {
    final factors = <int>[];
    for (final p in const [4, 2, 3, 5]) {
      while (n % p == 0) {
        factors.add(p);
        n ~/= p;
      }
    }
    if (n != 1) factors.add(n);
    return factors;
  }

  void transform(Float64List re, Float64List im) {
    var xr = re, xi = im, yr = _re, yi = _im;
    var n = size; // length of the sub-transforms at this stage
    var s = 1; // stride
    final aRe = Float64List(5), aIm = Float64List(5);
    for (final p in _factors) {
      final m = n ~/ p;
      // twiddle step: e^(-2πi/n) = e^(-2πi·s/size)
      for (var q = 0; q < m; q++) {
        for (var k = 0; k < s; k++) {
          for (var j = 0; j < p; j++) {
            aRe[j] = xr[k + s * (q + m * j)];
            aIm[j] = xi[k + s * (q + m * j)];
          }
          for (var r = 0; r < p; r++) {
            // DFT of size p: sum_j a_j · e^(-2πi·j·r/p)
            var sumRe = 0.0, sumIm = 0.0;
            for (var j = 0; j < p; j++) {
              final t = (j * r % p) * (size ~/ p);
              sumRe += aRe[j] * _cos[t] - aIm[j] * _sin[t];
              sumIm += aRe[j] * _sin[t] + aIm[j] * _cos[t];
            }
            // multiply by e^(-2πi·q·r/n)
            final t = (q * r * s) % size;
            final wRe = _cos[t], wIm = _sin[t];
            yr[k + s * (p * q + r)] = sumRe * wRe - sumIm * wIm;
            yi[k + s * (p * q + r)] = sumRe * wIm + sumIm * wRe;
          }
        }
      }
      n = m;
      s *= p;
      final tr = xr, ti = xi;
      xr = yr;
      xi = yi;
      yr = tr;
      yi = ti;
    }
    if (!identical(xr, re)) {
      re.setAll(0, xr);
      im.setAll(0, xi);
    }
  }
}
