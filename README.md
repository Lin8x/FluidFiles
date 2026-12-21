# FluidTransfer

[![CI](https://github.com/Lin8x/FluidTransfer/actions/workflows/ci.yml/badge.svg)](https://github.com/Lin8x/FluidTransfer/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/Lin8x/FluidTransfer)](https://github.com/Lin8x/FluidTransfer/releases/latest)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

Move and back up anything between phones and computers. Like Smart Switch or Migration
Assistant, but it works between any phone and any computer, in any direction: Android to
Windows, Mac to Android, Linux to Linux. No account, no cloud. Your files go straight from one
device to the other, encrypted.

**Status:** version 0.2.0, for Linux, Windows, macOS and Android. See
[CHANGELOG.md](CHANGELOG.md). The design is the clickable mockup in [`mockups/app/`](mockups/app/)
(draft 4.2 approved; draft 5, the adaptive layout, awaiting approval).

## What it does

- **Send** finds FluidTransfer on nearby devices by itself. The first time two devices meet,
  both show the same 6-digit code, so you know you're talking to the right one. After that
  it's one tap.
- **Pick what to send**: photos, videos, music, documents and downloads by category, or any
  folders and files by hand. Drag and drop works on computers.
- **Choose how it travels** on each send: Wi-Fi, a USB cable (with adb), or USB tethering.
  Or set one in Settings and never be asked.
- **Every file is checked** after it arrives (SHA-256), and broken connections pick up where
  they stopped.
- **Duplicates**: asked each time by default (keep both, replace, or skip), or set a rule.
- **Back up** a phone or computer to another device or to any folder or drive. Backups are
  incremental, keep 7 daily, 4 weekly and 6 monthly copies, and restore whole dates or single
  items, to this device or another.
- **Received files are sorted** into Pictures, Videos, Music and Documents, or kept in one folder.
- **Looks the same everywhere**: the phone and computer apps share every screen. Black by
  default, with seven themes, your own colours, light and dark wallpapers.
- **Fits any window**: the layout follows the size of the window, not the kind of device. A
  narrow window gets a bottom bar, a medium one a side rail, a wide one a sidebar with lists and
  pages side by side; short and very short windows keep the content and drop the decoration.
  Resizing keeps the open screen, the selection, the scroll position and what you typed.

## Install

Download from the [latest release](https://github.com/Lin8x/FluidTransfer/releases/latest):

| For | File |
| --- | --- |
| Windows 10 or 11 | `FluidTransfer_<version>_windows-x64-setup.exe` (or the `.zip`, no install) |
| macOS 12 or newer | `FluidTransfer_<version>_macos.dmg` |
| Debian, Ubuntu, Mint | `FluidTransfer_<version>_amd64.deb` |
| Any other Linux | `FluidTransfer_<version>_x86_64.AppImage` (or the `.tar.gz`) |
| Android 7 or newer | `FluidTransfer_<version>_android.apk` |

- **Windows** asks to let FluidTransfer through the firewall the first time: allow it on
  private networks, or other devices can't find this computer.
- **macOS**: the app isn't notarized yet. The first time, right-click it and choose **Open**, or
  allow it in System Settings → Privacy & Security. Allow **Local Network** when asked.
- **Linux**: if your firewall is on, allow TCP and UDP port 47821 (`sudo ufw allow 47821`).
  The folder picker needs `zenity` or a desktop portal.
- **Android**: allow installing from your browser or file manager when asked. The app asks for
  access to photos, videos, music and files when you start it.
- **USB cable** transfers need [adb](https://developer.android.com/tools/releases/platform-tools)
  on the computer (`apt install adb`, `brew install android-platform-tools`) and USB debugging
  turned on in the phone's Developer options. USB tethering and Wi-Fi need neither.

### Check a download

```sh
gpg --import fluidtransfer-release-key.asc
gpg --verify SHA256SUMS.asc SHA256SUMS
sha256sum --check --ignore-missing SHA256SUMS
```

The key's fingerprint is also in [`docs/release-signing-key.asc`](docs/release-signing-key.asc).

## Not in 0.2.0 yet

- Contacts, messages, call logs and apps aren't moved: only files.
- Wi-Fi Direct and hotspot connections come in a later version.
- Backups are encrypted while they travel, not at rest on the backup drive.
- On a phone, automatic backup runs when you open the app (once a day), not in the background.
- iPhone and iPad aren't supported.

## How it works

Devices find each other with a small UDP announcement on port 47821 and talk over HTTPS on
the same port. Each device has its own key and certificate; linking checks a 6-digit code
derived from both certificates and from random numbers each side commits to first, so a
device in the middle can't make the codes match. After that, every request carries a secret
only the two devices know. See [docs/architecture.md](docs/architecture.md).

## Build it yourself

With [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer:

```sh
flutter pub get
flutter test
flutter run -d linux        # or windows, macos, or a connected Android phone
```

Releases are built by GitHub Actions; see [docs/releasing.md](docs/releasing.md).

## License

[Apache 2.0](LICENSE). The Roboto Flex font is under the [SIL Open Font License](assets/fonts/OFL.txt).
