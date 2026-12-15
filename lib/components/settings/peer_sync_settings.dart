import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/peer_sync_scanner.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/components/settings/settings_text_field.dart';
import 'package:saber/data/peer_sync/peer_client.dart';
import 'package:saber/data/peer_sync/peer_server.dart';
import 'package:saber/data/peer_sync/peer_sync.dart';
import 'package:saber/data/peer_sync/peer_sync_engine.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/font_fallbacks.dart';

/// The "SaberPlus Sync" section of the settings page: syncing with a
/// server, and on a computer, serving its notes to your other devices.
class PeerSyncSettings extends StatelessWidget {
  const new({super.key, this.canServe, this.canScan});

  /// Overrides [PeerSync.canServe], for tests.
  final bool? canServe;

  /// Overrides whether this device can scan QR codes, for tests.
  final bool? canScan;

  Future<void> _scan(BuildContext context) async {
    final pairing = await PeerSyncScanner.scan(context);
    if (pairing == null) return;
    final prefs = peerSyncStows;
    prefs.address.value = pairing.address;
    prefs.code.value = pairing.code;
    unawaited(PeerSync.instance.syncNow());
  }

  @override
  Widget build(BuildContext context) {
    final prefs = peerSyncStows;
    final sync = PeerSync.instance;
    final canServe = this.canServe ?? PeerSync.canServe;
    final canScan = this.canScan ?? (Platform.isAndroid || Platform.isIOS);
    return ListenableBuilder(
      listenable: Listenable.merge([
        prefs.enabled,
        prefs.serve,
        prefs.serveCode,
        sync.status,
        sync.serverStatus,
      ]),
      builder: (context, _) {
        final status = sync.status.value;
        final serverStatus = sync.serverStatus.value;
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            SettingsSubtitle(subtitle: t.peerSync.title),
            SettingsSwitch(
              title: t.peerSync.connect,
              subtitle: t.peerSync.connectDescription,
              icon: Icons.cloud_sync,
              pref: prefs.enabled,
            ),
            if (prefs.enabled.value) ...[
              if (canScan)
                SettingsButton(
                  title: t.peerSync.scan,
                  subtitle: t.peerSync.scanDescription,
                  icon: Icons.qr_code_scanner,
                  onPressed: () => _scan(context),
                ),
              SettingsTextField(
                title: t.peerSync.address,
                subtitle: t.peerSync.addressDescription,
                icon: Icons.dns,
                pref: prefs.address,
                keyboardType: .url,
              ),
              SettingsTextField(
                title: t.peerSync.code,
                subtitle: t.peerSync.codeDescription,
                icon: Icons.key,
                pref: prefs.code,
              ),
              SettingsButton(
                title: t.peerSync.syncNow,
                subtitle: describe(context, status),
                icon: Icons.sync,
                onPressed: status is PeerSyncing ? null : sync.syncNow,
              ),
              if (status case PeerSyncFailed(error: TooManyDeletions()))
                SettingsButton(
                  title: t.peerSync.deleteAnyway,
                  icon: Icons.delete_sweep,
                  onPressed: () => sync.syncNow(allowManyDeletions: true),
                ),
            ],
            if (canServe) ...[
              SettingsSwitch(
                title: t.peerSync.serve,
                subtitle: t.peerSync.serveDescription,
                icon: Icons.devices,
                pref: prefs.serve,
              ),
              if (prefs.serve.value) ...[
                _CopyableTile(
                  icon: Icons.lan,
                  title: describe(context, serverStatus),
                  copy: serverStatus is PeerServing
                      ? serverStatus.address.address
                      : null,
                ),
                _CopyableTile(
                  icon: Icons.key,
                  title: t.peerSync.code,
                  value: prefs.serveCode.value,
                  copy: prefs.serveCode.value,
                ),
                SettingsButton(
                  title: t.peerSync.newCode,
                  subtitle: t.peerSync.newCodeDescription,
                  icon: Icons.refresh,
                  onPressed: () => prefs.serveCode.value = PeerCode.generate(),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  static String describe(BuildContext context, PeerSyncStatus status) {
    final s = t.peerSync.status;
    return switch (status) {
      PeerSyncOff() => s.neverSynced,
      PeerServing(:final address) => s.serving(address: address.address),
      PeerNoTailscale() => s.noTailscale,
      PeerServerFailed(:final error) => s.serverFailed(message: '$error'),
      PeerSyncing() => s.syncing,
      PeerSynced(:final at, :final result) => s.synced(
        time: TimeOfDay.fromDateTime(at).format(context),
        sent: result.sent,
        received: result.received,
        deleted: result.deletedHere + result.deletedThere,
      ),
      PeerSyncFailed(:final error) => switch (error) {
        PeerNotSetUp() => s.notSetUp,
        PeerUnreachable() => s.unreachable,
        PeerWrongCode() => s.wrongCode,
        PeerBadResponse(:final status) => s.badResponse(status: status),
        TooManyDeletions(:final here, :final notes) =>
          here ? s.tooManyHere(n: notes) : s.tooManyThere(n: notes),
        _ => s.failed(message: '$error'),
      },
    };
  }
}

/// A setting shown as text, with a button to copy [copy].
class _CopyableTile extends StatelessWidget {
  const new({required this.icon, required this.title, this.value, this.copy});

  final IconData icon;
  final String title;
  final String? value;
  final String? copy;

  @override
  Widget build(BuildContext context) {
    final copy = this.copy;
    return ListTile(
      contentPadding: const .symmetric(vertical: 4, horizontal: 16),
      leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontSize: 18)),
      subtitle: value == null
          ? null
          : SelectableText(
              value!,
              style: const TextStyle(
                fontSize: 22,
                fontFamily: 'FiraMono',
                fontFamilyFallback: saberMonoFontFallbacks,
              ),
            ),
      trailing: copy == null || copy.isEmpty
          ? null
          : IconButton(
              icon: const Icon(Icons.copy),
              tooltip: t.peerSync.copy,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: copy));
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(t.peerSync.copied)));
              },
            ),
    );
  }
}
