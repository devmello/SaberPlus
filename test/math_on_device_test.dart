import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:saber/data/math/latex_utils.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/on_device_math_recognizer.dart';
import 'package:saber/data/math/onnx_runtime.dart';
import 'package:saber/data/math/texteller/texteller.dart';
import 'package:saber/data/math/texteller/texteller_image.dart';
import 'package:saber/data/math/texteller/texteller_model.dart';

/// Images with TexTeller's output for them, made by the plain Python
/// ONNX Runtime port of TexTeller in the math-to-LaTeX docs.
const _fixtures = 'test/math_fixtures';
const _slugs = ['hand_x_squared', 'hand_fraction', 'typeset_quadratic'];

/// Set both to run the real model, e.g. onnxruntime.dll from the Python
/// onnxruntime package and a folder with [TexTellerModel.files].
final _library = Platform.environment['SABER_ONNXRUNTIME'];
final _modelDirectory = Platform.environment['SABER_TEXTELLER_MODEL'];

Map<String, dynamic> _expected(String slug) =>
    (jsonDecode(File('$_fixtures/expected.json').readAsStringSync())
            as Map<String, dynamic>)[slug]
        as Map<String, dynamic>;

Uint8List _png(String slug) => File('$_fixtures/$slug.png').readAsBytesSync();

