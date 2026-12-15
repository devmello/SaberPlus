# Sync over Tailscale

SaberPlus can sync your notes directly between your computer (macOS, Windows or Linux) and your phone or tablet (Android) over [Tailscale](https://tailscale.com), with no server in between. It's separate from Nextcloud sync: you can use either, or both.

## Setting it up

1. Install Tailscale on both devices and sign in to the same tailnet.
2. On the computer, open SaberPlus's settings and turn on **Sync over Tailscale → Let your phone or tablet sync with this computer**. It shows the computer's Tailscale address and a pairing code.
3. On the phone or tablet, turn on **Sync over Tailscale → Sync with your computer**, and type in the computer's address (its Tailscale IP, like `100.101.102.103`, or its Tailscale name, like `macbook`) and the pairing code. Dashes, spaces and capitals in the code don't matter.

The notes sync while SaberPlus is open on the computer. The phone or tablet syncs when it opens, when you come back to it, a few seconds after you change a note, every minute while it's open, and when you tap **Sync now**. The status under **Sync now** says when it last synced and what changed, or why it couldn't.

**New pairing code** on the computer makes a new code; the phone or tablet then needs it to sync again.

## What syncs

Every file in SaberPlus's notes folder: notes, their images and PDFs, previews and recordings.

- A note changed on one device is copied to the other. If it was changed on both since the last sync, the newer one is kept, as with Nextcloud sync.
- A note deleted on one device is deleted on the other, unless it was changed on the other device since the last sync: then the change is kept and the note comes back.
- The first sync with a computer (or after changing the notes folder) copies everything both ways and deletes nothing.
- If a sync would delete more than half of the notes on either device (and at least 5), it stops without changing anything, in case a folder was lost rather than emptied on purpose. **Sync and delete them** under the message lets it go ahead.

A note open on the computer while the phone changes it is like a Nextcloud download: if you keep writing in it on the computer, your version is saved over the phone's.

## Privacy and security

- Nothing goes through a server: the devices talk directly over Tailscale, which encrypts the connection.
- The computer only listens on its Tailscale address, answers only devices on the tailnet (or itself), and only with the pairing code: 12 random characters (60 bits).
- The notes aren't encrypted again for this, unlike Nextcloud sync, since they never leave your devices and Tailscale already encrypts the connection.

## How it works

`lib/data/peer_sync/`:

- `peer_server.dart`: the computer's HTTP server (port 47615), bound to its Tailscale IPv4 address. Every request has `Authorization: Bearer <code>`. `GET /saberplus/v1/files` lists the files as JSON (`[{p: path, m: last modified in ms, s: size}]`); `GET`, `PUT ?modified=` and `DELETE /saberplus/v1/file?path=` read, write and delete one. Paths start with `/` and are refused if they'd leave the notes folder.
- `peer_client.dart`: the phone's side of those requests.
- `peer_sync_engine.dart`: the sync itself, run by the phone. It keeps an index of what both sides had after the last sync (`peer_sync_index.json` in the app's support folder, outside the notes folder, kept per computer address and notes folder). A file on one side only was deleted on the other if it's in the index and unchanged since; otherwise it's new and copied.
- `peer_sync.dart`: settings, starting the server on the computer, and when the phone syncs. Received files are written through `FileManager`, so the app updates and Nextcloud sync (if on) uploads them.

The saved note format doesn't change.

## Not checked yet

- The macOS app: so far only the automated tests and an Android emulator syncing with the server code running on a Windows PC (over the PC's own connection, not Tailscale). macOS needs the `com.apple.security.network.server` entitlement, now in `macos/Runner/Release.entitlements` (it was already in `DebugProfile.entitlements`). Whether macOS lists Tailscale's address for SaberPlus to listen on, and whether it asks for Local Network permission, hasn't been tried.
- iOS as the phone side: the code is the same as Android's, but it hasn't been run.
