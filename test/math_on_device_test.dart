import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/math/latex_utils.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/on_device_math_recognizer.dart';
import 'package:saber/data/math/onnx_runtime.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/data/math/texteller/texteller.dart';
import 'package:saber/data/math/texteller/texteller_image.dart';
import 'package:saber/data/math/texteller/texteller_model.dart';
import 'package:sbn/has_size.dart';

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

    test('keeps the runners-up at each step', () {
      final backend = _FakeBackend([5, TexTellerTokens.end], runnerUp: 6);
      final result = generateTexTeller(backend, Float32List(0));
      final step = result.steps.single;
      expect(step.id, 5);
      expect(step.alternatives.first.$1, 6);
      expect(step.alternatives, hasLength(4));
      final total =
          step.probability + step.alternatives.fold(0.0, (a, b) => a + b.$2);
      expect(total, lessThanOrEqualTo(1 + 1e-9));
      expect(step.alternatives.first.$2, greaterThan(step.alternatives[1].$2));
    });

    test('stops at the token limit', () {
      final backend = _FakeBackend(List.filled(10, 7));
      final result = generateTexTeller(backend, Float32List(0), maxTokens: 3);
      expect(result.ids, [7, 7, 7]);
      expect(result.complete, isFalse);
      expect(backend.released, [2, 'encoded']);
    });
  });

  group('OnDeviceMathRecognizer.locateTokens', () {
    // \[x^{2}=4\] as TexTeller writes it, one piece per token.
    const pieces = [r'\[', 'x', '^{', '2', '}', '=', '4', r'\]'];
    TexTellerStep step(
      int id,
      double p, [
      List<(int, double)> alt = const [],
    ]) => TexTellerStep(id, p, alt);
    const pieceOf = {
      100: r'\[',
      101: 'x',
      102: '^{',
      103: '2',
      104: '}',
      105: '=',
      106: '4',
      107: r'\]',
      108: ' x',
      109: r' \times',
      110: 'X',
      111: '',
      112: '{',
    };

    test('finds each token in the normalized LaTeX', () {
      final tokens = OnDeviceMathRecognizer.locateTokens(
        latex: 'x^{2}=4',
        pieces: pieces,
        steps: [
          step(100, 1),
          step(101, 0.6, [
            (109, 0.2),
            (108, 0.1),
            (112, 0.06),
            (110, 0.01),
            (111, 0.05),
          ]),
          for (var id = 102; id <= 107; id++) step(id, 0.99),
        ],
        pieceOf: (id) => pieceOf[id]!,
      );
      expect(
        [for (final t in tokens) 'x^{2}=4'.substring(t.start, t.end)],
        ['x', '^{', '2', '}', '=', '4'],
        reason: r'\[ and \] are stripped by normalizeLatex',
      );
      final x = tokens.first;
      expect(x.confidence, closeTo(0.7, 1e-9), reason: 'x and " x" merge');
      expect(x.alternatives.single.latex, r'\times');
      expect(x.alternatives.single.confidence, closeTo(0.2, 1e-9));
    });

    test('clips tokens that include the stripped delimiters', () {
      final tokens = OnDeviceMathRecognizer.locateTokens(
        latex: r'\frac{1}{2}',
        pieces: const [r'\[\', 'frac', '{', '1', '}{', '2', r'}\]'],
        steps: [
          for (var i = 0; i < 7; i++) step(i, 0.5, [(110, 0.4)]),
        ],
        pieceOf: (id) => pieceOf[id]!,
      );
      expect(
        [for (final t in tokens) r'\frac{1}{2}'.substring(t.start, t.end)],
        ['\\', 'frac', '{', '1', '}{', '2', '}'],
      );
      expect(tokens.first.alternatives, isEmpty);
      expect(tokens.last.alternatives, isEmpty);
      expect(tokens[1].alternatives.single.latex, 'X');
    });

    test('handles tokens with a leading space', () {
      final tokens = OnDeviceMathRecognizer.locateTokens(
        latex: r'a= \pi',
        pieces: const ['a', '=', r' \pi'],
        steps: [step(1, 1), step(2, 1), step(3, 1)],
        pieceOf: (_) => '',
      );
      expect((tokens.last.start, tokens.last.end), (3, 6));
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

  test('reports a missing ONNX Runtime, and tries again next time', () async {
    final recognizer = OnDeviceMathRecognizer(
      modelDirectory: 'missing',
      libraryPath: p.join('missing', OnnxRuntime.defaultLibraryName),
    );
    final loads = OnDeviceMathRecognizer.debugLoads;
    for (var i = 0; i < 2; i++) {
      await expectLater(
        recognizer.recognize(MathInput(png: _png('hand_fraction'))),
        throwsA(isA<MathModelError>()),
      );
      expect(OnDeviceMathRecognizer.isLoaded, isFalse);
    }
    expect(OnDeviceMathRecognizer.debugLoads - loads, 2);
  });

  group(
    'with the real model',
    skip: _library == null || _modelDirectory == null
        ? 'Set SABER_ONNXRUNTIME and SABER_TEXTELLER_MODEL to run'
        : false,
    () {
      test('reads small tilted writing in a thick pen', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        // A tilted 1+1= about 50 tall, in the default pen with pressure
        // (about 7.4 wide), as written on the Galaxy Tab.
        Stroke line(double x1, double y1, double x2, double y2) {
          final stroke = Stroke(
            color: Colors.black,
            pressureEnabled: false,
            options: StrokeOptions(size: 8),
            pageIndex: 0,
            page: const HasSize(EditorPage.defaultSize),
            toolId: .fountainPen,
          );
          final from = Offset(x1, y1) / 1.44, to = Offset(x2, y2) / 1.44;
          final n = ((to - from).distance / 2).ceil();
          for (var i = 0; i <= n; i++) {
            stroke.addPoint(Offset.lerp(from, to, i / n)!);
          }
          stroke.options.isComplete = true;
          return stroke;
        }

        final strokes = [
          line(895, 1219, 925, 1265),
          line(940, 1223, 943, 1245),
          line(931, 1235, 949, 1232),
          line(955, 1215, 970, 1235),
          line(982, 1199, 1009, 1192),
          line(983, 1210, 1010, 1207),
        ];
        final recognizer = OnDeviceMathRecognizer(
          modelDirectory: _modelDirectory!,
          libraryPath: _library,
        );
        final raster = await SelectionRasterizer.rasterize(strokes);
        final result = await recognizer.recognize(
          MathInput(png: raster.png, strokes: strokes),
        );
        expect(result.latex, '1+1=');
        expect(result.confidence, greaterThan(0.9));
      });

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
            expect(result.steps, hasLength(result.ids.length));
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
          expect(
            result.tokens
                .map((t) => result.latex.substring(t.start, t.end))
                .join(),
            result.latex.replaceAll(' ', ''),
            reason: 'every symbol is located',
          );
          for (final token in result.tokens) {
            expect(token.confidence, inInclusiveRange(0, 1));
          }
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
        expect(OnDeviceMathRecognizer.isLoaded, isFalse, reason: 'tries again');
      });

      test('keeps the model loaded between recognitions', () async {
        addTearDown(OnDeviceMathRecognizer.release);
        final recognizer = OnDeviceMathRecognizer(
          modelDirectory: _modelDirectory!,
          libraryPath: _library,
        );
        final loads = OnDeviceMathRecognizer.debugLoads;
        recognizer.warmUp();
        expect(OnDeviceMathRecognizer.isLoaded, isTrue);
        final results = await Future.wait([
          for (final slug in [..._slugs, ..._slugs])
            recognizer.recognize(MathInput(png: _png(slug))),
        ]);
        expect(results.map((r) => r.latex), [
          for (final slug in [..._slugs, ..._slugs])
            normalizeLatex(_expected(slug)['latex'] as String),
        ]);
        expect(OnDeviceMathRecognizer.debugLoads - loads, 1);

        OnDeviceMathRecognizer.release();
        expect(OnDeviceMathRecognizer.isLoaded, isFalse);
        await recognizer.recognize(MathInput(png: _png(_slugs.first)));
        expect(OnDeviceMathRecognizer.debugLoads - loads, 2);
      }, timeout: const Timeout(Duration(minutes: 3)));

      test('frees the model after a while without use', () async {
        addTearDown(OnDeviceMathRecognizer.release);
        final keepLoaded = OnDeviceMathRecognizer.keepLoaded;
        OnDeviceMathRecognizer.keepLoaded = const Duration(milliseconds: 300);
        addTearDown(() => OnDeviceMathRecognizer.keepLoaded = keepLoaded);
        final recognizer = OnDeviceMathRecognizer(
          modelDirectory: _modelDirectory!,
          libraryPath: _library,
        );
        await recognizer.recognize(MathInput(png: _png(_slugs.first)));
        expect(OnDeviceMathRecognizer.isLoaded, isTrue);
        await Future<void>.delayed(const Duration(seconds: 1));
        expect(OnDeviceMathRecognizer.isLoaded, isFalse);
      }, timeout: const Timeout(Duration(minutes: 3)));
    },
  );
}

/// Emits [script] one token per step, with logits of 10 for that token
/// and 0 for the rest. Its cache is the step number.
class _FakeBackend implements TexTellerBackend<String, int> {
  new(this.script, {this.runnerUp});

  /// A token scoring 9 at every step, just behind the chosen one.
  final int? runnerUp;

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
    final logits = Float32List(vocabSize);
    if (runnerUp != null) logits[runnerUp!] = 9;
    logits[script[step]] = 10;
    return (logits, step);
  }

  @override
  void releaseEncoded(String encoded) => released.add(encoded);

  @override
  void releaseCache(int cache) => released.add(cache);
}
