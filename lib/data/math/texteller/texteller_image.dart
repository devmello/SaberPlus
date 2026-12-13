import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Prepares an image for TexTeller's encoder, matching TexTeller's own
/// preprocessing (texteller/utils/image.py): grayscale, trim the border,
/// resize so it fits 448 x 448, normalize, and pad.
abstract final class TexTellerImage {
  static const size = 448;
  static const mean = 0.9545467;
  static const std = 0.15394445;

  /// Pixels further than this from the background colour are content.
  static const trimThreshold = 15;

  /// The encoder input for [png]: 448 x 448 floats, row by row.
  ///
  /// Throws [FormatException] if [png] can't be decoded.
  static Float32List fromPng(Uint8List png) {
    final image = img.decodePng(png);
    if (image == null) throw const FormatException('Not a PNG');
    return normalize(resizeToFit(trim(grayscale(image))));
  }

  /// The image on white, as gray levels like TexTeller's
  /// `0.2989 R + 0.587 G + 0.114 B`, truncated.
  static GrayImage grayscale(img.Image image) {
    final gray = GrayImage(image.width, image.height);
    for (final pixel in image) {
      final scale = 255 / pixel.maxChannelValue;
      final alpha = (pixel.a * scale).round();
      int channel(num value) => _overWhite((value * scale).round(), alpha);
      gray.pixels[pixel.y * gray.width + pixel.x] =
          (0.2989 * channel(pixel.r) +
                  0.587 * channel(pixel.g) +
                  0.114 * channel(pixel.b))
              .floor();
    }
    return gray;
  }

  /// [value] with [alpha] over opaque white, with the integer arithmetic
  /// of Pillow's `Image.alpha_composite` (libImaging/AlphaComposite.c).
  static int _overWhite(int value, int alpha) {
    if (alpha == 0) return 255;
    const precisionBits = 7;
    final blended =
        (value * alpha + 255 * (255 - alpha)) * (1 << precisionBits) +
        (0x80 << precisionBits);
    return (((blended >> 8) + blended) >> 8) >> precisionBits;
  }

  /// Crops to the content, taking the most common corner as background.
  static GrayImage trim(GrayImage image) {
    final w = image.width, h = image.height;
    final corners = [
      image.at(0, 0),
      image.at(w - 1, 0),
      image.at(0, h - 1),
      image.at(w - 1, h - 1),
    ];
    // TexTeller breaks ties arbitrarily; this takes the first corner.
    final background = corners.reduce(
      (a, b) =>
          corners.where((c) => c == b).length >
              corners.where((c) => c == a).length
          ? b
          : a,
    );
    var left = w, top = h, right = -1, bottom = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if ((image.at(x, y) - background).abs() > trimThreshold) {
          left = min(left, x);
          right = max(right, x);
          top = min(top, y);
          bottom = max(bottom, y);
        }
      }
    }
    if (right < 0) return image;
    return image.crop(left, top, right - left + 1, bottom - top + 1);
  }

  /// The size torchvision's `Resize(447, max_size=448)` gives.
  static (int width, int height) fitSize(int width, int height) {
    final short = min(width, height), long = max(width, height);
    var newShort = size - 1;
    var newLong = (newShort * long / short).floor();
    if (newLong > size) {
      newShort = (size * newShort / newLong).floor();
      newLong = size;
    }
    return width <= height ? (newShort, newLong) : (newLong, newShort);
  }

  static GrayImage resizeToFit(GrayImage image) {
    final (width, height) = fitSize(image.width, image.height);
    return image.resize(width, height);
  }

  /// Normalizes [image] into the top-left of a padded 448 x 448 square.
  static Float32List normalize(GrayImage image) {
    final out = Float32List(size * size);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        out[y * size + x] = (image.at(x, y) / 255 - mean) / std;
      }
    }
    return out;
  }
}

/// An 8-bit grayscale image.
class GrayImage {
  new(this.width, this.height) : pixels = Uint8List(width * height);

  new _(this.width, this.height, this.pixels);

  final int width, height;
  final Uint8List pixels;

  int at(int x, int y) => pixels[y * width + x];

  GrayImage crop(int left, int top, int width, int height) {
    final out = GrayImage(width, height);
    for (var y = 0; y < height; y++) {
      out.pixels.setRange(
        y * width,
        (y + 1) * width,
        pixels,
        (top + y) * this.width + left,
      );
    }
    return out;
  }

  /// Resizes like Pillow's bicubic filter (Image.resize), which is
  /// antialiased when shrinking: horizontally, then vertically, with
  /// Pillow's fixed-point arithmetic so the result is identical.
  GrayImage resize(int newWidth, int newHeight) {
    var image = this;
    if (newWidth != width) image = image._resample(newWidth, horizontal: true);
    if (newHeight != height) {
      image = image._resample(newHeight, horizontal: false);
    }
    return image;
  }

  GrayImage _resample(int newSize, {required bool horizontal}) {
    final inSize = horizontal ? width : height;
    final coefficients = _Coefficients(inSize, newSize);
    final outWidth = horizontal ? newSize : width;
    final outHeight = horizontal ? height : newSize;
    final out = Uint8List(outWidth * outHeight);
    for (var y = 0; y < outHeight; y++) {
      for (var x = 0; x < outWidth; x++) {
        final i = horizontal ? x : y;
        final start = coefficients.starts[i];
        final weights = coefficients.weights[i];
        var sum = 1 << (_Coefficients.precisionBits - 1);
        for (var k = 0; k < weights.length; k++) {
          sum +=
              weights[k] * (horizontal ? at(start + k, y) : at(x, start + k));
        }
        out[y * outWidth + x] = _Coefficients.clip8(sum);
      }
    }
    return GrayImage._(outWidth, outHeight, out);
  }
}

/// Pillow's resampling weights for one axis (`precompute_coeffs` and
/// `normalize_coeffs_8bpc` in libImaging/Resample.c).
class _Coefficients {
  new(int inSize, int outSize) {
    final scale = inSize / outSize;
    final filterScale = max(scale, 1.0);
    final support = _support * filterScale;
    final inverseScale = 1.0 / filterScale;
    for (var i = 0; i < outSize; i++) {
      final center = (i + 0.5) * scale;
      final start = max((center - support + 0.5).truncate(), 0);
      final end = min((center + support + 0.5).truncate(), inSize);
      final weights = [
        for (var x = start; x < end; x++)
          _bicubic((x - center + 0.5) * inverseScale),
      ];
      final total = weights.fold(0.0, (a, b) => a + b);
      starts.add(start);
      this.weights.add([
        for (final w in weights) _toFixed(total == 0 ? w : w / total),
      ]);
    }
  }

  final starts = <int>[];
  final weights = <List<int>>[];

  static const precisionBits = 32 - 8 - 2;

  static int _toFixed(double weight) => weight < 0
      ? (-0.5 + weight * (1 << precisionBits)).truncate()
      : (0.5 + weight * (1 << precisionBits)).truncate();

  static int clip8(int value) {
    if (value >= 1 << precisionBits << 8) return 255;
    if (value <= 0) return 0;
    return value >> precisionBits;
  }

  static const _support = 2.0;
  static const _a = -0.5;

  static double _bicubic(double x) {
    x = x.abs();
    if (x < 1) return ((_a + 2) * x - (_a + 3)) * x * x + 1;
    if (x < 2) return (((x - 5) * x + 8) * x - 4) * _a;
    return 0;
  }
}
