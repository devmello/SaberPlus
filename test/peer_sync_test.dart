import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/peer_sync_settings.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/peer_sync/peer_client.dart';
import 'package:saber/data/peer_sync/peer_server.dart';
import 'package:saber/data/peer_sync/peer_store.dart';
import 'package:saber/data/peer_sync/peer_sync.dart';
import 'package:saber/data/peer_sync/peer_sync_engine.dart';
import 'package:saber/i18n/strings.g.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The binding answers every HTTP request with a 400: use real ones,
  // on this device only.
  HttpOverrides.global = null;
  setupMockPathProvider();
  FlavorConfig.setup();

  late Directory tmp;
  late FolderStore phone;
  late FolderStore computer;
  late Map<String, int> index;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('peer_sync');
    phone = FolderStore('${tmp.path}/phone');
    computer = FolderStore('${tmp.path}/computer');
    index = {};
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  final t0 = DateTime.fromMillisecondsSinceEpoch(1765000000000);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  Future<void> put(FolderStore store, String path, String text, DateTime at) =>
      store.write(path, Uint8List.fromList(utf8.encode(text)), at);
  String? get(FolderStore store, String path) {
    final file = File(store.root + path);
    return file.existsSync() ? file.readAsStringSync() : null;
  }

  Future<PeerSyncResult> sync({PeerStore? remote, bool allow = false}) =>
      PeerSyncEngine.sync(
        local: phone,
        remote: remote ?? computer,
        index: index,
        allowManyDeletions: allow,
      );

  group('PeerSyncEngine', () {
    test('copies new files both ways, with their times', () async {
      await put(phone, '/a.sbn2', 'from phone', at(1));
      await put(computer, '/folder/b.sbn2', 'from computer', at(2));
      await put(computer, '/folder/b.sbn2.0', 'an image', at(2));

      final result = await sync();

      expect(result.sent, 1);
      expect(result.received, 2);
      expect(get(computer, '/a.sbn2'), 'from phone');
      expect(get(phone, '/folder/b.sbn2'), 'from computer');
      expect(get(phone, '/folder/b.sbn2.0'), 'an image');
      expect(File('${phone.root}/folder/b.sbn2').lastModifiedSync(), at(2));
      expect(File('${computer.root}/a.sbn2').lastModifiedSync(), at(1));
      expect((await sync()).changedAnything, isFalse);
    });

    test('keeps the newer version of a file', () async {
      await put(phone, '/a.sbn2', 'old', at(1));
      await sync();
      await put(computer, '/a.sbn2', 'new on the computer', at(10));
      await sync();
      expect(get(phone, '/a.sbn2'), 'new on the computer');

      await put(phone, '/a.sbn2', 'newer on the phone', at(20));
      await sync();
      expect(get(computer, '/a.sbn2'), 'newer on the phone');
    });

    test('deletes a file deleted on either side', () async {
      await put(phone, '/a.sbn2', 'a', at(1));
      await put(phone, '/b.sbn2', 'b', at(1));
      await put(phone, '/c.sbn2', 'c', at(1));
      await sync();

      await computer.delete('/a.sbn2');
      await phone.delete('/b.sbn2');
      final result = await sync();

      expect(result.deletedHere, 1);
      expect(result.deletedThere, 1);
      expect(get(phone, '/a.sbn2'), isNull);
      expect(get(computer, '/b.sbn2'), isNull);
      expect(get(phone, '/c.sbn2'), 'c');
      expect(index.keys, ['/c.sbn2']);
    });

    test('keeps a file edited on one side and deleted on the other', () async {
      await put(phone, '/a.sbn2', 'a', at(1));
      await sync();

      await computer.delete('/a.sbn2');
      await put(phone, '/a.sbn2', 'edited', at(5));
      await sync();

      expect(get(computer, '/a.sbn2'), 'edited');
      expect(get(phone, '/a.sbn2'), 'edited');
    });

    test('deletes nothing the first time', () async {
      await put(phone, '/a.sbn2', 'a', at(1));
      await put(computer, '/b.sbn2', 'b', at(1));
      final result = await sync();
      expect(result.deletedHere + result.deletedThere, 0);
      expect(get(phone, '/b.sbn2'), 'b');
      expect(get(computer, '/a.sbn2'), 'a');
    });

    test('stops before deleting most of the notes', () async {
      for (var i = 0; i < 6; i++) {
        await put(phone, '/note $i.sbn2', '$i', at(1));
      }
      await put(phone, '/kept.sbn2', 'kept', at(1));
      await sync();
      for (var i = 0; i < 6; i++) {
        await computer.delete('/note $i.sbn2');
      }

      await expectLater(
        sync(),
        throwsA(
          isA<TooManyDeletions>()
              .having((e) => e.here, 'here', isTrue)
              .having((e) => e.notes, 'notes', 6),
        ),
      );
      expect(get(phone, '/note 0.sbn2'), '0');

      final result = await sync(allow: true);
      expect(result.deletedHere, 6);
      expect(get(phone, '/note 0.sbn2'), isNull);
      expect(get(phone, '/kept.sbn2'), 'kept');
    });
  });

  group('PeerServer and HttpPeerStore', () {
    const code = 'ABCD-EFGH-JK01';
    late PeerServer server;
    setUp(() async {
      server = await PeerServer.start(
        store: computer,
        code: code,
        address: InternetAddress.loopbackIPv4,
        port: 0,
      );
    });
    tearDown(() => server.close());

    HttpPeerStore client([String code = code]) =>
        HttpPeerStore(Uri.parse('http://127.0.0.1:${server.port}'), code);

    test('syncs over HTTP', () async {
      final remote = client();
      addTearDown(remote.close);
      await put(phone, '/Maths/Week 1 ✓.sbn2', 'from phone', at(1));
      await put(computer, '/b.sbn2', 'from computer', at(2));
      await put(computer, '/b.sbn2.p', 'its preview', at(2));

      var result = await sync(remote: remote);
      expect(result.sent, 1);
      expect(result.received, 2);
      expect(get(computer, '/Maths/Week 1 ✓.sbn2'), 'from phone');
      expect(
        File('${computer.root}/Maths/Week 1 ✓.sbn2').lastModifiedSync(),
        at(1),
      );
      expect(get(phone, '/b.sbn2.p'), 'its preview');

      await phone.delete('/b.sbn2');
      await phone.delete('/b.sbn2.p');
      result = await sync(remote: remote);
      expect(result.deletedThere, 2);
      expect(get(computer, '/b.sbn2'), isNull);
    });

    test('takes the code as typed', () async {
      for (final typed in [
        'abcd efgh jk01',
        'ABCDEFGHJKO1',
        'abcd-efgh-jkol',
      ]) {
        final remote = client(typed);
        addTearDown(remote.close);
        expect(await remote.list(), isEmpty, reason: typed);
      }
    });

    test('refuses a wrong code', () async {
      final remote = client('ABCD-EFGH-JK02');
      addTearDown(remote.close);
      await expectLater(remote.list(), throwsA(isA<PeerWrongCode>()));
      await expectLater(
        remote.write('/a.sbn2', Uint8List(1), t0),
        throwsA(isA<PeerWrongCode>()),
      );
      expect(get(computer, '/a.sbn2'), isNull);
    });

    test('refuses paths outside the notes folder', () async {
      await put(phone, '/secret.txt', 'secret', at(1));
      final http = HttpClient();
      addTearDown(http.close);
      for (final path in [
        '/../phone/secret.txt',
        '/a/../../phone/secret.txt',
        r'/..\phone\secret.txt',
        'secret.txt',
        '//secret.txt',
      ]) {
        final request = await http.getUrl(
          Uri.parse('http://127.0.0.1:${server.port}${PeerServer.filePath}')
              .replace(queryParameters: {'path': path}),
        );
        request.headers.set('Authorization', 'Bearer $code');
        final response = await request.close();
        await response.drain<void>();
        expect(response.statusCode, HttpStatus.badRequest, reason: path);
      }
    });

    test('says when the computer is unreachable', () async {
      final port = server.port;
      await server.close();
      final remote = HttpPeerStore(
        Uri.parse('http://127.0.0.1:$port'),
        code,
        timeout: const Duration(seconds: 2),
      );
      addTearDown(remote.close);
      await expectLater(remote.list(), throwsA(isA<PeerUnreachable>()));
    });
  });

  test('isSafePeerPath', () {
    expect(isSafePeerPath('/a.sbn2'), isTrue);
    expect(isSafePeerPath('/folder/a b.sbn2.0'), isTrue);
    expect(isSafePeerPath('/..a/b..'), isTrue);
    for (final path in ['', 'a', '/', '/a/', '/../a', '/a/./b', r'/a\b']) {
      expect(isSafePeerPath(path), isFalse, reason: path);
    }
  });

  test('isTailnetOrLoopback', () {
    bool check(String address) => isTailnetOrLoopback(InternetAddress(address));
    expect(check('100.64.0.1'), isTrue);
    expect(check('100.127.255.254'), isTrue);
    expect(check('127.0.0.1'), isTrue);
    expect(check('::1'), isTrue);
    expect(check('fd7a:115c:a1e0::1'), isTrue);
    expect(check('100.63.255.255'), isFalse);
    expect(check('100.128.0.1'), isFalse);
    expect(check('192.168.1.20'), isFalse);
    expect(check('10.0.2.2'), isFalse);
    expect(check('fe80::1'), isFalse);
  });

  test('pickTailscaleAddress', () {
    expect(
      PeerSync.pickTailscaleAddress([
        InternetAddress('192.168.1.20'),
        InternetAddress('fd7a:115c:a1e0::1'),
        InternetAddress('100.101.102.103'),
      ])?.address,
      '100.101.102.103',
    );
    expect(
      PeerSync.pickTailscaleAddress([InternetAddress('192.168.1.20')]),
      isNull,
    );
  });

  test('parseAddress', () {
    String? parse(String address) =>
        HttpPeerStore.parseAddress(address)?.toString();
    expect(parse('macbook'), 'http://macbook:47615');
    expect(
      parse(' macbook.tail1234.ts.net '),
      'http://macbook.tail1234.ts.net:47615',
    );
    expect(parse('100.101.102.103:8000'), 'http://100.101.102.103:8000');
    expect(parse('[fd7a:115c:a1e0::1]'), 'http://[fd7a:115c:a1e0::1]:47615');
    for (final address in ['', 'http://macbook', 'macbook/x', 'a@macbook']) {
      expect(parse(address), isNull, reason: address);
    }
  });

  test('PeerCode', () {
    final code = PeerCode.generate();
    expect(
      code,
      matches(RegExp(r'^[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4}){2}$')),
    );
    expect(PeerCode.matches(code.toLowerCase(), code), isTrue);
    expect(PeerCode.matches('', ''), isFalse);
    expect(PeerCode.matches('ABCD', 'ABCE'), isFalse);
    expect(PeerCode.matches('ABCD', 'ABCDE'), isFalse);
  });

  test('NotesStore writes and deletes through FileManager', () async {
    await FileManager.init(
      documentsDirectory: '${tmp.path}/notes',
      shouldWatchRootDirectory: false,
    );
    final writes = <FileOperation>[];
    final subscription = FileManager.fileWriteStream.stream.listen(writes.add);
    addTearDown(subscription.cancel);
    final store = NotesStore();

    await store.write('/Maths/a.sbn2', Uint8List.fromList([1, 2, 3]), at(3));
    final files = await store.list();
    expect(files.keys, ['/Maths/a.sbn2']);
    expect(files['/Maths/a.sbn2']!.modified, at(3));
    expect(files['/Maths/a.sbn2']!.size, 3);

    await store.delete('/Maths/a.sbn2');
    expect(await store.list(), isEmpty);
    await Future<void>.delayed(Duration.zero);
    expect(writes.map((w) => (w.type, w.filePath)), [
      (FileOperationType.write, '/Maths/a'),
      (FileOperationType.delete, '/Maths/a'),
    ]);
    expect(() => store.write('/../x', Uint8List(1), t0), throwsArgumentError);
  });

  test('PeerSyncIndex is kept per computer and notes folder', () async {
    PeerSyncIndex.directory = tmp;
    addTearDown(() => PeerSyncIndex.directory = null);

    final index = await PeerSyncIndex.load(peer: 'macbook:47615', folder: '/a');
    expect(index.files, isEmpty);
    index.files['/x.sbn2'] = 1;
    await index.save();

    Future<Map<String, int>> load(String peer, String folder) async =>
        (await PeerSyncIndex.load(peer: peer, folder: folder)).files;
    expect(await load('macbook:47615', '/a'), {'/x.sbn2': 1});
    expect(await load('imac:47615', '/a'), isEmpty);
    expect(await load('macbook:47615', '/b'), isEmpty);
  });

  test('PeerSync syncs this phone with the computer', () async {
    PeerSync.debugIsServer = false;
    PeerSyncIndex.directory = tmp;
    await FileManager.init(
      documentsDirectory: phone.root,
      shouldWatchRootDirectory: false,
    );
    final server = await PeerServer.start(
      store: computer,
      code: 'ABCD-EFGH-JK01',
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    peerSyncStows
      ..enabled.value = true
      ..address.value = '127.0.0.1:${server.port}'
      ..code.value = 'abcd efgh jk01';
    addTearDown(() async {
      await server.close();
      peerSyncStows.enabled.value = false;
      PeerSync.debugIsServer = null;
      PeerSyncIndex.directory = null;
      PeerSync.instance.status.value = const PeerSyncOff();
    });
    final sync = PeerSync.instance;

    await put(computer, '/a.sbn2', 'a', at(1));
    await put(computer, '/a.sbn2.p', 'preview', at(1));
    await put(phone, '/b.sbn2', 'b', at(2));
    await sync.syncNow();
    var status = sync.status.value as PeerSynced;
    expect((status.result.sent, status.result.received), (1, 2));
    expect(get(phone, '/a.sbn2'), 'a');
    expect(get(computer, '/b.sbn2'), 'b');

    // The index was saved: a deletion on the computer is one here.
    await computer.delete('/a.sbn2');
    await computer.delete('/a.sbn2.p');
    await sync.syncNow();
    status = sync.status.value as PeerSynced;
    expect(status.result.deletedHere, 2);
    expect(get(phone, '/a.sbn2'), isNull);

    peerSyncStows.code.value = 'wrong';
    await sync.syncNow();
    expect(
      sync.status.value,
      isA<PeerSyncFailed>().having(
        (s) => s.error,
        'error',
        isA<PeerWrongCode>(),
      ),
    );
  });

  group('PeerSyncSettings', () {
    final strings = t.peerSync;
    setUp(() {
      peerSyncStows.enabled.value = true;
      peerSyncStows.code.value = 'ABCD-EFGH-JK01';
      peerSyncStows.address.value = 'macbook';
    });
    tearDown(() {
      peerSyncStows.enabled.value = false;
      PeerSync.instance.status.value = const PeerSyncOff();
    });

    Future<void> pump(WidgetTester tester, {required bool isServer}) async {
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Scaffold(
              body: ListView(children: [PeerSyncSettings(isServer: isServer)]),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('shows a computer its address and code', (tester) async {
      PeerSync.instance.status.value = PeerServing(
        InternetAddress('100.101.102.103'),
        PeerServer.defaultPort,
      );
      await pump(tester, isServer: true);
      expect(find.text(strings.serve), findsOneWidget);
      expect(
        find.text(strings.status.serving(address: '100.101.102.103')),
        findsOneWidget,
      );
      expect(find.text('ABCD-EFGH-JK01'), findsOneWidget);

      await tester.tap(find.text(strings.newCode));
      await tester.pump();
      expect(find.text('ABCD-EFGH-JK01'), findsNothing);
      expect(peerSyncStows.code.value, isNot('ABCD-EFGH-JK01'));

      PeerSync.instance.status.value = const PeerNoTailscale();
      await tester.pump();
      expect(find.text(strings.status.noTailscale), findsOneWidget);
    });

    testWidgets('asks a phone for the address and code', (tester) async {
      PeerSync.instance.status.value = const PeerSyncFailed(
        TooManyDeletions(here: true, notes: 7),
      );
      await pump(tester, isServer: false);
      expect(find.text(strings.connect), findsOneWidget);
      expect(find.widgetWithText(TextField, strings.address), findsOneWidget);
      expect(find.widgetWithText(TextField, strings.code), findsOneWidget);
      expect(find.text(strings.status.tooManyHere(n: 7)), findsOneWidget);
      expect(find.text(strings.deleteAnyway), findsOneWidget);

      PeerSync.instance.status.value = const PeerSyncFailed(PeerWrongCode());
      await tester.pump();
      expect(find.text(strings.status.wrongCode), findsOneWidget);
      expect(find.text(strings.deleteAnyway), findsNothing);
    });
  });
}
