# SaberPlus Sync

SaberPlus can keep your notes in sync between your devices without Nextcloud, in one of two ways:

- **With a server at home**, such as an [Umbrel](https://umbrel.com): it's always on, so every device syncs with it whenever SaberPlus is open there.
- **With your computer**: your phone or tablet syncs directly with SaberPlus on your computer, while it's open there.

It's separate from Nextcloud sync: you can use either, or both.

## With a server at home

### Installing it on an Umbrel

1. On your Umbrel, open the App Store, choose the **⋮** menu, then **Community App Stores**, and add `https://github.com/devmello/saberplus-umbrel`.
2. Install **SaberPlus Sync** from the SaberPlus App Store.
3. To sync away from home, install Tailscale on the Umbrel (from the Umbrel App Store) and on your devices, signed in to the same tailnet.

`sync_server/umbrel/` in this repository is what that app store holds.

### On another home server

SaberPlus Sync is a Docker image. Run it with a folder for the notes:

```sh
docker run -d --name saberplus-sync --restart unless-stopped \
  -p 47615:47615 -v "$PWD/saberplus-sync:/data" --user 1000:1000 \
  ghcr.io/devmello/saberplus-sync:1.0.0
```

Its page shows the pairing code to anyone who can open it, so on a server without a login in front (Umbrel has one), only let devices you trust reach it.

### Connecting your devices

Open SaberPlus Sync on the Umbrel. Its page shows a QR code, the server's address and its pairing code.

- **Phone or tablet:** in SaberPlus, open **Settings → SaberPlus Sync**, turn on **Sync with a SaberPlus server**, tap **Scan QR code** and point the camera at the code.
- **Computer:** turn on the same switch and type in the address and pairing code. Dashes, spaces and capitals in the code don't matter.

The address in the QR code is the one you opened the page with, like `umbrel.local:47615`. If your devices use Tailscale, change it on the page to the Umbrel's Tailscale name (like `umbrel:47615`, or `umbrel.tail1234.ts.net:47615`) before you scan, so they can reach it away from home too.

**New pairing code** on the page makes a new code; each device then needs it to sync again.

## With your computer

1. Install Tailscale on both devices and sign in to the same tailnet.
2. On the computer, open SaberPlus's settings and turn on **SaberPlus Sync → Let your other devices sync with this computer**. It shows the computer's Tailscale address and a pairing code.
3. On the phone or tablet, turn on **Sync with a SaberPlus server**, and type in the computer's address (its Tailscale IP, like `100.101.102.103`, or its Tailscale name, like `macbook`) and the pairing code.

The notes sync while SaberPlus is open on the computer. A computer can do both: sync with your server and let your other devices sync with it.

## When it syncs

A device syncs when SaberPlus opens, when you come back to it, a few seconds after you change a note, every minute while it's open, and when you tap **Sync now**. The status under **Sync now** says when it last synced and what changed, or why it couldn't. Devices don't sync while SaberPlus is closed.

## What syncs

Every file in SaberPlus's notes folder: notes, their images and PDFs, previews and recordings.

- A note changed on one device reaches the others. If it was changed on two devices between syncs, the newer one is kept, as with Nextcloud sync.
- Two different notes with the same name, made on two devices before either synced (such as two new notes named for today's date), count as one note changed on both: the newer one is kept.
- A note deleted on one device is deleted on the others, unless it was changed on another device since that one last synced: then the change is kept and the note comes back.
- A device's first sync with a server (or after changing the notes folder) copies everything both ways and deletes nothing.
- If a sync would delete more than half of the notes on the device or the server (and at least 5), it stops without changing anything, in case a folder was lost rather than emptied on purpose. **Sync and delete them** under the message lets it go ahead.

A note open on one device while another changes it is like a Nextcloud download: if you keep writing in it, your version is saved over the other one.

## Privacy and security

- Your notes go only to your own server or computer, never to anyone else's.
- Devices need the pairing code: 12 random characters (60 bits).
- The connection is plain HTTP. Over Tailscale it's encrypted; on your home network it isn't, so anyone on that network could read notes as they sync.
- The server keeps the notes as they are on your devices, without encrypting them again (unlike Nextcloud sync), in its data folder (on an Umbrel, the app's data, which Umbrel's backups include).
- On an Umbrel, the page with the pairing code is behind Umbrel's login. Devices reach only `/saberplus/v1/`, which needs the pairing code.
- A computer listens only on its Tailscale address, and answers only devices on the tailnet (or itself).

## How it works

`lib/data/peer_sync/`:

- `peer_server.dart`: the HTTP server (port 47615) on the computer and in SaberPlus Sync. Every request has `Authorization: Bearer <code>`. `GET /saberplus/v1/files` lists the files as JSON (`[{p: path, m: last modified in ms, s: size}]`); `GET`, `PUT ?modified=` and `DELETE /saberplus/v1/file?path=` read, write and delete one. Paths start with `/` and are refused if they'd leave the notes folder. Also `PeerPairing`, what the QR code holds: `saberplus-sync://pair?address=…&code=…`.
- `peer_store.dart`: the files in a folder. A file is written beside its place and then renamed into it, so a device reading it at the same time never gets half of it.
- `peer_client.dart`: a device's side of those requests.
- `peer_sync_engine.dart`: the sync itself, run by each device. It keeps an index of what the device and the server both had after the last sync (`peer_sync_index.json` in the app's support folder, outside the notes folder, kept per server address and notes folder). A file on one side only was deleted on the other if it's in the index and unchanged since; otherwise it's new and copied.
- `peer_sync.dart`: settings, when a device syncs, and serving a computer's notes. Received files are written through `FileManager`, so the app updates and Nextcloud sync (if on) uploads them.

`sync_server/`: SaberPlus Sync.

- `server.dart`: serves the notes in `$SABERPLUS_SYNC_DATA/notes` (default `/data/notes`), with the pairing code in `$SABERPLUS_SYNC_DATA/pairing_code`.
- `pairing_page.dart`: the page at `/`, its QR code at `/qr.svg?address=`, and `POST /new-code`.
- `Dockerfile`: builds the image from the repository's root (`docker build -f sync_server/Dockerfile .`), for x86 and ARM. `.github/workflows/sync_server.yml` publishes it to `ghcr.io/devmello/saberplus-sync` on pushes to `main` (as `latest`) and on tags `sync-server-v1.2.3` (as `1.2.3`).
- `umbrel/`: the Umbrel app store.

The saved note format doesn't change.

## Not checked yet

- On an Umbrel: the image and the app store haven't been installed on one. The server has been run as a Linux program (in WSL) and with Docker, and phones synced with it on an Android emulator, but Umbrel's login proxy, its data folder permissions and installing from the app store haven't been tried.
- The macOS app, syncing with a server or serving its notes: only the automated tests, which run the same code. Whether macOS lists Tailscale's address for SaberPlus to listen on hasn't been tried.
- Scanning with a real camera: scanning has been tried only on an Android emulator.
- iOS: the code is the same as Android's, but it hasn't been run.
