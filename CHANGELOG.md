# Changelog

Every release of FluidFiles, newest first. Versions follow [semantic versioning](https://semver.org);
downloads are on each [release page](https://github.com/Lin8x/FluidFiles/releases).

## 0.8.0 (2027-01-01)

- **Shelf.** Collect files from any folder, then copy or move them all to one place.
- **Cards and Photos.** Two more ways to look at a folder. Photos puts pictures and videos together by month.
- **Quick search from any program.** Alt+Space (Option+Space on a Mac) finds files, folders and commands and
  does sums, while FluidFiles is open. Turn it on in Settings › System integration. KDE and GNOME on Wayland
  ask you which keys to use.
- **Git.** Folders under Git show what changed, and the branch at the bottom. Commit, switch branches, pull
  and push from there. It needs Git on the computer.
- **Convert** pictures to JPG, PNG, WebP or one PDF, PDF pages to pictures, and video and sound with FFmpeg if
  you have it. Make them smaller or remove the location on the way.
- **Read PDFs in Quick Look**, page by page, and zoom in. On Linux this uses Poppler, which most desktops have.
- **Change files inside an archive.** Drop files into a ZIP, 7z or TAR, or delete some. The old one goes to the Trash.
- **Which program uses a file?** When a file or drive is in use, FluidFiles names the program and can ask it
  to close.
- **Settings › Copying:** check every copy, a speed limit, one copy after another, and asking before the Trash.
  A copy that was cut off goes on where it stopped when you open FluidFiles again.
- **Windows:** the Trash is called the Recycle Bin, as everywhere else in Windows.
- **Mac:** shortcuts are written the Mac way (⇧⌘N), and ⌘⌫ moves to the Trash as in Finder.
- **Workspaces** open a set of tabs together, tabs can sit at the side, and a list of names makes many folders at once.

## 0.7.0 (2027-01-01)

- **A new look, closer to macOS, and everything is bigger.** One bar of round button groups instead of
  three, a floating sidebar, folders and files drawn as folders and pages, see-through menus with rounder
  corners, and coloured icons in Settings. Phones get a large title and a floating bar at the bottom.
- **The window's buttons sit in the app**, round and at the left. Settings › Toolbar and sidebar puts them at
  the right or brings your desktop's own title bar back. The sidebar can be hidden.
- The path is in the bar at the bottom. Click the folder's name at the top, or press Ctrl+L, to type one.
  Tabs show once there are two.
- **AppImages and other programs open on Linux.** KDE refused them with "launching executables is not
  allowed in this context". FluidFiles now asks first, then starts the program itself, and gives a
  download the permission to run if it's missing. Scripts, launchers and Java programs too, AppImages
  also without FUSE 2, and it says why when something can't start.
- **Windows:** deleted files go to the real Recycle Bin and can be put back from either side, programs start
  in their own folder, and there's Run as administrator.
- **Mac:** apps start instead of opening as folders, and disk images and installers open in macOS.
- **Much faster** listing, sorting, copying, deleting and searching, most of all in big folders.
- **Find duplicates** by what's in the files, compare two files or both panes, and save a search as a smart folder.
- **Folder tree** in the sidebar, tick boxes, pinned tabs, a new folder from the selection, and taking files out
  of folders. Quick Look shows tables, coloured code and bytes. Ctrl+K does sums.
- Search understands ext:, kind:, -word and re:.

Good to know: on Linux, FluidFiles now uses its own file icons. Settings › File icons › System icons brings your
desktop's back. On a Mac, deleted files are in FluidFiles' Trash, not in Finder's.

## 0.6.2 (2026-12-26)

- **Home always opens on Android.** When Android refuses the storage itself, Home shows the folders that
  do open, like DCIM and Download, and you can add your own. If none does, it's a folder of FluidFiles' own.
- In a second user or profile, Android/data says that only the phone's main user can open it, instead of
  asking for Shizuku, which can't help there.

## 0.6.1 (2026-12-26)

- **Internal storage opens for every user of an Android phone.** FluidFiles always looked in the owner's
  storage, so in a second user or profile it said "You don't have permission to open this folder".
- Allow access no longer leads in a circle: when everything is allowed and Android still refuses a folder,
  FluidFiles says what else to check, like Storage Scopes on GrapheneOS.
- Android/data says so when Shizuku runs but its helper for FluidFiles stops, instead of asking for a
  permission that was already given.
- **Updates show up right away.** FluidFiles looks for a new version each time it opens, not once a
  day. Check for updates opens the update window, and can be pressed again after "You have the
  latest version". It also works on a VPN, where GitHub often refuses to answer.
- On Android, installing goes on by itself once you've allowed it, and an update you didn't finish
  is offered again.

## 0.6.0 (2026-12-25)

- **Copy and paste files with other apps**: Dolphin, Explorer, Finder and the rest, both ways, cut too.
- **Drag files out of the window on Windows and Mac too**, into Explorer, Finder and other apps.
- **Select with a box** drawn beside the names, by pattern (Ctrl+S), or invert the selection.
- **Quick Look** (Space): pictures, text and what's in a folder, without opening them.
- **Rename many files at once** (F2): find and replace, numbers, dates and upper or lower case, with a preview.
- **Safer copying**: folders with the same name can be merged, a file that can't be read can be skipped
  or tried again, a stopped Replace puts the old file back, copied programs still run, and the copy
  shows its speed and the time left.
- **Redo** (Ctrl+Shift+Z), Duplicate (Ctrl+D), Create link, and Shift+Delete to skip the Trash.
- **Search** everywhere or inside the text of files, by kind, date and size, with * and ?.
- **Favourites**: add your own folders to the sidebar.
- **Group by** kind, date, size or letter; **folder sizes** in the Size column; a view of its own for a folder.
- **Find any command** with Ctrl+K. The path bar suggests folders as you type.
- **Keys and mouse**: the list follows the arrow keys, Page Up and Page Down work, a middle click opens a
  folder in a new tab, and the mouse's Back and Forward buttons work.
- Holding dragged files over a folder opens it. The last tabs open again when FluidFiles starts, and
  Settings › System integration can open things with one click.
- FluidFiles can be the default file manager on Linux, and folders opened from other apps show in the open window.
- Fixed: a plain click could count as the start of a drag.

Good to know: this is a big update that has been tried less than usual. Copy and paste with other apps,
and dragging files out on Windows and Mac, haven't been tried by hand yet.

## 0.5.0 (2026-12-25)

- **Android/data and Android/obb open** on Android 11 and newer, through [Shizuku](https://shizuku.rikka.app/),
  a free app that needs no root. Browse, search, copy, move, rename, delete and send what's in there.
  Opening a file in another app opens a copy. Before, the folder asked for a permission that couldn't help.
- **Drag files to and from other apps** on Linux: drop them in Dolphin, on the desktop, in a browser
  or a chat, and drop theirs here. Files dropped on a folder, a sidebar place, a tab or the path bar
  go there, on every computer; before, they always went to the open folder.
- **Details shows Date modified and Kind in smaller windows too**, also with the Details pane open.

## 0.4.0 (2026-12-23)

- **Every drive shows**: built-in partitions that aren't mounted yet are listed like in Dolphin,
  Explorer and Finder, dimmed until you click them. Encrypted ones ask for their password, and
  mapped network drives stay in the list when their server is away.
- **Add drive** mounts a partition where you choose, at startup too if you like (Linux), or keeps any
  folder in the list with its own name and icon.
- **Updates install from inside the app.** FluidFiles looks for a new version once a day and asks.
  Press Update and it downloads the file for your device, checks its signature, installs it and
  opens again. On Android, the system asks you to confirm. Settings › About and updates can
  download it first, or turn this off.
- 0.3.0 and older can't do this yet, so moving to this version is one last manual download.

## 0.3.0 (2026-12-23)

FluidTransfer is now **FluidFiles**: a full file manager for Linux, Windows, macOS and Android
that also sends, backs up and syncs. One app whose layout follows the window, on every device.

- **Updating** from 0.2.0 keeps your settings, linked devices and backups. Received files and
  backups stay in the folders they're in. On a Mac, delete the old FluidTransfer.app yourself.
- **File manager**: tabs, split view, five views (Details, List, Icons, Columns, Gallery), search,
  tags, comments, undo, the Trash, and a Details pane. Phones get a bottom bar and sheets.
- **Archives open like folders**: zip, 7z, rar, tar in all its kinds, iso, cab, deb, rpm and more.
  Look inside, copy single files out, Extract all, or make zip, 7z and tar archives.
- **Open with**: the system's choice first, or an app remembered for one file, a file type or a
  whole kind of file.
- **Properties** with permissions, photo details, checksums and earlier versions, and a button for
  the system's own Properties.
- **Right-click** ends with Show more options, which opens the system's own menu in the same spot.
  Settings can make right-click open that one straight away.
- **Organize** sorts a folder by type, month, size, tag and more, with a preview and one-step undo,
  and can keep doing it for new files.
- **Cloud and backup**: Nextcloud and WebDAV, S3-compatible storage (AWS, Backblaze B2, Wasabi, R2)
  and SFTP servers, several accounts of each, or imported from rclone. Files show as online-only and
  download when you open them. One queue shows everything that uploads, with pause, retry, limits and
  an optional encryption password. Backups can go to a cloud account too. Google Drive, OneDrive and
  Dropbox show as Coming soon until they're registered.
- **This computer** lists drives as you plug them in, with how full they are; **Network** finds
  computers, storage and media servers and opens their shared folders.
- **Space** shows what fills a drive: a tree, a map, the largest files and the biggest file types.
- **Make it yours**: ten themes, a colour picker for every colour, an icon and colour for any file
  type, text and interface size, fonts, toolbar, sidebar and shortcuts. Save and share themes.
- **New icon**.
- Fixed: two settings changed quickly after each other could clash while saving.

Good to know: this version's cloud accounts, network folders and system menus are new and were
checked mostly on Linux. Network folders and SFTP accounts aren't available on Android.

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
