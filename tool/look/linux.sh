#!/usr/bin/env bash
# Pictures of the built app under a real window manager with see-through windows. Also drags the
# window by its bar, maximizes it with a double click and closes it with its own button.
set -uo pipefail
mkdir -p look
xsetroot -solid "#3a6ea5" 2>/dev/null || true
convert -size 1440x900 gradient:"#4a7fb0"-"#c98f5a" /tmp/wall.png
xfwm4 --compositor=on & sleep 2
display -window root /tmp/wall.png 2>/dev/null || true
app=$(ls build/linux/*/release/bundle/fluidtransfer)
"$app" > look/app.log 2>&1 & pid=$!
for _ in $(seq 40); do id=$(xdotool search --onlyvisible --name '^FluidFiles$' | tail -1); [[ -n "$id" ]] && break; sleep .5; done
sleep 4
shot() { import -window root "look/$1.png"; }
where() { xdotool getwindowgeometry --shell "$id" | tr '\n' ' '; }
shot 1-start
eval "$(where)"; echo "start: $(where)"
before="$X,$Y"
x=$((X + WIDTH / 2 - 100)) y=$((Y + 40))
xdotool mousemove $x $y sleep .3 mousedown 1 sleep .2
for i in 1 2 3 4 5 6; do xdotool mousemove $((x + i * 8)) $((y + i * 6)) sleep .05; done
xdotool mouseup 1; sleep 1
eval "$(where)"; echo "moved: $(where)"
[[ "$before" != "$X,$Y" ]] || { echo "::error::dragging the bar didn't move the window"; fail=1; }
shot 2-moved
w=$WIDTH
xdotool mousemove $((X + WIDTH / 2 - 100)) $((Y + 40)) sleep .3 click 1 sleep .1 click 1; sleep 2
eval "$(where)"; echo "maximized: $(where)"
(( WIDTH > w )) || { echo "::error::a double click didn't maximize the window"; fail=1; }
shot 3-maximized
xdotool mousemove $((X + WIDTH / 2 - 100)) $((Y + 40)) sleep .3 click 1 sleep .1 click 1; sleep 2
shot 4-restored
eval "$(where)"
# The window's place is the app's own; with the shadow its corner is a little further in.
xdotool mousemove $((X + 40)) $((Y + 40)); sleep 1; shot 5-buttons
kill $pid 2>/dev/null; sleep 1
exit "${fail:-0}"
