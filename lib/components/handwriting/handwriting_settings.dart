import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_dropdown.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/handwriting/handwriting_backend.dart';
import 'package:saber/data/handwriting/handwriting_languages.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

/// The "Handwriting recognition" section of the settings page.
///
/// Shows nothing on platforms without a handwriting recognizer.
class HandwritingSettingsSection extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    if (!HandwritingBackend.isAvailable) return const SizedBox.shrink();

    final appDefault = HandwritingLanguages.defaultTagFor(
      LocaleSettings.currentLocale.languageTag,
    );
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SettingsSubtitle(subtitle: t.handwriting.settings.title),
        SettingsDropdown<String>(
          title: t.handwriting.settings.language,
          icon: Icons.translate,
          pref: stows.handwritingLanguage,
          options: [
            ToggleButtonsOption(
              '',
              Text(
                t.handwriting.settings.languageAuto(
                  language: HandwritingLanguages.nameOf(appDefault),
                ),
              ),
            ),
            for (final MapEntry(key: tag, value: name)
                in HandwritingLanguages.names.entries)
              ToggleButtonsOption(tag, Text(name)),
          ],
        ),
        const HandwritingModelTile(),
        SettingsSwitch(
          title: t.handwriting.settings.replaceStrokes,
          subtitle: t.handwriting.settings.replaceStrokesDescription,
          icon: Icons.find_replace,
          pref: stows.handwritingReplaceStrokes,
        ),
      ],
    );
  }
}

enum _ModelStatus { checking, notDownloaded, downloading, downloaded, error }

/// Shows whether the current language's model is downloaded,
/// with a button to download or delete it.
class HandwritingModelTile extends StatefulWidget {
  const new({super.key});

  @override
  State<HandwritingModelTile> createState() => _HandwritingModelTileState();
}

class _HandwritingModelTileState extends State<HandwritingModelTile> {
  static final log = Logger('HandwritingModelTile');

  var _status = _ModelStatus.checking;
  late var _languageTag = HandwritingBackend.languageTag;

  @override
  void initState() {
    super.initState();
    stows.handwritingLanguage.addListener(_onLanguageChanged);
    _check();
  }

  @override
  void dispose() {
    stows.handwritingLanguage.removeListener(_onLanguageChanged);
    super.dispose();
  }

  void _onLanguageChanged() {
    _languageTag = HandwritingBackend.languageTag;
    _check();
  }

  void _setStatus(_ModelStatus status) {
    if (mounted) setState(() => _status = status);
  }

  Future<void> _check() async {
    final tag = _languageTag;
    _setStatus(.checking);
    try {
      final downloaded = await HandwritingBackend.current.isModelDownloaded(
        tag,
      );
      if (tag != _languageTag) return; // the language changed meanwhile
      _setStatus(downloaded ? .downloaded : .notDownloaded);
    } catch (e, st) {
      log.warning('Failed to check model for $tag', e, st);
      if (tag == _languageTag) _setStatus(.error);
    }
  }

  Future<void> _download() async {
    final tag = _languageTag;
    _setStatus(.downloading);
    try {
      await HandwritingBackend.current.downloadModel(tag);
    } catch (e, st) {
      log.warning('Failed to download model for $tag', e, st);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(t.handwriting.download.failed)));
      }
    }
    if (tag == _languageTag) await _check();
  }

  Future<void> _delete() async {
    final tag = _languageTag;
    _setStatus(.checking);
    try {
      await HandwritingBackend.current.deleteModel(tag);
    } catch (e, st) {
      log.warning('Failed to delete model for $tag', e, st);
    }
    if (tag == _languageTag) await _check();
  }

  @override
  Widget build(BuildContext context) {
    final size = HandwritingBackend.current.approximateModelSizeMb;
    final strings = t.handwriting.settings;
    final subtitle = switch (_status) {
      .checking => '',
      .notDownloaded =>
        size == null
            ? strings.modelNotDownloadedUnknownSize
            : strings.modelNotDownloaded(size: size),
      .downloading => strings.modelDownloading,
      .downloaded => strings.modelDownloaded,
      .error => strings.modelCheckFailed,
    };
    final Widget trailing = switch (_status) {
      .checking || .downloading => const SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 3),
      ),
      .notDownloaded || .error => FilledButton.tonal(
        onPressed: _download,
        child: Text(strings.download),
      ),
      .downloaded => OutlinedButton(
        onPressed: _delete,
        child: Text(strings.delete),
      ),
    };

    return ListTile(
      contentPadding: const .symmetric(vertical: 4, horizontal: 16),
      leading: Icon(
        _status == .downloaded ? Icons.offline_pin : Icons.download,
      ),
      title: Text(
        '${strings.model}: ${HandwritingLanguages.nameOf(_languageTag)}',
        style: const TextStyle(fontSize: 18),
      ),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 13)),
      trailing: trailing,
    );
  }
}
