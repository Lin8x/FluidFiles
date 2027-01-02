#!/usr/bin/env bash
# Pictures of the built app under a real window manager with see-through windows. Also moves the
# window by its bar, maximizes it with a double click and tries its own buttons.
set -uo pipefail
mkdir -p look
convert -size 1440x900 gradient:"#4a7fb0"-"#c98f5a" /tmp/wall.png
display -window root /tmp/wall.png 2>/dev/null || true
xfwm4 --compositor=on & sleep 2
app=$(ls build/linux/*/release/bundle/fluidtransfer)
"$app" > look/app.log 2>&1 &
for _ in $(seq 40); do id=$(xdotool search --onlyvisible --name '^FluidFiles$' | tail -1); [[ -n "$id" ]] && break; sleep .5; done
sleep 4
exec > >(tee look/steps.log) 2>&1
# The window without the shadow GTK draws around it.
where() {
  eval "$(xdotool getwindowgeometry --shell "$id")"
  IFS=', ' read -r l r t b < <(xprop -id "$id" _GTK_FRAME_EXTENTS | sed -n 's/.*= //p') || true
  X=$((X + ${l:-0})) Y=$((Y + ${t:-0})) WIDTH=$((WIDTH - ${l:-0} - ${r:-0})) HEIGHT=$((HEIGHT - ${t:-0} - ${b:-0}))
}
shot() { import -window root "look/$1.png"; where; echo "$1: $X,$Y ${WIDTH}x$HEIGHT"; }
bar() { where; bx=$((X + WIDTH / 2 - 100)) by=$((Y + ${1:-30})); }
twice() { bar; xdotool mousemove $bx $by sleep .3 click 1 sleep .08 click 1; sleep 2; }
fail=0; bad() { echo "::error::$1"; fail=1; }
shot 1-start; w0=$WIDTH
twice; shot 2-maximized; (( WIDTH > w0 )) || bad "a double click didn't maximize the window"
twice; shot 3-restored; (( WIDTH == w0 )) || bad "a second double click didn't give the size back"
bar; x0=$X
xdotool mousemove $bx $by sleep .3 mousedown 1 sleep .2
for i in 1 2 3 4 5 6; do xdotool mousemove $((bx + i * 8)) $((by + i * 6)) sleep .05; done
xdotool mouseup 1; sleep 1
shot 4-moved; (( X > x0 )) || bad "dragging the bar didn't move the window"
twice; shot 5-maximized-after-move; (( WIDTH > w0 )) || bad "after moving, a double click doesn't arrive"
twice
where; xdotool mousemove $((X + 52)) $((Y + 30)); sleep 1; shot 6-buttons
xdotool click 1; sleep 2; import -window root look/7-minimized.png
xdotool search --onlyvisible --name '^FluidFiles$' | grep -q "$id" && bad "the minimize button doesn't minimize"
xdotool windowmap "$id" windowactivate "$id"; sleep 2; where
xdotool mousemove $((X + 29)) $((Y + 30)) sleep .3 click 1; sleep 3
pgrep -f "$app" > /dev/null && bad "the close button doesn't close"
pkill -f "$app"; sleep 1
# A PDF in Quick Look, and quick search by its keys and by a second start.
"$app" "$HOME/Documents/Lease agreement.pdf" >> look/app.log 2>&1 &
sleep 8; id=$(xdotool search --onlyvisible --name '^FluidFiles$' | tail -1)
shot 8-pdf-folder; xdotool key space; sleep 4; shot 9-pdf; xdotool key Escape; sleep 1
timeout 10 "$app" --quick-search >> look/app.log 2>&1 || bad "a second start doesn't hand over quick search"
sleep 2; shot 10-quick-search; pkill -f "$app"; sleep 1
# xfwm4 keeps Alt+Space for its own menu, so the keys are tried without it.
pkill xfwm4; sleep 1
"$app" >> look/app.log 2>&1 &
sleep 8; id=$(xdotool search --onlyvisible --name '^FluidFiles$' | tail -1)
before=$(import -window root rgb:- | md5sum); xdotool key alt+space; sleep 2
xdotool type --delay 80 '12*49'; sleep 1; shot 11-quick-search-keys
[[ "$(import -window root rgb:- | md5sum)" != "$before" ]] || bad "Alt+Space doesn't open quick search"
pkill -f "$app"
exit $fail
