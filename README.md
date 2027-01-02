<div align="center">

<img src="assets/logo.svg" width="112" height="112" alt="FluidFiles logo">

# FluidFiles

**All your files, on all your devices.**

A free file manager that also sends files between your phone and your computers, and backs them up.<br>No account, and nothing in the middle.

<a href="https://github.com/Lin8x/FluidFiles/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Lin8x/FluidFiles?label=release&color=3bb85f&style=for-the-badge"></a> <a href="LICENSE"><img alt="Free and open source" src="https://img.shields.io/badge/free-open%20source-7b4fe0?style=for-the-badge"></a> <img alt="no account, no tracking" src="https://img.shields.io/badge/no%20account-no%20tracking-ff2d55?style=for-the-badge"><br><a href="https://github.com/Lin8x/FluidFiles/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/Lin8x/FluidFiles/total?label=downloads&style=flat-square"></a> <a href="https://github.com/Lin8x/FluidFiles/actions/workflows/ci.yml"><img alt="Tests" src="https://img.shields.io/github/actions/workflow/status/Lin8x/FluidFiles/ci.yml?branch=main&label=tests&style=flat-square"></a> <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/github/license/Lin8x/FluidFiles?style=flat-square"></a>

<br>

<a href="#windows"><img src="docs/images/get-windows.svg" height="56" alt="Get it for Windows"></a> <a href="#mac"><img src="docs/images/get-mac.svg" height="56" alt="Get it for Mac"></a> <a href="#linux"><img src="docs/images/get-linux.svg" height="56" alt="Get it for Linux"></a><br><a href="#android"><img src="docs/images/get-android.svg" height="56" alt="Get it for Android"></a><br><a href="https://github.com/Lin8x/FluidFiles/releases"><img src="docs/images/get-releases.svg" height="56" alt="All releases and downloads"></a>

</div>

<br>

<p align="center">
  <img src="docs/images/card-1.webp" width="32%" alt="Plug it in, and it's there. Drives, cards and phones show up on their own.">
  <img src="docs/images/card-2.webp" width="32%" alt="Every file, one app. Tabs, split view, search and previews on all your devices.">
  <img src="docs/images/card-3.webp" width="32%" alt="See what's filling the drive. Space draws your biggest folders and files as a map.">
  <br><sub>FluidFiles with made-up files.</sub>
</p>

