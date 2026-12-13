import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/search/search_page.dart';

/// Opens the [SearchPage], for the app bars of the home pages.
class const NoteSearchButton({super.key}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return IconButton(
      padding: const .all(4),
      constraints: const BoxConstraints(
        minWidth: kMinInteractiveDimension,
        minHeight: kMinInteractiveDimension,
      ),
      tooltip: t.search.tooltip,
      onPressed: () => SearchPage.open(context),
      icon: const AdaptiveIcon(
        icon: Icons.search,
        cupertinoIcon: CupertinoIcons.search,
      ),
    );
  }
}
