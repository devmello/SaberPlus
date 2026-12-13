import 'package:material_ui/material_ui.dart';
import 'package:saber/data/search/note_search.dart';
import 'package:saber/data/search/search_index.dart';
import 'package:saber/i18n/strings.g.dart';

/// One note in the search results: its name, folder, a snippet of the
/// match and what matched.
class SearchResultTile extends StatelessWidget {
  const new({super.key, required this.result, required this.onTap});

  final SearchResult result;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = TextTheme.of(context);
    final colorScheme = ColorScheme.of(context);
    final highlight = TextStyle(
      fontWeight: .bold,
      color: colorScheme.onPrimaryContainer,
      backgroundColor: colorScheme.primaryContainer,
    );
    final muted = TextStyle(color: colorScheme.onSurfaceVariant);

    final entry = result.entry;
    final page = result.snippetField?.page ?? -1;
    final location = [
      if (entry.folder.isNotEmpty) entry.folder.substring(1),
      if (page >= 0 && entry.pageCount > 1) t.search.page(n: page + 1),
    ].join(' · ');
    final snippet = result.snippet;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const .symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 2,
          children: [
            Text.rich(
              _spans(result.title, highlight),
              style: textTheme.titleMedium,
              maxLines: 1,
              overflow: .ellipsis,
            ),
            if (location.isNotEmpty)
              Text(
                location,
                style: textTheme.bodySmall?.merge(muted),
                maxLines: 1,
                overflow: .ellipsis,
              ),
            if (snippet != null)
              Text.rich(
                _spans(snippet, highlight),
                style: textTheme.bodyMedium?.merge(muted),
                maxLines: 3,
                overflow: .ellipsis,
              ),
            Padding(
              padding: const .only(top: 4),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [for (final kind in result.kinds) _KindLabel(kind)],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static TextSpan _spans(HighlightedText text, TextStyle highlight) => TextSpan(
    children: [
      if (text.cutStart) const TextSpan(text: '…'),
      for (final (part, highlighted) in text.spans)
        TextSpan(text: part, style: highlighted ? highlight : null),
      if (text.cutEnd) const TextSpan(text: '…'),
    ],
  );
}

/// What matched, e.g. "Handwriting".
class _KindLabel extends StatelessWidget {
  const new(this.kind);

  final SearchFieldKind kind;

  static String labelOf(SearchFieldKind kind) => switch (kind) {
    .title => t.search.matched.title,
    .tag => t.search.matched.tag,
    .text => t.search.matched.text,
    .handwriting => t.search.matched.handwriting,
    .math => t.search.matched.math,
    .graph => t.search.matched.graph,
    .photoText => t.search.matched.photoText,
    .recording => t.search.matched.recording,
  };

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: const .all(.circular(4)),
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 6, vertical: 2),
        child: Text(
          labelOf(kind),
          style: TextTheme.of(context).labelSmall
              ?.copyWith(color: colorScheme.onSecondaryContainer),
        ),
      ),
    );
  }
}