**Contents:** [Overview](#what-is-fluidfiles) · [Features](#features) · [Coming later](#coming-later) · [Installation](#installation) ([Windows](#windows) · [Mac](#mac) · [Linux](#linux) · [Android](#android)) · [Updating](#updating-and-uninstalling) · [Verifying downloads](#verifying-downloads) · [Security and privacy](#security-and-privacy) · [Why I made this](#why-i-made-this) · [Building from source](#building-from-source) · [Documentation](#documentation) · [License](#license)

<br>

# What is FluidFiles?

There's a video on your phone and you want it on the laptop next to it. If one company had made both, that would take a tap. It didn't, so you send the video to yourself in a chat app, which squashes it, and then you download it again on the other side.

With FluidFiles on both, you pick the video, tap the laptop, and it goes straight across your Wi-Fi in full quality. The first time, both screens show the same 6-digit code so you know you've got the right device. After that it's one tap. If the connection drops halfway, it carries on from where it stopped.

The rest of the time it's your file manager. It has tabs, split view, search and previews, it opens zip files like folders, and it looks and works the same on Windows, Mac, Linux and Android, so you only have to learn it once.

<p align="center">
  <img src="docs/images/screenshot-files.png" width="860" alt="FluidFiles in a wide window and on a phone, showing a home folder and the details of a picture">
  <br><sub>The same app on a computer and a phone. The files are made up.</sub>
</p>

<br>

# Features


<p align="center">
  <img src="docs/images/how-it-works.svg" width="600" alt="A video moves from a phone straight to a laptop. A bar fills up and a check mark shows that it arrived.">
</p>

<table>
<tr>
<td width="50%" valign="top"><h3>📲 Send to your other devices</h3>Pick a file, tap the device, done.</td>
<td width="50%" valign="top"><h3>📁 Find your way around</h3>Tabs, two folders side by side, and search.</td>
</tr>
<tr>
<td width="50%" valign="top"><h3>🗜️ Open zip files</h3>They open like a normal folder.</td>
<td width="50%" valign="top"><h3>💾 Back up your files</h3>To a drive, another device or the cloud.</td>
</tr>
<tr>
<td width="50%" valign="top"><h3>🧹 Clean up a messy folder</h3>See the result first. Undo it if you like.</td>
<td width="50%" valign="top"><h3>📊 See what fills your drive</h3>The biggest files stand out.</td>
</tr>
<tr>
<td width="50%" valign="top"><h3>🔌 Plug in a drive</h3>It shows up on its own.</td>
<td width="50%" valign="top"><h3>🎨 Make it yours</h3>Ten themes, and you can change every color.</td>
</tr>
</table>

<details>
<summary><b>See every feature</b></summary>
<br>

| | |
|---|---|
| 📁 **Files** | Tabs, split view, seven views, a shelf to collect files on, quick search from any program, search, tags, comments, a details pane, and undo. |
| 📲 **Send** | To devices nearby, over Wi-Fi, a USB cable (with adb) or USB tethering. Every file is checked when it arrives. |
| 🗜️ **Archives** | Open zip, 7z, rar, tar, iso, deb, rpm and many more as if they were folders, and change what's in a zip, 7z or tar. |
| 🔁 **Convert** | Pictures to JPG, PNG, WebP or PDF, and PDF pages to pictures. Video and sound too, if you have FFmpeg. |
| 🌿 **Git** | See what changed in a folder, commit, switch branches, pull and push. |
| ☁️ **Cloud** | Nextcloud, WebDAV, S3-compatible storage and SFTP servers show up as folders, and files download when you open them. |
| 💾 **Backup** | To another device, a drive or a cloud account. It copies only what changed and keeps 7 daily, 4 weekly and 6 monthly versions. |
| 🧹 **Organize** | Sort a messy folder by type, month, size or tag. You see the result before it happens, and can undo it. |
| 🔌 **Drives and network** | Drives appear when you plug them in, and shared folders on your network open like any other. |
| 🎨 **Looks** | Ten themes, every color, icons for each file type, and your own toolbar, sidebar and shortcuts. |



## Coming later

- **Google Drive, OneDrive and Dropbox** show as Coming soon in the app, because it has to be registered with them first.
- **On Android,** network folders and SFTP accounts aren't there yet, and syncing and automatic backup only run while the app is open.
- **Contacts, messages, call logs and apps** aren't moved, only files.
- **Backups to a drive or a device** aren't encrypted yet. Backups to a cloud account can be.
- **iPhone and iPad** aren't supported.

</details>

<p align="center">
  <img src="docs/images/screenshot-themes.png" width="860" alt="Appearance settings with ten themes and a list of colors">
  <br><sub>Pick a theme, then change any color in it.</sub>
</p>

<br>

# Installation

Free. No account. No ads. Pick your device to see how to install it.

<p align="center">
  <a href="#windows"><img src="docs/images/get-windows.svg" height="60" alt="Get it for Windows"></a> <a href="#mac"><img src="docs/images/get-mac.svg" height="60" alt="Get it for Mac"></a> <a href="#linux"><img src="docs/images/get-linux.svg" height="60" alt="Get it for Linux"></a><br><a href="#android"><img src="docs/images/get-android.svg" height="60" alt="Get it for Android"></a>
</p>

<p align="center">
  <a href="https://github.com/Lin8x/FluidFiles/releases"><img src="docs/images/get-releases.svg" height="60" alt="All releases and downloads"></a>
</p>

Every button below opens the [latest release](https://github.com/Lin8x/FluidFiles/releases/latest), where you pick the file for your device.

## Windows

For Windows 10 or 11.

<p align="center">
  <a href="https://github.com/Lin8x/FluidFiles/releases/latest"><img src="docs/images/get-github.svg" height="60" alt="Download for Windows from GitHub"></a>
</p>

- **Installer:** the file ending in `_windows-x64-setup.exe`.
- **Without installing:** the file ending in `_windows-x64.zip`. Unzip it anywhere and open it.

The first time, Windows asks to let FluidFiles through the firewall. Allow it on private networks, or your other devices can't find this computer.

## Mac

For macOS 12 or newer.

<p align="center">
  <a href="https://github.com/Lin8x/FluidFiles/releases/latest"><img src="docs/images/get-github.svg" height="60" alt="Download the .dmg from GitHub"></a>
</p>

Get the file ending in `_macos.dmg`. The app isn't notarized by Apple yet, so the first time, right-click it and choose **Open**, or allow it in **System Settings → Privacy & Security**. Allow **Local Network** when your Mac asks, so it can find your other devices.

## Linux

For 64-bit PCs (x86_64).

<p align="center">
  <a href="https://github.com/Lin8x/FluidFiles/releases/latest"><img src="docs/images/get-github.svg" height="60" alt="Download the .deb or AppImage from GitHub"></a>
</p>

- **Debian, Ubuntu or Mint:** the file ending in `_amd64.deb`. Install it with `sudo apt install ./FluidFiles_*_amd64.deb`.
- **Any other Linux:** the file ending in `_x86_64.AppImage`. Allow it to run (`chmod +x`), then open it. There's a `.tar.gz` too.

If your firewall is on, let your devices through with `sudo ufw allow 47821`. The folder picker needs `zenity` or a desktop portal.

## Android

For Android 7 or newer.

<p align="center">
  <a href="https://github.com/Lin8x/FluidFiles/releases/latest"><img src="docs/images/get-github.svg" height="60" alt="Download the APK from GitHub"></a>
</p>

Get the file ending in `_android.apk` on your phone, open it and tap **Install**. If your phone asks, allow installs from your browser. FluidFiles then asks for access to your files.

<details>
<summary><b>Opening Android/data and Android/obb</b></summary>
<br>

Android hides these two folders from every app. To open them, install [Shizuku](https://shizuku.rikka.app/), start it, and allow FluidFiles in it. You have to start Shizuku again after the phone restarts.

On GrapheneOS, [Shizuku's guide](https://shizuku.rikka.app/guide/setup/) says **Settings → Security → Secure app spawning** may have to be off. That weakens a protection, so try without it first. Without root, this only works for the phone's main user, not in a second user or a work profile.

</details>

<details>
<summary><b>Sending over a USB cable</b></summary>
<br>

The computer needs [adb](https://developer.android.com/tools/releases/platform-tools) (`apt install adb` or `brew install android-platform-tools`), and the phone needs USB debugging turned on in Developer options. Wi-Fi and USB tethering need neither.

</details>

## Updating and uninstalling

FluidFiles looks for a new version when it opens, checks its signature, and installs it from inside the app. Uninstall it like any other app. Your files stay where they are.

<br>

# Verifying downloads

Every release comes with `SHA256SUMS`, signed with the key in [docs/release-signing-key.asc](docs/release-signing-key.asc) (fingerprint `38A7 AF9B B38F 210C 3534  B563 2BC5 AE8D 44C2 FB70`). The key still carries the app's old name, FluidTransfer.

```sh
gpg --import fluidfiles-release-key.asc
gpg --verify SHA256SUMS.asc SHA256SUMS
sha256sum --check --ignore-missing SHA256SUMS
```

# Security and privacy

Files go straight from one device to the other, encrypted, and never pass through a server of mine. Each device has its own key. The 6-digit code comes from both of them, so somebody sitting in between can't make the codes match, and after linking, every request carries a secret only your two devices know. The details are in [docs/architecture.md](docs/architecture.md). To report a problem, see [SECURITY.md](SECURITY.md).

<br>

# Why I made this

Two devices on the same desk, both yours, should be able to hand each other a file without a chat app in between. I wanted that, and one file manager that worked the same on all of them.

In 2022 a man told Tim Cook that he couldn't send his mum certain videos, because he had an iPhone and she didn't, and asked if Apple would fix it. Cook's answer was ["Buy your mom an iPhone."](https://www.npr.org/2022/09/08/1121756012/iphone-android-text-message-green-blue-tim-cook) Apple had already talked about this in private. Years before, one of its executives [wrote in an email](https://www.theverge.com/2021/4/9/22375128/apple-imessage-android-eddy-cue-emails-epic-deposition) that putting iMessage on Android would make it easier for iPhone families to give their kids Android phones. The green bubble was a decision, and it sells iPhones.

Samsung does its own version of this. It ran ads making fun of Apple for taking away the headphone jack, and when it took away its own, it [quietly took the ads down](https://appleinsider.com/articles/19/08/08/samsung-removes-ads-mocking-apple-after-removing-headphone-jack).

After a while you see it everywhere. Your phone or your app won't do some ordinary thing, and you assume it must be hard. Usually it isn't. Somebody worked out that they'd make more money if you couldn't. That bothers me, because tech is the one place where a person with an idea can make almost anything, and most people only ever get to see the fences. You should have some of that freedom too.

So I want there to be free, open source versions of the apps we use every day. They should be safe, with all the code out in the open so anyone can check it. You should be able to back them up, and they should feel good enough that you'd put them on your mum's phone. I build them with AI because that's the quickest way for me to get an app to that point, keep it free, and still add the things people ask for. If something is missing or broken, [tell me](https://github.com/Lin8x/FluidFiles/issues).

If you'd like to help me keep going, you can [support me on PayPal](https://paypal.me/parprogrammer) (@parprogrammer). The apps stay free either way.

<br>

# Building from source

With [Flutter](https://docs.flutter.dev/get-started/install) 3.50 or newer:

```sh
flutter pub get
flutter test
flutter run -d linux        # or windows, macos, or a connected Android phone
```

# Documentation

[Architecture](docs/architecture.md) · [Releasing](docs/releasing.md) · [Contributing](CONTRIBUTING.md) · [Mockups](mockups/README.md) · [Changelog](CHANGELOG.md)

# License

[Apache-2.0](LICENSE). The Roboto Flex font is under the [SIL Open Font License](assets/fonts/OFL.txt).
