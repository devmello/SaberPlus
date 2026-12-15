import 'dart:convert';
import 'dart:io';

import 'package:qr/qr.dart';
import 'package:saber/data/peer_sync/peer_server.dart';
import 'package:saber/data/peer_sync/peer_store.dart';

/// The web page of SaberPlus Sync, where you connect your devices: a
/// QR code to scan, the pairing code to type, and a button for a new
/// pairing code. It shows the code to anyone who can open it, so it
/// belongs behind a login, such as Umbrel's.
///
/// - `GET  /`: the page.
/// - `GET  /qr.svg?address=`: the QR code for that address.
/// - `POST /new-code`: makes a new pairing code.
class PairingPage {
  new _(this._codeFile, this.store, this.code);

  /// The page for [store], with the pairing code kept in [codeFile]
  /// (made on first use).
  static Future<PairingPage> open({
    required File codeFile,
    required PeerStore store,
  }) async {
    String? code;
    if (codeFile.existsSync()) code = (await codeFile.readAsString()).trim();
    if (code == null || PeerCode.normalize(code).length != 12) {
      code = PeerCode.generate();
      await _save(codeFile, code);
    }
    return PairingPage._(codeFile, store, code);
  }

  final File _codeFile;
  final PeerStore store;

  String code;

  /// Called with each new [code].
  void Function(String code)? onNewCode;

  static Future<void> _save(File file, String code) async {
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.new');
    await temp.writeAsString('$code\n', flush: true);
    await temp.rename(file.path);
  }

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('X-Content-Type-Options', 'nosniff');
    switch ((request.method, request.uri.path)) {
      case ('GET', '/'):
        final notes = (await store.list()).keys
            .where((path) => path.endsWith('.sbn2') || path.endsWith('.sbn'))
            .length;
        response.headers
          ..contentType = ContentType.html
          ..set(
            'Content-Security-Policy',
            "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; "
                "script-src 'unsafe-inline'; form-action 'self'; "
                "base-uri 'none'",
          );
        response.write(_html(code: code, notes: notes));
      case ('GET', '/qr.svg'):
        final address = request.uri.queryParameters['address']?.trim() ?? '';
        if (address.isEmpty || address.length > 256) {
          response.statusCode = HttpStatus.badRequest;
          break;
        }
        response.headers.contentType = ContentType('image', 'svg+xml');
        response.write(
          qrSvg(PeerPairing(address, code).toUri().toString()),
        );
      case ('POST', '/new-code'):
        // Only from this page, not from another site you're on.
        final site = request.headers.value('Sec-Fetch-Site');
        if (site != null && site != 'same-origin' && site != 'none') {
          response.statusCode = HttpStatus.forbidden;
          break;
        }
        await request.drain<void>();
        code = PeerCode.generate();
        await _save(_codeFile, code);
        onNewCode?.call(code);
        response
          ..statusCode = HttpStatus.seeOther
          ..headers.set(HttpHeaders.locationHeader, './');
      default:
        response.statusCode = HttpStatus.notFound;
    }
    await response.close();
  }

  /// [text] as a QR code in SVG, with the usual quiet zone around it.
  static String qrSvg(String text) {
    final qr = QrImage(
      QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M),
    );
    const margin = 4;
    final size = qr.moduleCount + 2 * margin;
    final path = StringBuffer();
    for (var y = 0; y < qr.moduleCount; y++) {
      for (var x = 0; x < qr.moduleCount; x++) {
        if (qr.isDark(y, x)) path.write('M${x + margin} ${y + margin}h1v1h-1z');
      }
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $size $size" '
        'shape-rendering="crispEdges">'
        '<rect width="$size" height="$size" fill="#fff"/>'
        '<path d="$path" fill="#000"/></svg>';
  }

  static String _html({required String code, required int notes}) {
    final escapedCode = const HtmlEscape().convert(code);
    final noteCount = notes == 1 ? '1 note' : '$notes notes';
    return '''
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>SaberPlus Sync</title>
<style>
  :root { color-scheme: light dark; font-family: system-ui, sans-serif; }
  body { margin: 0; padding: 2rem 1.25rem; line-height: 1.5; }
  main { max-width: 44rem; margin: 0 auto; }
  h1 { margin: 0 0 .25rem; font-size: 1.75rem; }
  .muted { opacity: .75; }
  .pair { display: flex; flex-wrap: wrap; gap: 2rem; align-items: flex-start;
          margin: 2rem 0; }
  .pair > div { flex: 1 1 18rem; }
  #qr { width: 15rem; height: 15rem; background: #fff; border-radius: .5rem; }
  ol { padding-left: 1.25rem; }
  label { display: block; font-weight: 600; margin-top: 1rem; }
  input { display: block; width: 100%; box-sizing: border-box; margin-top: .25rem;
          padding: .5rem; font: inherit; }
  .code { font: 600 1.5rem ui-monospace, monospace; letter-spacing: .05em; }
  button { font: inherit; padding: .5rem 1rem; }
</style>
</head>
<body>
<main>
  <h1>SaberPlus Sync</h1>
  <p class="muted">Keeps the notes on your devices in sync. $noteCount here so far.</p>

  <section class="pair">
    <img id="qr" alt="QR code with this server's address and pairing code">
    <div>
      <h2>Connect a device</h2>
      <ol>
        <li>In SaberPlus, open Settings and turn on
            <em>Sync with a SaberPlus server</em>.</li>
        <li>On a phone or tablet, tap <em>Scan QR code</em> and point it here.
            On a computer, type in the address and pairing code below.</li>
      </ol>
      <label for="address">Address</label>
      <input id="address" spellcheck="false" autocomplete="off">
      <p class="muted">How your devices reach this server. If they use
        Tailscale, put this server's Tailscale name here, then scan.</p>
      <label>Pairing code</label>
      <div class="code">$escapedCode</div>
    </div>
  </section>

  <form method="post" action="new-code">
    <button>New pairing code</button>
    <p class="muted">Your devices stop syncing until you give them the new code.</p>
  </form>
</main>
<script>
  const address = document.getElementById('address');
  address.value = location.protocol === 'https:'
    ? 'https://' + location.host
    : location.port ? location.host : location.hostname + ':80';
  const showQr = () => document.getElementById('qr').src =
    'qr.svg?address=' + encodeURIComponent(address.value.trim());
  address.addEventListener('input', showQr);
  showQr();
</script>
</body>
</html>
''';
  }
}
