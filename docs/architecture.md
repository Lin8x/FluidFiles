# How FluidFiles works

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
| `lib/core/updates.dart` | Finding, downloading and checking new versions; `pgp.dart` checks the release signature, `update_install.dart` installs. |
| `lib/core/store.dart` | This device's identity, linked devices, settings and history. |
| `lib/core/categories.dart` | What "Photos", "Documents" and the rest mean on each system. |
| `lib/core/handover.dart` | Hands a folder opened from another app to the FluidFiles that's already running. |
| `lib/core/look.dart` | Everything about the look: colours, presets, icons per file type, toolbar, sidebar, shortcuts. |
| `lib/ui/window.dart` | The window's buttons inside the app and moving the window by its bar. Each desktop's runner answers the `fluidtransfer/window` channel (`window_frame.cc`, `window_frame.cpp`, `MainFlutterWindow.swift`). |
| `lib/files/` | The file manager's file work: listing, copy and move on a background isolate, trash, undo (`ops.dart`), archives through libarchive (`archives.dart`), organizing, comments and tags (`notes.dart`), the shared clipboard (`clipboard.dart`), search (`search.dart`), new names for many files (`rename.dart`), Open with (`apps.dart`), system menus (`system.dart`), Properties (`props.dart`), drives (`drives.dart`), network places (`network.dart` finds them, `netplaces.dart` connects), disk space (`space.dart`, `ntfs.dart`), Git (`git.dart`), programs that use a file (`in_use.dart`), converting (`ops_convert.dart`), PDF pages from the system's own reader (`pdf.dart`), quick search's keys (`quick_key.dart`), and notes about running copies so they can go on after a restart (`copy_notes.dart`). |
| `lib/cloud/` | Cloud accounts: the services behind `CloudProvider` (`webdav.dart`, `s3.dart`, `sftp.dart`, `oauth.dart`), keeping a folder in step (`sync.dart`), the queue and settings (`service.dart`), backups to an account (`cloud_backup.dart`), encryption (`crypt.dart`), the keychain (`secrets.dart`), the command line (`command.dart`). |
| `lib/ui/files/` | The window, built from `mockups/files/`: `fm_shell.dart` (frame, commands, keys), `controller.dart` (tabs, panes, selection), `fm_views.dart`, `fm_sidebar.dart`, `fm_details.dart`, `fm_menus.dart`, `fm_cloud.dart` (Cloud and backup), `fm_places.dart` (This computer, Network), `fm_space.dart`, `fm_shelf.dart`, `fm_git.dart`, `fm_convert.dart`, `fm_pdf.dart`. |
| `lib/ui/layout.dart` | Window shapes and every breakpoint the layout switches at. |
| `lib/ui/` | Settings, sending, setup and the shared widgets. |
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

State that must survive a resize lives in `FileManagerState` and `FmController`: tabs, selection,
scroll positions, the open settings section. Views sit under `GlobalKey`s, so they are moved between
arrangements and never rebuilt. Changes settle with a 200 ms fade, instant when the system asks for
less motion. `test/support/fit.dart` fails a test when anything on screen is cut off.

Golden images are rendered with the app's own font (`flutter_test_config.dart` loads Roboto Flex
and the Material icons) and compared with a 0.5 % tolerance. After a deliberate change:
`flutter test --update-goldens --tags golden`.

## The file manager

`FileManager` is the app's only home, on every platform. A pane shows a `Loc`: a folder, a folder in
an archive, Recent, the Trash, or one of the app's pages (Nearby, Transfers, Cloud and backup, This
computer, Network, Space, Settings).

Every change to files goes through `FileOps`, which records an undo step for it. Copies run on a
background isolate with pause and cancel; name clashes are asked about before anything is written.
Deleting moves to the trash: the desktop's own on Linux, the Recycle Bin on Windows (`recycle_bin.dart`),
and one in the app's data on macOS and Android. Programs are started by `programs.dart`, each system's own way.

Android 11 and newer hide `Android/data` and `Android/obb` from every app. `lib/files/hidden.dart` says
which paths those are and sends work on them over the `fluidtransfer/hidden` channel to `FileHelper.kt`,
which Shizuku runs with the rights of `adb`. `FileOps`, `Trash` and `listFolder` check
`HiddenFolders.covers` first; code that needs a normal file (other apps, sending, archives) gets a copy
from `HiddenFolders.readable`. New files there take the access rules of the app's own folder, so the app
can use them.

Anything files can be dropped on is an `FmDropTarget` (`fm_drag.dart`), which takes drags that start
in the window and drags the system runs. On computers every drag is the system's, so files can go to other
windows: `linux/runner/file_drag.cc`, `windows/runner/file_drag.cpp` and `FileDrag` in
`macos/Runner/MainFlutterWindow.swift` answer the same `fluidtransfer/drag` channel. Files inside an
archive or only in the cloud stay in the window.

System calls Flutter doesn't have go over the `fluidtransfer/shell` channel: Explorer's menu and
Properties on Windows, native menus, network volumes and the keychain on macOS, other apps, storage
volumes and the key store on Android. Linux uses D-Bus and freedesktop files directly.

## Cloud accounts

Each account has a folder on this device. `AccountSync` keeps an index of every file as it was when
both sides last matched. Files that are only in the index show in the window as online-only and
download when they're opened. A look at the folder (every 20 seconds, and after the app changes
something) uploads what's new, and deletes there what was deleted here. A look at the service (when a
folder is opened, and every few minutes) takes over changes from there.

Safety rules: nothing happens while the folder's marker file is missing; many files gone at once are
asked about first; a file is only made online-only after the service confirms it has that version;
uploads compare the version there first, and by default both are kept when both changed.

## Updates

When it opens, every few hours after that, and from Settings, the app asks GitHub for the latest release. A background isolate gets
`SHA256SUMS` and `SHA256SUMS.asc`, checks the signature with the release key built into the app,
downloads the file for this kind of install and compares its checksum. Only then is it installed:

| Installed from | How it updates |
| --- | --- |
| AppImage | the file is replaced where it is |
| `.tar.gz`, Windows `.zip`, `.dmg` | the new files are unpacked next to the old ones and swapped once the app is closed; if one can't be moved, all go back |
| `.deb` | `pkexec apt-get install`, so the system asks for the password |
| Windows installer | the new installer runs silently after the app closes; Windows may ask for permission |
| `.apk` | Android's installer, which asks to confirm and only takes the same signing key |

A small helper script waits for the app to close, finishes the job and opens it again. The names of
the release files are part of this: old versions look for them, so don't rename them.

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

A backup place is a linked device, a folder or a cloud account. Files are stored by SHA-256 under
`FluidFiles Backups/<device id>/objects/`, with one JSON snapshot per backup listing paths,
sizes, dates and hashes. Only files whose hash isn't stored yet are sent. Old snapshots are
pruned to 7 daily, 4 weekly and 6 monthly; objects no snapshot uses are removed. A restore
never overwrites a newer file, and only writes inside the home folder (computers) or shared
storage (Android).
