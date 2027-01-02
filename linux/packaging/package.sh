#!/usr/bin/env bash
# Packages the Linux release build (flutter build linux --release) as a .tar.gz, a .deb
# and an AppImage in out/.   Usage: bash linux/packaging/package.sh 0.1.0
set -euo pipefail
v=$1
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
bundle=build/linux/x64/release/bundle
id=io.github.lin8x.fluidtransfer
icon=assets/icon.png
desktop=linux/packaging/$id.desktop
[[ -x "$bundle/fluidtransfer" ]] || { echo "Build first: flutter build linux --release" >&2; exit 1; }
mkdir -p out

# .tar.gz: the bundle as it is.
t=FluidFiles_${v}_linux-x64
rm -rf "$t" && cp -r "$bundle" "$t"
cp LICENSE README.md "$t/"
tar -czf "out/$t.tar.gz" "$t"
rm -rf "$t"

# .deb (still the "fluidtransfer" package, so it updates 0.2.0): the bundle in /opt/fluidtransfer, a command in /usr/bin and a menu entry.
d=$(mktemp -d)
mkdir -p "$d/DEBIAN" "$d/opt/fluidtransfer" "$d/usr/bin" "$d/usr/share/applications" "$d/usr/share/icons/hicolor/256x256/apps"
cp -r "$bundle"/. "$d/opt/fluidtransfer/"
ln -s /opt/fluidtransfer/fluidtransfer "$d/usr/bin/fluidtransfer"
ln -s /opt/fluidtransfer/fluidtransfer "$d/usr/bin/fluidfiles"
cp "$desktop" "$d/usr/share/applications/"
cp -r linux/packaging/icons/hicolor/. "$d/usr/share/icons/hicolor/"
size=$(du -sk "$d/opt" | cut -f1)
cat > "$d/DEBIAN/control" <<CONTROL
Package: fluidtransfer
Version: $v
Section: utils
Priority: optional
Architecture: amd64
Depends: libgtk-3-0, libglib2.0-0
Recommends: zenity, adb, poppler-utils
Installed-Size: $size
Maintainer: Lin8x <lin8x.github@gmail.com>
Homepage: https://github.com/Lin8x/FluidFiles
Description: Move and back up anything between phones and computers
 FluidFiles sends files between any phones and computers over Wi-Fi or a USB
 cable, encrypted, and keeps incremental backups on a computer or drive.
CONTROL
dpkg-deb --root-owner-group --build "$d" "out/FluidFiles_${v}_amd64.deb"
rm -rf "$d"

# AppImage.
a=$(mktemp -d)/FluidFiles.AppDir
mkdir -p "$a/usr/bin"
cp -r "$bundle"/. "$a/usr/bin/"
cp "$desktop" "$a/$id.desktop"
cp "$icon" "$a/$id.png"
cat > "$a/AppRun" <<'RUN'
#!/bin/sh
here=$(dirname "$(readlink -f "$0")")
exec "$here/usr/bin/fluidtransfer" "$@"
RUN
chmod +x "$a/AppRun"
tool=${APPIMAGETOOL:-appimagetool}  # may include arguments, like "appimagetool --appimage-extract-and-run"
ARCH=x86_64 $tool --no-appstream "$a" "out/FluidFiles_${v}_x86_64.AppImage"
ls -l out
