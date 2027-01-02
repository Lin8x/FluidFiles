#!/usr/bin/env bash
# Pictures of the built app on macOS.
set -uo pipefail
mkdir -p look
app=$(ls -d build/macos/Build/Products/Release/*.app)
open "$app"; sleep 12
screencapture -x look/1-start.png
osascript -e 'tell application "System Events" to tell (first process whose frontmost is true) to get {name, position of window 1, size of window 1}' || true
# macOS' question about the local network takes the keyboard.
for p in UserNotificationCenter CoreServicesUIAgent; do osascript -e "tell application \"System Events\" to click button \"Allow\" of window 1 of process \"$p\"" 2>&1 || true; done
# Quick search by its keys, then a PDF in Quick Look.
key() { osascript -e "tell application \"System Events\" to $1" || true; sleep 3; }
key 'key code 49 using option down'; screencapture -x look/2-quick-search.png
key 'keystroke "Lease"'; sleep 2; key 'key code 36'; key 'key code 49'; screencapture -x look/3-pdf.png
pkill -f "$app" || true
