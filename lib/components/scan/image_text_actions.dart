import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/handwriting/handwriting_dialogs.dart';
import 'package:saber/data/handwriting/text_placement.dart';
import 'package:saber/data/scan/image_text.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// "Copy text" and "Insert as text" for pictures in a note.
///
/// The text is found on the device the first time, and then kept on the
/// image (see [ImageText]).
abstract final class ImageTextActions {
  static final log = Logger('ImageTextActions');

  /// Copies the text in [image] to the clipboard.
  static Future<void> copyText(EditorState editor, EditorImage image) async {
    final context = editor.context;
    final text = await _textOf(editor, image);
    if (text == null || !context.mounted) return;
    if (text.isEmpty) return _showSnackBar(context, t.scan.noText);

    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) _showSnackBar(context, t.scan.textCopied);
  }

  /// Puts the text in [image] into the page's typed text, below the image,
  /// as one undo step. See [ImageText.targetLine].
  static Future<void> insertText(EditorState editor, EditorImage image) async {
    if (editor.coreInfo.readOnly) return;
    final context = editor.context;
    final text = await _textOf(editor, image);
    if (text == null || !context.mounted) return;
    if (text.isEmpty) return _showSnackBar(context, t.scan.noText);

    final coreInfo = editor.coreInfo;
    if (image.pageIndex < 0 || image.pageIndex >= coreInfo.pages.length) {
      return;
    }
    final page = coreInfo.pages[image.pageIndex];
    final lines = text.split('\n');
    final controller = page.quill.controller;
    final edit = TextPlacement.plan(
      plainText: controller.document.toPlainText(),
      targetLine: ImageText.targetLine(
        // A background covers the whole page
        imageRect: identical(page.backgroundImage, image)
            ? Offset.zero & page.size
            : image.dstRect,
        pageHeight: coreInfo.isInfinite ? null : page.size.height,
        lineHeight: coreInfo.lineHeight,
        lineCount: lines.length,
      ),
      lines: lines,
    );
    // The editor's Quill listener records this in the undo history and
    // saves the note. ignoreFocus stops Quill from opening the keyboard.
    controller.replaceText(
      edit.index,
      edit.length,
      edit.text,
      null,
      ignoreFocus: true,
    );
  }

  /// The text in [image]. If it hasn't been found yet, finds it and keeps
  /// it on the image. Returns null if that failed or isn't possible.
  static Future<String?> _textOf(EditorState editor, EditorImage image) async {
    final known = image.ocr;
    if (known != null) return known;
    if (!ImageText.canRecognize) return null;

    final context = editor.context;
    final outcome = await runWithProgress(
      context,
      message: t.scan.recognizing,
      task: (_) => ImageText.recognize(image),
    );
    switch (outcome) {
      case TaskSucceeded(:final value):
        image.ocr = value;
        if (editor.mounted && !editor.coreInfo.readOnly) {
          editor.history.markChangedOutsideHistory(); // so it's saved
          editor.autosaveAfterDelay();
        }
        return value;
      case TaskFailed(:final error):
        log.warning('Failed to find the text in image ${image.id}', error);
        if (context.mounted) _showSnackBar(context, t.scan.recognitionFailed);
        return null;
      case TaskCancelled():
        return null;
    }
  }

  static void _showSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// [ImageTextActions] as buttons, for a page's background image
/// in the editor's menu.
class ImageTextButtons extends StatelessWidget {
  const new({super.key, required this.editor, required this.image});

  final EditorState editor;
  final EditorImage image;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const .only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              ImageTextActions.copyText(editor, image);
            },
            icon: const Icon(Icons.copy_all),
            label: Text(t.scan.copyText),
          ),
          if (!editor.coreInfo.readOnly)
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                ImageTextActions.insertText(editor, image);
              },
              icon: const Icon(Icons.text_fields),
              label: Text(t.scan.insertText),
            ),
        ],
      ),
    );
  }
}
