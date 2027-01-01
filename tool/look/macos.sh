#!/usr/bin/env bash
# Pictures of the built app on macOS.
set -uo pipefail
mkdir -p look
app=$(ls -d build/macos/Build/Products/Release/*.app)
open "$app"; sleep 12
screencapture -x look/1-start.png
osascript -e 'tell application "System Events" to tell (first process whose frontmost is true) to get {name, position of window 1, size of window 1}' || true
pkill -f "$app" || true
