#!/bin/sh
# Fullscreen TigerVNC viewer for the desktop secondary display (HEADLESS-1 via wayvnc).
# Runs from autostart; waits until the desktop VNC server is reachable.
# -RemoteResize=0 keeps the remote output at its configured 1366x768
# (otherwise TigerVNC resizes it to the local viewer window size on connect).
#
# setup-laptop.sh fills in the desktop address/username and writes the
# password to ~/.config/tigervnc/vnc-password (mode 0600).
VNC_HOST="${VNC_HOST:-@VNC_HOST@}"
VNC_PORT="${VNC_PORT:-@VNC_PORT@}"
VNC_USERNAME="${VNC_USERNAME:-@VNC_USERNAME@}"
if [ -z "${VNC_PASSWORD:-}" ] && [ -r "$HOME/.config/tigervnc/vnc-password" ]; then
  VNC_PASSWORD="$(cat "$HOME/.config/tigervnc/vnc-password")"
fi

while true; do
  if timeout 1 bash -c "</dev/tcp/$VNC_HOST/$VNC_PORT" 2>/dev/null; then
    VNC_USERNAME="$VNC_USERNAME" VNC_PASSWORD="$VNC_PASSWORD" \
      vncviewer -FullScreen -FullScreenMode=Current -FullscreenSystemKeys=1 \
        -Shared=1 -ReconnectOnError=0 -AlertOnFatalError=0 \
        -RemoteResize=0 -SecurityTypes=RA2_256,RA2 \
        "$VNC_HOST:$VNC_PORT" &
    vpid=$!

    # On some boots Openbox maps the viewer maximized instead of fullscreen,
    # leaving the LXQt panel/titlebar visible. Force EWMH fullscreen (via
    # TigerVNC's Ctrl+Alt+Return shortcut) if it did not stick on its own.
    wid=""
    for _ in $(seq 1 40); do
      wid="$(xdotool search --onlyvisible --class vncviewer 2>/dev/null | head -1 || true)"
      [ -n "$wid" ] && break
      sleep 0.25
    done
    if [ -n "$wid" ]; then
      sleep 0.5
      case "$(xprop -id "$wid" _NET_WM_STATE 2>/dev/null || true)" in
        *FULLSCREEN*) ;;
        *) xdotool windowactivate "$wid" key ctrl+alt+Return 2>/dev/null || true ;;
      esac
    fi
    wait "$vpid"
  fi
  sleep 2
done
