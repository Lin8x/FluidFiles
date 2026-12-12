# FluidTransfer agent guide

Read [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/architecture.md](docs/architecture.md)
before changing the app. Treat the current request as the task.

## Product decisions to preserve

- One Flutter app for Android, Linux, Windows and macOS; phone and computer screens look the
  same. Material comes from `package:material_ui`.
- Send finds nearby devices by itself. There is no link-first step: a new device checks a
  6-digit code once, then sending is one tap. Typing an address is only a small link.
- The connection (Wi-Fi, USB cable, USB tethering) is asked on each send by default.
  Duplicates are asked each time by default. Folders are picked by hand.
- Black wallpaper and the Fluid colours (#0A84FF, #64D2FF) are the defaults. The app never
  changes Wi-Fi settings itself; it only opens them.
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
