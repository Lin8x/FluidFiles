# Changelog

Every release of FluidTransfer, newest first. Versions follow [semantic versioning](https://semver.org);
downloads are on each [release page](https://github.com/Lin8x/FluidTransfer/releases).

## Unreleased

## 0.2.0 (2026-12-21)

The layout follows the window, not the device.

- Six window shapes, picked from the window's width and height (Material 3 window size
  classes) and updated live as the window is resized: narrow tall, medium, wide, very wide,
  short wide and very short. Phones in landscape, small desktop windows, split screens and big
  monitors each get the arrangement that fits.
- Home, Backup and Settings are always one tap away: a bottom bar on narrow windows, a side
  rail on medium and short ones, a full sidebar on wide ones.
- Settings shows the list and the page side by side when there's room; Backup uses two
  columns; Home puts the picture beside the actions, plus recent transfers on very wide
  windows; device lists use more columns. Content stops at a readable width.
- Short windows get compact headers and buttons that scroll with the page; very short windows
  hide the pictures first. Every screen scrolls and keeps clear of the keyboard.
- Sheets slide up on narrow windows and show as centred cards on wider ones.
- Resizing keeps the open screen, the selection, scroll positions and typed text, with a gentle
  200 ms settle (instant when the system asks for less motion).
- Screenshot tests of the main screens at every window shape, and tests for navigation,
  resizing and overflow.

## 0.1.0 (2026-12-13)

The first release, for Linux, Windows, macOS and Android.

- Send files between any phones and computers, in any direction. Nearby devices are found by
  themselves; a new device checks a 6-digit code once, then it's one tap.
- Pick photos, videos, music, documents and downloads by category, or any folders by hand.
  Drag and drop on computers.
- Choose Wi-Fi, USB cable or USB tethering on each send, or always use one.
- Encrypted transfers (TLS with pinned device keys), every file checked with SHA-256, and
  transfers that resume after a dropped connection. Pause, resume and cancel.
- Duplicates: ask each time, keep both, replace, or skip. Keep file dates. Optionally free up
  space on the phone after a checked send.
- Backups to a linked device or any folder or drive: incremental, with 7 daily, 4 weekly and
  6 monthly copies, daily automatic backups, and restore of whole dates or single items.
- Received files sorted into Pictures, Videos, Music and Documents, or one folder of your choice.
- Progress notifications, a transfer report, history with resend, and a new-phone checklist.
- Themes: seven presets, your own colours, black, dark, light or system wallpaper, corners and
  text size.
