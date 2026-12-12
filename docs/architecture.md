# How FluidTransfer works

One Flutter app for Android, Linux, Windows and macOS. Every screen is shared; only a few
system calls differ (`lib/core/platform.dart`, and `MainActivity.kt` on Android).

## Code map

| Where | What |
| --- | --- |
| `lib/core/engine.dart` | The engine: linking, sending, receiving, backups, restore, history. |
| `lib/core/worker.dart` | A background isolate that runs the HTTPS server and does all bulk file and network work (uploads, copies, hashing), so the screens never stutter. |
| `lib/core/discovery.dart` | Finding devices nearby (UDP). |
| `lib/core/client.dart` | Talking to a linked device (HTTPS with its pinned certificate), and the pairing code. |
| `lib/core/backup.dart` | The backup store: content-addressed objects plus snapshots. |
| `lib/core/usb.dart` | USB cable transfers through adb port forwarding. |
| `lib/core/store.dart` | This device's identity, linked devices, settings and history. |
| `lib/core/categories.dart` | What "Photos", "Documents" and the rest mean on each system. |
| `lib/ui/` | The screens, built from the approved mockup in `mockups/app/`. |
| `test/engine_test.dart` | Two engines talking over real HTTPS on this machine. |

## Finding devices

Each device sends a small JSON hello over UDP port 47821, to the multicast group
239.255.47.21 and to the broadcast address, when it starts and when someone asks. Hellos
carry the device's name, kind, port and certificate fingerprint. Nothing else is shared
until two devices are linked.

## Linking

Every device makes its own EC P-256 key and self-signed certificate the first time it starts.
To link, device A connects to B over TLS and remembers B's certificate fingerprint. Then:

1. A sends a commitment `SHA-256(nA)` to a random number it keeps secret.
2. B answers with its own random number `nB`.
3. A reveals `nA`, plus a fresh shared secret.
4. Both compute the code `SHA-256(sorted fingerprints | sorted nonces) mod 1 000 000` and
   show it as six digits. The person checks that both screens match and approves on B.

Because A commits before seeing `nB`, a device in the middle can't try numbers until the
codes match. After linking, both sides pin each other's fingerprint, and every request
carries the device id and shared secret (compared in constant time).

## Sending

The sender offers a list of files (relative path, size, date, SHA-256). The receiver answers
which ones it already has, asks the person about duplicates if needed, and the sender streams
each file with `PUT /v1/file`. The receiver writes to a `.part` file while hashing, checks
the hash, then moves it into place. A dropped connection resumes from the bytes already
written. All routes to a device (every known address, the USB forward) are tried at once and
the first that answers as the right device wins.

## Backups

A backup place is a linked device or a folder. Files are stored by SHA-256 under
`FluidTransfer Backups/<device id>/objects/`, with one JSON snapshot per backup listing paths,
sizes, dates and hashes. Only files whose hash isn't stored yet are sent. Old snapshots are
pruned to 7 daily, 4 weekly and 6 monthly; objects no snapshot uses are removed. A restore
never overwrites a newer file, and only writes inside the home folder (computers) or shared
storage (Android).