void main() {
  group('TexTellerImage', () {
    test('sizes like torchvision Resize(447, max_size=448)', () {
      expect(TexTellerImage.fitSize(100, 100), (447, 447));
      expect(TexTellerImage.fitSize(1000, 100), (448, 44));
      expect(TexTellerImage.fitSize(100, 120), (373, 448));
      expect(TexTellerImage.fitSize(447, 448), (447, 448));
    });

    test('trims to the content', () {
      final image = GrayImage(5, 4)..pixels.fillRange(0, 20, 250);
      image.pixels[1 * 5 + 2] = 0;
      image.pixels[2 * 5 + 3] = 100;
      final trimmed = TexTellerImage.trim(image);
      expect((trimmed.width, trimmed.height), (2, 2));
      expect(trimmed.pixels, [0, 250, 250, 100]);
    });

    test('keeps an image without content', () {
      final image = GrayImage(3, 3)..pixels.fillRange(0, 9, 255);
      expect(TexTellerImage.trim(image), same(image));
    });

    for (final slug in _slugs) {
      test('matches Pillow on $slug', () {
        final image = img.decodePng(_png(slug))!;
        final resized = TexTellerImage.resizeToFit(
          TexTellerImage.trim(TexTellerImage.grayscale(image)),
        );
        final expected = img.decodePng(
          File('$_fixtures/$slug.resized.png').readAsBytesSync(),
        )!;
        expect([
          resized.height,
          resized.width,
        ], _expected(slug)['resized'] as List);
        var mismatches = 0;
        for (final pixel in expected) {
          if (resized.at(pixel.x, pixel.y) != pixel.r) mismatches++;
        }
        expect(mismatches, 0);
      });
    }

    test('normalizes and pads to 448 x 448', () {
      final pixels = TexTellerImage.fromPng(_png('hand_fraction'));
      expect(pixels.length, 448 * 448);
      // Padding is 0; white is above it, ink below.
      expect(pixels.last, 0);
      expect(pixels.reduce(max), greaterThan(0));
      expect(pixels.reduce(min), lessThan(-6));
    });

    test('rejects a non-PNG', () {
      expect(() => TexTellerImage.fromPng(Uint8List(8)), throwsFormatException);
    });
  });

  group('TexTellerTokenizer', () {
    final tokenizer = TexTellerTokenizer(
      vocab: {
        '<s>': 0,
        '<pad>': 1,
        '</s>': 2,
        '<unk>': 3,
        'x': 4,
        'Ġ=': 5, // a space and =
        'Ã©': 6, // the UTF-8 bytes of é
      },
      addedTokens: {r'\frac': 7},
    );

    test('decodes byte-level tokens and LaTeX tokens', () {
      expect(tokenizer.decode([0, 4, 5, 7, 6, 2]), r'x =\fracé');
    });

    test('skips special tokens and trims', () {
      expect(tokenizer.decode([0, 5, 1, 3, 4, 2]), '=x');
    });
  });

  group('generateTexTeller', () {
    test('decodes greedily until the end token', () {
      final backend = _FakeBackend([5, 6, TexTellerTokens.end]);
      final result = generateTexTeller(backend, Float32List(0));
      expect(result.ids, [5, 6]);
      expect(result.complete, isTrue);
      expect(backend.inputs, [TexTellerTokens.start, 5, 6]);
      final p = exp(10) / (exp(10) + _FakeBackend.vocabSize - 1);
      expect(result.confidence, closeTo(p, 1e-9));
      expect(backend.released, [2, 'encoded']);
    });

    test('stops at the token limit', () {
      final backend = _FakeBackend(List.filled(10, 7));
      final result = generateTexTeller(backend, Float32List(0), maxTokens: 3);
      expect(result.ids, [7, 7, 7]);
      expect(result.complete, isFalse);
      expect(backend.released, [2, 'encoded']);
    });
  });

  group('TexTellerModel.download', () {
    late Directory directory;
    setUp(() => directory = Directory.systemTemp.createTempSync('saber_math'));
    tearDown(() => directory.deleteSync(recursive: true));

    final content = utf8.encode('model bytes');
    final file = TexTellerModelFile(
      'onnx/model.onnx',
      'model.onnx',
      content.length,
      sha256.convert(content).toString(),
    );

    test('downloads from the pinned revision and verifies', () async {
      final requested = <Uri>[];
      final progress = <int>[];
      final client = MockClient((request) async {
        requested.add(request.url);
        return http.Response.bytes(content, 200);
      });
      await TexTellerModel.download(
        directory,
        client: client,
        files: [file],
        onProgress: (received, total) => progress.add(received),
      );
      expect(
        requested.single.toString(),
        'https://huggingface.co/onnx-community/TexTeller3-ONNX/resolve/'
        '${TexTellerModel.revision}/onnx/model.onnx',
      );
      expect(
        File(p.join(directory.path, 'model.onnx')).readAsBytesSync(),
        content,
      );
      expect(progress.last, content.length);

      // Nothing is downloaded again.
      await TexTellerModel.download(directory, client: client, files: [file]);
      expect(requested, hasLength(1));
    });

    test('rejects a file with the wrong contents', () async {
      final client = MockClient(
        (request) async => http.Response.bytes(utf8.encode('model bytez'), 200),
      );
      await expectLater(
        TexTellerModel.download(directory, client: client, files: [file]),
        throwsA(isA<TexTellerDownloadException>()),
      );
      expect(directory.listSync(), isEmpty);
    });

    test('reports HTTP errors', () async {
      final client = MockClient((request) async => http.Response('', 404));
      await expectLater(
        TexTellerModel.download(directory, client: client, files: [file]),
        throwsA(isA<TexTellerDownloadException>()),
      );
      expect(directory.listSync(), isEmpty);
    });

    test('is not installed in an empty folder', () async {
      expect(await TexTellerModel.isInstalled(directory), isFalse);
    });
  });

  group(
    'with the real model',
    skip: _library == null || _modelDirectory == null
        ? 'Set SABER_ONNXRUNTIME and SABER_TEXTELLER_MODEL to run'
        : false,
    () {
      test('generates the same tokens as the Python port', () {
        final runtime = OnnxRuntime.open(_library);
        final encoder = runtime.openSession(
          p.join(_modelDirectory!, TexTellerModel.encoder.name),
        );
        final decoder = runtime.openSession(
          p.join(_modelDirectory!, TexTellerModel.decoder.name),
        );
        try {
          final backend = OrtTexTellerBackend(
            runtime,
            encoder: encoder,
            decoder: decoder,
          );
          for (final slug in _slugs) {
            final result = generateTexTeller(
              backend,
              TexTellerImage.fromPng(_png(slug)),
            );
            expect(result.ids, _expected(slug)['ids'], reason: slug);
            expect(result.complete, isTrue);
            expect(result.confidence, inInclusiveRange(0.5, 1));
          }
        } finally {
          encoder.close();
          decoder.close();
          runtime.close();
        }
      }, timeout: const Timeout(Duration(minutes: 3)));

      test('recognizes in a background isolate', () async {
        final recognizer = OnDeviceMathRecognizer(
          modelDirectory: _modelDirectory!,
          libraryPath: _library,
        );
        for (final slug in _slugs) {
          final result = await recognizer.recognize(MathInput(png: _png(slug)));
          expect(
            result.latex,
            normalizeLatex(_expected(slug)['latex'] as String),
            reason: slug,
          );
          expect(result.engine, 'on-device');
        }
      }, timeout: const Timeout(Duration(minutes: 3)));

      test('reports a missing model', () async {
        final recognizer = OnDeviceMathRecognizer(
          modelDirectory: p.join(_modelDirectory!, 'missing'),
          libraryPath: _library,
        );
        await expectLater(
          recognizer.recognize(MathInput(png: _png('hand_fraction'))),
          throwsA(isA<MathModelError>()),
        );
      });
    },
  );
}

/// Emits [script] one token per step, with logits of 10 for that token
/// and 0 for the rest. Its cache is the step number.
class _FakeBackend implements TexTellerBackend<String, int> {
  new(this.script);

  static const vocabSize = 8;

  final List<int> script;
  final inputs = <int>[];
  final released = <Object>[];

  @override
  String encode(Float32List pixels) => 'encoded';

  @override
  (Float32List, int) decode(int token, String encoded, int? cache) {
    inputs.add(token);
    final step = cache == null ? 0 : cache + 1;
    return (Float32List(vocabSize)..[script[step]] = 10, step);
  }

  @override
  void releaseEncoded(String encoded) => released.add(encoded);

  @override
  void releaseCache(int cache) => released.add(cache);
}
