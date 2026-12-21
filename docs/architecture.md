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
| `lib/ui/` | The screens, built from the mockup in `mockups/app/`. |
| `lib/files/` | The file manager's file work: listing, copy and move on a background isolate with name-clash answers, the trash (freedesktop.org layout), undo, drives and folders, system icons (MIME database plus icon theme), thumbnails, backup status. |
| `lib/ui/files/` | The file manager window on computers, built from `mockups/files/` (draft 12): `fm_shell.dart` (window, commands, keys, fitting the window), `controller.dart` (tabs, panes, history, selection), `fm_views.dart` (Details, List, Icons, Columns, Gallery), `fm_sidebar.dart`, `fm_details.dart`, `fm_status.dart`, `fm_apps.dart` (Nearby, Activity and the app's own screens inside the window). |
| `lib/ui/layout.dart` | Window shapes and every breakpoint the layout switches at. |
| `lib/ui/shell.dart` | The app frame: bottom bar, rail or sidebar around one navigator per place. |
| `test/engine_test.dart` | Two engines talking over real HTTPS on this machine. |
| `test/layout_test.dart`, `test/layout_golden_test.dart` | Navigation per shape, state kept across resizes, no overflow; screenshots of the main screens at every shape (`test/goldens/`). |

## Layout

The layout follows the window, never the kind of device. `AdaptiveLayout` (in `MaterialApp.builder`)
works out a `WindowShape` from the window's width and height, minus the on-screen keyboard, and
every screen reads it as `context.shape`:

| Shape | When | Arrangement |
| --- | --- | --- |
| `narrowTall` | width < 600, or 9:16 and taller up to 840 | one pane, bottom navigation bar, bottom sheets |
| `medium` | 600 to 839 | navigation rail, list and page side by side where they fit |
| `wide` | 840 to 1599 | sidebar, two panes, more columns |
| `veryWide` | 1600 and up | as wide, a third pane, content kept to a readable width |
| `shortWide` | height < 480, width 600 and up | rail, compact headers, footer buttons scroll with the page |
| `veryShort` | height < 360 | compact rail, pictures and side panels hide first |

All the numbers are in `Breakpoints`, so every screen switches at the same sizes; the mockup
uses the same names and values in CSS container queries. Only the arrangement changes: every
shape has the same screens and actions.

State that must survive a resize lives above the shape-specific chrome in `AppShell`: the
selected place, one `Navigator` per place (under a `GlobalKey`, so open screens, controllers,
scroll positions and typed text are moved rather than rebuilt), and the open settings page,
whose widgets are kept alive by `GlobalKey`s as they move between one and two panes. Scroll
views also carry `PageStorageKey`s. Changes settle with a 200 ms fade (`ShapeFade`), instant
when the system asks for less motion. Every `Screen` scrolls, so nothing is pushed off a short
window.

Golden images are rendered with the app's own font (`flutter_test_config.dart` loads Roboto Flex
and the Material icons) and compared with a 0.5 % tolerance. After a deliberate change:
`flutter test --update-goldens --tags golden`.

## The file manager

On Linux, Windows and macOS the app opens as a file manager (`FileManager`, switchable in
Settings › Features); phones keep the tabbed `AppShell`. Its sidebar holds the FluidTransfer
places, which open the existing screens inside the window in their own navigators.

Every change to files goes through `FileOps`, which records an undo step for it. Copies run on
a background isolate with pause and cancel; name clashes are all asked about before anything
is written. Deleting moves to the trash: on Linux the same freedesktop.org trash the desktop
uses (`~/.local/share/Trash`, or `.Trash-<uid>` on other drives); on Windows and macOS a trash
folder in the app's data for now.

The window follows the mockup's width rules (labels fold below 1150 px, the Details pane hides
below 980, the sidebar becomes a rail below 820 and a button below 480); Details columns drop
by pane width. Backup status comes from the backup settings (which folders, the last backup);
encryption isn't built yet, so nothing shows as encrypted.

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
