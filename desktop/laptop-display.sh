#!/bin/bash
# Secondary monitor on an Ethernet-connected laptop (Sway + wayvnc).
#
# 1. Ensures the virtual Sway output HEADLESS-1 exists (1366x768, right of the main output).
# 2. Serves that output over VNC with wayvnc on the direct Ethernet address.
# The laptop's autostart runs a fullscreen TigerVNC viewer pointed at this port;
# its keyboard and touchpad become virtual input devices in Sway.
set -u

OUTPUT="${LAPTOP_OUTPUT:-HEADLESS-1}"
MODE="${LAPTOP_MODE:-1366x768}"
POS_X="${LAPTOP_X:-1366}"
POS_Y="${LAPTOP_Y:-0}"
WS_MIN="${LAPTOP_WS_MIN:-6}"
WS_MAX="${LAPTOP_WS_MAX:-10}"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"
if [ -z "${SWAYSOCK:-}" ]; then
    SWAYSOCK="$(ls "$XDG_RUNTIME_DIR"/sway-ipc.*.sock 2>/dev/null | head -1 || true)"
    export SWAYSOCK
fi

# Wait until Sway IPC is reachable (service is started from Sway's autostart).
for _ in $(seq 1 60); do
    swaymsg -t get_outputs >/dev/null 2>&1 && break
    sleep 0.25
done

has_output() {
    swaymsg -t get_outputs 2>/dev/null | grep -q "\"name\": \"$OUTPUT\""
}

if ! has_output; then
    swaymsg create_output >/dev/null 2>&1 || true
fi

for _ in $(seq 1 50); do
    has_output && break
    sleep 0.1
done

swaymsg output "$OUTPUT" mode "$MODE" >/dev/null 2>&1 || true
swaymsg output "$OUTPUT" position "$POS_X" "$POS_Y" >/dev/null 2>&1 || true

# Optional wallpaper: set it when the file exists; otherwise leave Sway's output bg rule alone.
WALLPAPER="${LAPTOP_WALLPAPER:-$HOME/Pictures/wallpapers/moonlit-ember-3840x2160.jpg}"
if [ -f "$WALLPAPER" ]; then
    swaymsg output "$OUTPUT" bg "$WALLPAPER" fill >/dev/null 2>&1 || true
fi

# The laptop should always show one of its workspaces. Sway normally auto-creates
# a workspace when HEADLESS-1 appears because of the workspace output policy in
# the Sway config; this fallback covers late output creation and service restarts.
has_laptop_workspace() {
    swaymsg -t get_workspaces 2>/dev/null |
        OUTPUT="$OUTPUT" WS_MIN="$WS_MIN" WS_MAX="$WS_MAX" python3 -c '
import json, os, sys
try:
    wss = json.load(sys.stdin)
except Exception:
    sys.exit(1)
output = os.environ["OUTPUT"]
ws_min = int(os.environ["WS_MIN"])
ws_max = int(os.environ["WS_MAX"])
for ws in wss:
    num = ws.get("num") or 0
    if (ws.get("output") == output and ws_min <= num <= ws_max
            and ws.get("visible")):
        sys.exit(0)
sys.exit(1)
'
}
if ! has_laptop_workspace; then
    current_ws="$(swaymsg -t get_workspaces 2>/dev/null | python3 -c '
import json, sys
try:
    for ws in json.load(sys.stdin):
        if ws.get("focused"):
            print(ws.get("name", ""))
            break
except Exception:
    pass
')"
    swaymsg "workspace $WS_MIN" >/dev/null 2>&1 || true
    if [ -n "$current_ws" ] && [ "$current_ws" != "$WS_MIN" ]; then
        swaymsg "workspace $current_ws" >/dev/null 2>&1 || true
    fi
fi

# A fresh wayvnc instance creates a new virtual pointer with the default
# output mapping from the Sway config; drop any stale toggle state.
rm -f "$XDG_RUNTIME_DIR/laptop-pointer-target"

# wayvnc reads auth/keys/address from ~/.config/wayvnc/config.
# -r renders the cursor into the stream so the remote pointer is visible.
# -f 60 keeps touchpad motion smooth (static screens stay nearly idle).
exec wayvnc -o "$OUTPUT" -r -f 60 -n "Laptop Display"
