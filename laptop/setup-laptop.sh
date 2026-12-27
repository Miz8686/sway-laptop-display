#!/bin/sh
# Laptop-side setup: install the fullscreen TigerVNC viewer and autostart entry
# that connects to the desktop's virtual output (HEADLESS-1 via wayvnc).
#
# Run as your laptop user from this repository:
#   ./laptop/setup-laptop.sh
#
# Optional environment variables:
#   DESKTOP_IP=192.168.50.1   desktop's address on the direct Ethernet link
#   VNC_PORT=5900             wayvnc port
#   VNC_USERNAME=...          wayvnc username (prompted if omitted)
#   VNC_PASSWORD=...          wayvnc password (prompted if omitted)
set -eu

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

case "$(id -u)" in
    0) SUDO="" ;;
    *) SUDO="sudo" ;;
esac

if command -v pacman >/dev/null 2>&1; then
    $SUDO pacman -S --needed --noconfirm tigervnc xdotool xorg-xprop
else
    echo "Non-Arch system: make sure tigervnc, xdotool and xorg-xprop are installed." >&2
fi

DESKTOP_IP="${DESKTOP_IP:-192.168.50.1}"
VNC_PORT="${VNC_PORT:-5900}"

if [ -z "${VNC_USERNAME:-}" ] && [ -t 0 ]; then
    printf 'Desktop VNC username: ' >&2
    IFS= read -r VNC_USERNAME
fi
if [ -z "${VNC_USERNAME:-}" ]; then
    echo "A VNC username is required (set VNC_USERNAME or run interactively)." >&2
    exit 1
fi

if [ -z "${VNC_PASSWORD:-}" ] && [ -t 0 ]; then
    printf 'Desktop VNC password: ' >&2
    stty -echo 2>/dev/null || true
    IFS= read -r VNC_PASSWORD
    stty echo 2>/dev/null || true
    printf '\n' >&2
fi
if [ -z "${VNC_PASSWORD:-}" ]; then
    echo "A VNC password is required (set VNC_PASSWORD or run interactively)." >&2
    exit 1
fi

sed_escape() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }

install -d "$HOME/.config/autostart" "$HOME/.config/tigervnc"
umask 077
printf '%s' "$VNC_PASSWORD" > "$HOME/.config/tigervnc/vnc-password"
chmod 0600 "$HOME/.config/tigervnc/vnc-password"
umask 022

sed \
    -e "s|@VNC_HOST@|$(sed_escape "$DESKTOP_IP")|g" \
    -e "s|@VNC_PORT@|$(sed_escape "$VNC_PORT")|g" \
    -e "s|@VNC_USERNAME@|$(sed_escape "$VNC_USERNAME")|g" \
    "$REPO_DIR/laptop-viewer.sh" > "$HOME/.config/tigervnc/laptop-viewer.sh"
chmod 0755 "$HOME/.config/tigervnc/laptop-viewer.sh"

sed "s|@HOME@|$(sed_escape "$HOME")|g" \
    "$REPO_DIR/laptop-display.desktop" \
    > "$HOME/.config/autostart/laptop-display.desktop"
chmod 0644 "$HOME/.config/autostart/laptop-display.desktop"

echo
echo "Laptop side installed (viewer -> $DESKTOP_IP:$VNC_PORT)."
echo "Start it now with:"
echo "  $HOME/.config/tigervnc/laptop-viewer.sh &"
echo "It will also autostart on next desktop login."
