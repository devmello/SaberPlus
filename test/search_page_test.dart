import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/search/note_search_button.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/search/search_index.dart';
import 'package:saber/data/search/search_indexer.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/search/search_page.dart';

/// A [SearchIndexer] that doesn't read any files.
class _TestIndexer extends SearchIndexer {
  var refreshes = 0;

  @override
  Future<void> refresh() async => refreshes++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  late _TestIndexer indexer;
  late GoRouter router;

  setUp(() {
    indexer = _TestIndexer()
      ..handwriting.value = .ready
      ..entries = [
        SearchEntry(
          path: '/school/Lecture',
          modified: 1,
          size: 1,
          pageCount: 2,
          fields: [
            SearchField(.handwriting, 'hello world', page: 1, hash: 'a'),
          ],
        ),
        SearchEntry(
          path: '/Shopping',
          modified: 2,
          size: 1,
          fields: [SearchField(.text, 'Milk and eggs', page: 0)],
        ),
      ];
  });

  Future<void> openSearch(WidgetTester tester) async {
    // Like the app: search opens on top of a home subpage.
    router = GoRouter(
      initialLocation: '${RoutePaths.prefixOfHome}/recent',
      routes: [
        GoRoute(
          path: RoutePaths.home,
          builder: (context, state) => Scaffold(
            body: Column(
              children: [
                Text('home ${state.pathParameters['subpage']}'),
                Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SearchPage(indexer: indexer),
                      ),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ],
            ),
          ),
        ),
        GoRoute(
          path: RoutePaths.edit,
          builder: (context, state) =>
              Text('editing ${state.uri.queryParameters['path']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      TranslationProvider(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pump(SearchPage.searchDelay);
    await tester.pump();
  }

  testWidgets('shows results with what matched', (tester) async {
    await openSearch(tester);
    expect(indexer.refreshes, 1);
    expect(find.text(t.search.prompt), findsOneWidget);

    await type(tester, 'HELLO');
    expect(find.text('Lecture'), findsOneWidget);
    expect(find.text('school · ${t.search.page(n: 2)}'), findsOneWidget);
    expect(find.text('hello world'), findsOneWidget);
    expect(find.text(t.search.matched.handwriting), findsOneWidget);
    expect(find.text('Shopping'), findsNothing);

    await type(tester, 'zebra');
    expect(find.text(t.search.noResults), findsOneWidget);
  });

  testWidgets('updates results when the index changes', (tester) async {
    await openSearch(tester);
    await type(tester, 'eggs');
    expect(find.text('Shopping'), findsOneWidget);

    indexer.entries = [];
    await tester.pump(SearchPage.searchDelay);
    expect(find.text('Shopping'), findsNothing);
  });

  testWidgets('opens a note and comes back to the results', (tester) async {
    await openSearch(tester);
    await type(tester, 'hello');
    await tester.tap(find.text('Lecture'));
    await tester.pumpAndSettle();
    expect(find.text('editing /school/Lecture'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('Lecture'), findsOneWidget);
  });

  testWidgets('links to the settings without the handwriting model', (
    tester,
  ) async {
    indexer.handwriting.value = .modelMissing;
    await openSearch(tester);
    expect(find.text(t.search.handwritingModelMissing), findsOneWidget);

    await tester.tap(find.text(t.search.openSettings));
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsNothing);
    expect(find.text('home settings'), findsOneWidget);
  });

  testWidgets('says when handwriting cannot be searched', (tester) async {
    indexer.handwriting.value = .unsupported;
    await openSearch(tester);
    expect(find.text(t.search.promptWithoutHandwriting), findsOneWidget);
    expect(find.text(t.search.handwritingModelMissing), findsNothing);
  });

  testWidgets('shows how many notes are left to index', (tester) async {
    await openSearch(tester);
    indexer.pending.value = 3;
    await tester.pump();
    expect(find.text(t.search.indexing(n: 3)), findsOneWidget);
    indexer.pending.value = 0;
    await tester.pump();
    expect(find.text(t.search.indexing(n: 3)), findsNothing);
  });

  testWidgets('the search button opens the search page', (tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: const MaterialApp(
          home: Scaffold(body: Center(child: NoteSearchButton())),
        ),
      ),
    );
    await tester.tap(find.byTooltip(t.search.tooltip));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SearchPage), findsOneWidget);
  });
}
