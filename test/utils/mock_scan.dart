import 'package:saber/data/scan/scan_backend.dart';

/// A [PageScanner] for tests, so the UI can be tested without ML Kit.
class MockPageScanner implements PageScanner {
  new({this.paths = const [], this.error});

  /// The scanned pages to return. Empty means the user cancelled.
  List<String> paths;

  /// If set, scanning throws this.
  ScanException? error;

  var scanCount = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<List<String>> scanPages() async {
    scanCount++;
    if (error case final error?) throw error;
    return paths;
  }
}

/// An [ImageTextRecognizer] for tests, so the UI can be tested without
/// ML Kit.
class MockImageTextRecognizer implements ImageTextRecognizer {
  new({this.text = 'Hello\nworld', this.isAvailable = true});

  /// The text found in every image.
  String text;

  @override
  final bool isAvailable;

  /// The files that were recognized.
  final paths = <String>[];

  @override
  Future<String> recognizeFile(String path) async {
    paths.add(path);
    return text;
  }
}
