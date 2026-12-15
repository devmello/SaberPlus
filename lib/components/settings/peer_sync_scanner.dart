import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:saber/data/peer_sync/peer_server.dart';
import 'package:saber/i18n/strings.g.dart';

/// Scans the pairing QR code on a SaberPlus Sync server's page.
class PeerSyncScanner extends StatefulWidget {
  const new({super.key});

  /// Opens the camera, and returns the pairing it finds or null.
  static Future<PeerPairing?> scan(BuildContext context) =>
      Navigator.of(context).push<PeerPairing>(
        MaterialPageRoute(builder: (_) => const PeerSyncScanner()),
      );

  @override
  State<PeerSyncScanner> createState() => _PeerSyncScannerState();
}

class _PeerSyncScannerState extends State<PeerSyncScanner> {
  final controller = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  var _found = false;
  var _notPairing = false;

  void _onDetect(BarcodeCapture capture) {
    if (_found) return;
    for (final barcode in capture.barcodes) {
      final pairing = PeerPairing.tryParse(barcode.rawValue ?? '');
      if (pairing == null) continue;
      _found = true;
      Navigator.of(context).pop(pairing);
      return;
    }
    if (!_notPairing) setState(() => _notPairing = true);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.peerSync.scan)),
      body: Stack(
        fit: .expand,
        children: [
          MobileScanner(
            controller: controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const .all(24),
                child: Text(
                  t.peerSync.cameraFailed(message: error.errorCode.message),
                  textAlign: .center,
                ),
              ),
            ),
          ),
          Align(
            alignment: .bottomCenter,
            child: Container(
              margin: const .all(24),
              padding: const .symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: colorScheme.surface.withValues(alpha: 0.9),
                borderRadius: .circular(12),
              ),
              child: Text(
                _notPairing ? t.peerSync.notPairing : t.peerSync.scanHint,
                textAlign: .center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
