# FluidFiles agent guide

Read [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/architecture.md](docs/architecture.md)
before changing the app. Treat the current request as the task.

## Product decisions to preserve

- One Flutter app for Android, Linux, Windows and macOS: a file manager whose layout follows the
  window's size, never the kind of device. All breakpoints are in `lib/ui/layout.dart`. Material comes from `package:material_ui`.
- Send finds nearby devices by itself. There is no link-first step: a new device checks a
  6-digit code once, then sending is one tap. Typing an address is only a small link.
- The connection (Wi-Fi, USB cable, USB tethering) is asked on each send by default.
  Duplicates are asked each time by default. Folders are picked by hand.
- The neutral greys with one blue accent (#0A84FF) are the default look; every colour can be
  changed. A button whose feature doesn't work yet isn't shown. The app never
  changes Wi-Fi settings itself; it only opens them.
- What people see says FluidFiles. The app ids, data folders and the discovery and pairing protocol
  keep the old name, so updates keep settings and linked devices.
- Cloud sync never deletes on a hunch: a missing root folder stops it, and many files missing at
  once are asked about. Passwords are only in the system's keychain.
- Bulk file and network work runs in the background isolate (`lib/core/worker.dart`), never
  on the UI isolate.

## UI/UX mockups first

- Before building new or reworked UI, make an interactive HTML prototype, publish it as a
  Claude Artifact and get it approved. Keep it in `mockups/<name>/` with a `mockup.json`.
- Run `./scripts/mockup-status.sh` before using a mockup as a reference. If it's stale, check
  the real app instead.

## Verification

- `flutter analyze` and `flutter test` (the engine tests run two devices over real HTTPS).
- For visual work, run the app (`flutter run -d linux`, or two copies with different `HOME`s
  to test sending) and look at the screens. A passing build isn't proof of layout or colour.
- Publishing a release, making the repository public and store listings need the owner's go-ahead.
