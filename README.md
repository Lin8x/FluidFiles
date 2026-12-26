# FluidFiles

[![CI](https://github.com/Lin8x/FluidFiles/actions/workflows/ci.yml/badge.svg)](https://github.com/Lin8x/FluidFiles/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/Lin8x/FluidFiles)](https://github.com/Lin8x/FluidFiles/releases/latest)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue)](LICENSE)

A file manager for Linux, Windows, macOS and Android that also moves files between your devices,
backs them up and keeps cloud folders in step. The same app everywhere; its layout follows the
window. Files go straight from one device to the other, encrypted, with no account needed.

**Status:** version 0.4.0. See [CHANGELOG.md](CHANGELOG.md). It was called FluidTransfer until
0.3.0. The design is the clickable mockup in [`mockups/files/`](mockups/files/).

## What it does

- **Files**: tabs, split view, five views, search, tags, comments, undo and a Details pane.
- **Archives** open like folders: zip, 7z, rar, tar, iso, deb, rpm and many more.
- **Open with** the system's choice, or an app remembered per file, file type or kind.
- **Properties** with permissions, photo details, checksums and earlier versions. The system's own
  Properties and right-click menu are one click away.
- **Organize** a folder by type, month, size or tag, with a preview and undo.
- **Send** to nearby devices. The first time, both show the same 6-digit code; after that it's one
  tap, over Wi-Fi, a USB cable (with adb) or USB tethering. Every file is checked (SHA-256), and
  broken connections pick up where they stopped.
- **Cloud and backup**: accounts at Nextcloud, WebDAV, S3-compatible storage and SFTP servers show
  as folders whose files download when opened. Backups go to another device, a drive or a cloud
  account, incrementally: 7 daily, 4 weekly and 6 monthly.
- **Drives and network**: every partition is listed, mounted or not, and drives show up as you plug
  them in; add any folder as a drive; shared folders on your network open
  like any other.
- **Space** shows what fills a drive.
- **Updates** install from inside the app, after checking their signature.
- **Yours**: ten themes, every colour, icons per file type, toolbar, sidebar and shortcuts.
- **Fits any window**, from a phone to an ultrawide monitor.

## Install

Download from the [latest release](https://github.com/Lin8x/FluidFiles/releases/latest):

| For | File |
| --- | --- |
| Windows 10 or 11 | `FluidFiles_<version>_windows-x64-setup.exe` (or the `.zip`, no install) |
| macOS 12 or newer | `FluidFiles_<version>_macos.dmg` |
| Debian, Ubuntu, Mint | `FluidFiles_<version>_amd64.deb` |
| Any other Linux | `FluidFiles_<version>_x86_64.AppImage` (or the `.tar.gz`) |
| Android 7 or newer | `FluidFiles_<version>_android.apk` |

- **Windows** asks to let FluidFiles through the firewall the first time: allow it on
  private networks, or other devices can't find this computer.
- **macOS**: the app isn't notarized yet. The first time, right-click it and choose **Open**, or
  allow it in System Settings → Privacy & Security. Allow **Local Network** when asked.
- **Linux**: if your firewall is on, allow TCP and UDP port 47821 (`sudo ufw allow 47821`).
  The folder picker needs `zenity` or a desktop portal.
- **Android**: allow installing from your browser or file manager when asked. The app asks for
  access to photos, videos, music and files when you start it. Android hides `Android/data` and
  `Android/obb` from every app; to open them, install [Shizuku](https://shizuku.rikka.app/), start it,
  and allow FluidFiles in it. Shizuku has to be started again after the phone restarts.
  On GrapheneOS, [Shizuku's guide](https://shizuku.rikka.app/guide/setup/) says Settings → Security →
  Secure app spawning may have to be off. That weakens a protection, so try without it first.
  Without root, this only works in the phone's main user, not in a second user or a work profile.
- **USB cable** transfers need [adb](https://developer.android.com/tools/releases/platform-tools)
  on the computer (`apt install adb`, `brew install android-platform-tools`) and USB debugging
  turned on in the phone's Developer options. USB tethering and Wi-Fi need neither.

### Check a download

```sh
gpg --import fluidfiles-release-key.asc
gpg --verify SHA256SUMS.asc SHA256SUMS
sha256sum --check --ignore-missing SHA256SUMS
```

The key's fingerprint is also in [`docs/release-signing-key.asc`](docs/release-signing-key.asc).

## Not in 0.6.2 yet

- Google Drive, OneDrive and Dropbox show as Coming soon: the app has to be registered with them.
- On Android, network folders and SFTP accounts aren't available, and syncing and automatic backup
  run while the app is open.
- Contacts, messages, call logs and apps aren't moved: only files.
- Backups to a drive or device aren't encrypted there; backups to a cloud account can be.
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
