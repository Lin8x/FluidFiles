#!/usr/bin/env bash
# Made-up files and a finished welcome for the pictures look.yml takes. Only for a throwaway machine.
set -euo pipefail
[[ -n "${CI:-}" ]] || { echo "Only for GitHub's machines: it writes into the home folder." >&2; exit 1; }
cd "$HOME"
mkdir -p Documents/Work Downloads Pictures Music Videos Desktop
for f in "Budget 2025.xlsx" "Lease agreement.pdf" "Resume.docx" "Notes.txt" "Trip.jpg" "Song.mp3" "Backup.zip" "Clip.mp4"; do head -c 20000 /dev/zero > "Documents/$f"; done
case "$(uname -s)" in
  Linux) d="$HOME/.local/share/io.github.lin8x.fluidtransfer" ;;
  Darwin) d="$HOME/Library/Application Support/$(defaults read "$GITHUB_WORKSPACE"/build/macos/Build/Products/Release/*.app/Contents/Info.plist CFBundleIdentifier)" ;;
  *) d="$(cygpath "$APPDATA")/io.github.lin8x/fluidtransfer" ;;
esac
mkdir -p "$d/state"
echo '{"onboarded":true,"deviceName":"Demo"}' > "$d/state/settings.json"
