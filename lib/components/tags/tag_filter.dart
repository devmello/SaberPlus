import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/tags/tag_index.dart';
import 'package:saber/i18n/strings.g.dart';

/// The tags of a note, under its title on the home pages.
class PreviewTags extends StatefulWidget {
  const new({super.key, required this.filePath, this.tagIndex});

  final String filePath;

  /// Defaults to [TagIndex.instance].
  final TagIndex? tagIndex;

  /// At most this many tags are shown, then "+n".
  static const maxShown = 3;

  @override
  State<PreviewTags> createState() => _PreviewTagsState();
}

class _PreviewTagsState extends State<PreviewTags> {
  TagIndex get tagIndex => widget.tagIndex ?? TagIndex.instance;

  @override
  void initState() {
    super.initState();
    tagIndex.request(widget.filePath);
  }

  @override
  void didUpdateWidget(PreviewTags oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      tagIndex.request(widget.filePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tagIndex,
      builder: (context, _) {
        final tags = tagIndex.tagsOf(widget.filePath);
        if (tags.isEmpty) return const SizedBox.shrink();
        final hidden = tags.length - PreviewTags.maxShown;
        return Padding(
          padding: const .fromLTRB(8, 0, 8, 8),
          child: Semantics(
            label: t.tags.title,
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final tag in tags.take(PreviewTags.maxShown))
                  _TagLabel(tag),
                if (hidden > 0) _TagLabel(t.tags.more(n: hidden)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class const _TagLabel(final String text) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: const .all(.circular(8)),
      ),
      child: Padding(
        padding: const .symmetric(horizontal: 6, vertical: 2),
        child: Text(
          text,
          maxLines: 1,
          overflow: .ellipsis,
          style: TextTheme.of(context).labelSmall
              ?.copyWith(color: colorScheme.onSecondaryContainer),
        ),
      ),
    );
  }
}

/// Shows a row of the tags used by [files] (if any) above [builder]'s
/// sliver, and passes it only the files with the selected tag.
class TagFilter extends StatefulWidget {
  const new({
    super.key,
    required this.files,
    required this.builder,
    this.selectedFiles,
    this.tagIndex,
  });

  /// The notes on the page.
  final List<String> files;

  /// Builds a sliver of the notes to show.
  final Widget Function(BuildContext context, List<String> files) builder;

  /// The notes selected on the page. Notes hidden by the filter are
  /// unselected, so that e.g. deleting the selection can't delete them.
  final ValueNotifier<List<String>>? selectedFiles;

  /// Defaults to [TagIndex.instance].
  final TagIndex? tagIndex;

  @override
  State<TagFilter> createState() => _TagFilterState();
}

class _TagFilterState extends State<TagFilter> {
  TagIndex get tagIndex => widget.tagIndex ?? TagIndex.instance;
  String? selectedTag;

  void _selectTag(String? tag) {
    setState(() => selectedTag = tag);

    final selectedFiles = widget.selectedFiles;
    if (selectedFiles == null || tag == null) return;
    final visible = tagIndex.filter(widget.files, tag).toSet();
    final stillVisible = selectedFiles.value.where(visible.contains).toList();
    if (stillVisible.length != selectedFiles.value.length) {
      selectedFiles.value = stillVisible;
    }
  }

  @override
  void initState() {
    super.initState();
    tagIndex.requestAll(widget.files);
  }

  @override
  void didUpdateWidget(TagFilter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.files, widget.files)) {
      tagIndex.requestAll(widget.files);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tagIndex,
      builder: (context, _) {
        final tags = tagIndex.tagsAmong(widget.files);
        final selected = tags.contains(selectedTag) ? selectedTag : null;
        return SliverMainAxisGroup(
          slivers: [
            if (tags.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: .horizontal,
                    padding: const .symmetric(horizontal: 16, vertical: 4),
                    itemCount: tags.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final tag = tags[index];
                      return FilterChip(
                        label: Text(tag),
                        selected: tag == selected,
                        tooltip: t.tags.filter(tag: tag),
                        onSelected: (isSelected) =>
                            _selectTag(isSelected ? tag : null),
                      );
                    },
                  ),
                ),
              ),
            widget.builder(context, tagIndex.filter(widget.files, selected)),
          ],
        );
      },
    );
  }
}
