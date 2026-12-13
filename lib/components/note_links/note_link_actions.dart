import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show
        Attribute,
        Leaf,
        LinkAttribute,
        QuillController,
        QuillToolbarCustomButtonOptions;
import 'package:flutter_quill/quill_delta.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/note_links/note_picker_dialog.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/note_links/note_links.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:super_clipboard/super_clipboard.dart';

final _log = Logger('NoteLinks');

/// Opens the note that [url] links to.
/// Shows a message if the note doesn't exist anymore
/// (e.g. it was renamed, moved or deleted).
///
/// Does nothing if [url] links to [currentPath] (the note that's open).
void openNoteLink(BuildContext context, String url, {String? currentPath}) {
  final path = NoteLinks.pathOf(url);
  if (path == null || path == currentPath) return;

  final exists =
      FileManager.doesFileExist('$path${Editor.extension}') ||
      FileManager.doesFileExist('$path${Editor.extensionOldJson}');
  if (!exists) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(t.noteLinks.missing(name: NoteLinks.nameOf(path))),
        ),
      );
    return;
  }

  context.push(RoutePaths.editFilePath(path));
}

/// For `QuillEditorConfig.customRecognizerBuilder`:
/// lets a tap on a link to a note open it.
/// Other links keep Quill's default behaviour.
GestureRecognizer? Function(Attribute attribute, Leaf leaf)
noteLinkRecognizerBuilder(BuildContext context, {String? currentPath}) {
  return (Attribute attribute, _) {
    if (attribute.key != Attribute.link.key) return null;
    final url = attribute.value;
    if (url is! String || !NoteLinks.isNoteLink(url)) return null;
    return TapGestureRecognizer()
      ..onTap = () => openNoteLink(context, url, currentPath: currentPath);
  };
}

/// Inserts a link to the note at [path] at the cursor of [controller],
/// as one change (so one undo removes it).
///
/// If text is selected, the selection becomes the link.
/// Otherwise, the note's name is inserted as the link's text.
void insertNoteLink(QuillController controller, String path) {
  final link = NoteLinks.linkTo(path);
  final selection = controller.selection;
  final documentEnd = controller.document.length - 1;

  if (selection.isValid && !selection.isCollapsed) {
    controller.formatText(
      selection.start,
      selection.end - selection.start,
      LinkAttribute(link),
    );
    return;
  }

  final index = selection.isValid
      ? selection.baseOffset.clamp(0, documentEnd)
      : documentEnd;
  final name = NoteLinks.nameOf(path);
  controller.replaceText(
    index,
    0,
    Delta()..insert(name, {Attribute.link.key: link}),
    TextSelection.collapsed(offset: index + name.length),
  );
}

/// Lets the user pick a note and inserts a link to it into [controller].
Future<void> pickAndInsertNoteLink(
  BuildContext context,
  QuillController controller,
) async {
  final currentPath = context
      .findAncestorStateOfType<EditorState>()
      ?.coreInfo
      .filePath;
  final path = await showNotePicker(context, exclude: currentPath);
  if (path == null) return;
  insertNoteLink(controller, path);
}

/// The "Link to a note" button of the text toolbar.
QuillToolbarCustomButtonOptions noteLinkToolbarButton(
  BuildContext context,
  QuillController controller,
) {
  return QuillToolbarCustomButtonOptions(
    icon: const Icon(Icons.description_outlined),
    tooltip: t.noteLinks.insert,
    onPressed: () => pickAndInsertNoteLink(context, controller),
  );
}

/// Copies a link to the note at [path], so it can be pasted into
/// typed text (as a link, where pasting rich text is supported)
/// or shared as plain text.
///
/// [context] is only used before the first await,
/// so it may be closed right after calling this.
Future<void> copyNoteLink(BuildContext context, String path) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final link = NoteLinks.linkTo(path);
  final name = NoteLinks.nameOf(path);
  final html =
      '<a href="${const HtmlEscape(.attribute).convert(link)}">'
      '${const HtmlEscape().convert(name)}</a>';

  var copied = false;
  final clipboard = SystemClipboard.instance;
  if (clipboard != null) {
    try {
      await clipboard.write([
        DataWriterItem()
          ..add(Formats.htmlText(html))
          ..add(Formats.plainText(link)),
      ]);
      copied = true;
    } catch (e) {
      _log.warning('Could not copy the link as rich text: $e');
    }
  }
  if (!copied) await Clipboard.setData(ClipboardData(text: link));

  if (!(messenger?.mounted ?? false)) return;
  messenger!
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t.noteLinks.copied)));
}
