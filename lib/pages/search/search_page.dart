import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/search/search_result_tile.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/search/note_search.dart';
import 'package:saber/data/search/search_indexer.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/home/home.dart';

/// Searches all notes, including the handwriting in them.
class SearchPage extends StatefulWidget {
  const new({super.key, @visibleForTesting this.indexer});

  /// The index to search, or null for [SearchIndexer.instance].
  final SearchIndexer? indexer;

  /// How long to wait after typing or index changes before searching.
  static const searchDelay = Duration(milliseconds: 150);

  /// Opens the search page on top of the current page.
  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (context) => const SearchPage()));

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final indexer = widget.indexer ?? SearchIndexer.instance;
  final controller = TextEditingController();
  Timer? _searchTimer;
  var results = const <SearchResult>[];

  @override
  void initState() {
    super.initState();
    indexer.revision.addListener(_onIndexChanged);
    unawaited(indexer.refresh());
  }

  @override
  void dispose() {
    indexer.revision.removeListener(_onIndexChanged);
    _searchTimer?.cancel();
    controller.dispose();
    super.dispose();
  }

  /// Searches once typing pauses.
  void _scheduleSearch() {
    _searchTimer?.cancel();
    _searchTimer = Timer(SearchPage.searchDelay, _search);
  }

  /// Searches again soon, even if the index keeps changing.
  void _onIndexChanged() {
    _searchTimer ??= Timer(SearchPage.searchDelay, _search);
  }

  void _search() {
    _searchTimer?.cancel();
    _searchTimer = null;
    if (!mounted) return;
    setState(() => results = indexer.search(controller.text));
  }

  void _clear() {
    controller.clear();
    _search();
  }

  void _openSettings() {
    final router = GoRouter.of(context);
    // The home page below would otherwise switch to settings out of sight.
    Navigator.of(context).pop();
    router.go('${RoutePaths.prefixOfHome}/${HomePage.settingsSubpage}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: .search,
          decoration: InputDecoration(
            hintText: t.search.hint,
            border: InputBorder.none,
          ),
          onChanged: (_) => _scheduleSearch(),
          onSubmitted: (_) => _search(),
        ),
        actions: [
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .clearButtonTooltip,
                    onPressed: _clear,
                    icon: const Icon(Icons.close),
                  ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          _IndexingProgress(pending: indexer.pending),
          ValueListenableBuilder(
            valueListenable: indexer.handwriting,
            builder: (context, state, _) => state == .modelMissing
                ? MaterialBanner(
                    leading: const Icon(Icons.draw_outlined),
                    content: Text(t.search.handwritingModelMissing),
                    actions: [
                      TextButton(
                        onPressed: _openSettings,
                        child: Text(t.search.openSettings),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: indexer.handwriting,
              builder: (context, _, _) => _buildResults(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResults(BuildContext context) {
    if (controller.text.trim().isEmpty || results.isEmpty) {
      final message = controller.text.trim().isNotEmpty
          ? t.search.noResults
          : indexer.handwriting.value == .unsupported
          ? t.search.promptWithoutHandwriting
          : t.search.prompt;
      return Center(
        child: Padding(
          padding: const .all(32),
          child: Text(
            message,
            textAlign: .center,
            style: TextTheme.of(context).bodyLarge
                ?.copyWith(color: ColorScheme.of(context).onSurfaceVariant),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const .only(bottom: 16),
      itemCount: results.length,
      separatorBuilder: (context, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final result = results[index];
        return SearchResultTile(
          key: ValueKey(result.entry.path),
          result: result,
          onTap: () => context.push(RoutePaths.editFilePath(result.entry.path)),
        );
      },
    );
  }
}

/// Shows how many notes are still being indexed.
class _IndexingProgress extends StatelessWidget {
  const new({required this.pending});

  final ValueNotifier<int> pending;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: pending,
      builder: (context, pending, _) {
        if (pending <= 0) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            const LinearProgressIndicator(minHeight: 2),
            Padding(
              padding: const .symmetric(horizontal: 16, vertical: 4),
              child: Text(
                t.search.indexing(n: pending),
                style: TextTheme.of(context).bodySmall
                    ?.copyWith(color: ColorScheme.of(context).onSurfaceVariant),
              ),
            ),
          ],
        );
      },
    );
  }
}
