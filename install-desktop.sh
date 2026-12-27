#!/bin/sh
# Desktop-side installer: Sway virtual output HEADLESS-1 + authenticated wayvnc
# over a direct Ethernet link to the laptop.
#
# Run as the desktop user (NOT root), from the root of this repository:
#   ./install-desktop.sh
#
# Optional environment variables:
#   DESKTOP_IP=192.168.50.1   address wayvnc binds to on the direct link
#   VNC_PORT=5900             TCP port for wayvnc / the laptop viewer
#   VNC_USERNAME=$USER        wayvnc username (defaults to the current user)
#   VNC_PASSWORD=...          wayvnc password (generated if omitted)
#   MAIN_OUTPUT=HDMI-A-1      primary Sway output name (auto-detected if possible)
#   XKB_LAYOUT=us             wayvnc keyboard layout
set -eu

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ "$(id -u)" -eq 0 ]; then
    echo "Run this as your desktop user (not root/sudo); it installs into \$HOME." >&2
    exit 1
fi

missing=""
for cmd in wayvnc swaymsg python3 openssl; do
    command -v "$cmd" >/dev/null 2>&1 || missing="$missing $cmd"
done
if [ -n "$missing" ]; then
    echo "Missing required commands:$missing" >&2
    echo "On Arch Linux: sudo pacman -S --needed wayvnc openssl python" >&2
    exit 1
fi

DESKTOP_IP="${DESKTOP_IP:-192.168.50.1}"
VNC_PORT="${VNC_PORT:-5900}"
VNC_USERNAME="${VNC_USERNAME:-$(id -un)}"
XKB_LAYOUT="${XKB_LAYOUT:-us}"

if [ -z "${VNC_PASSWORD:-}" ]; then
    VNC_PASSWORD="$(openssl rand -base64 32 | tr -dc 'A-Za-z0-9' | cut -c1-16)"
    VNC_GENERATED=1
else
    VNC_GENERATED=0
fi

# Auto-detect the primary Sway output when possible (fallback: HDMI-A-1).
main_output="${MAIN_OUTPUT:-}"
if [ -z "$main_output" ] && command -v swaymsg >/dev/null 2>&1; then
    main_output="$(swaymsg -t get_outputs 2>/dev/null | python3 -c '
import json, sys
try:
    outputs = json.load(sys.stdin)
except Exception:
    sys.exit(0)
for out in outputs:
    name = out.get("name")
    if out.get("active") and name and name != "HEADLESS-1":
        print(name)
        break
' 2>/dev/null || true)"
fi
[ -n "$main_output" ] || main_output="HDMI-A-1"
case "$main_output" in
    *[!A-Za-z0-9._-]*) echo "Invalid MAIN_OUTPUT: $main_output" >&2; exit 1 ;;
esac

sed_escape() { printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'; }

# --- scripts + systemd user unit ------------------------------------------
mkdir -p "$HOME/.config/sway/scripts" "$HOME/.config/systemd/user" "$HOME/.config/wayvnc"
install -m 0755 "$REPO_DIR/desktop/laptop-display.sh" "$HOME/.config/sway/scripts/laptop-display.sh"
install -m 0755 "$REPO_DIR/desktop/laptop-pointer.sh" "$HOME/.config/sway/scripts/laptop-pointer.sh"
install -m 0644 "$REPO_DIR/desktop/laptop-display.service" \
    "$HOME/.config/systemd/user/laptop-display.service"

# --- wayvnc config with generated credentials ------------------------------
OLD_UMASK="$(umask)"
umask 077
sed \
    -e "s|@DESKTOP_IP@|$(sed_escape "$DESKTOP_IP")|g" \
    -e "s|@VNC_PORT@|$(sed_escape "$VNC_PORT")|g" \
    -e "s|@VNC_USERNAME@|$(sed_escape "$VNC_USERNAME")|g" \
    -e "s|@VNC_PASSWORD@|$(sed_escape "$VNC_PASSWORD")|g" \
    -e "s|@HOME@|$(sed_escape "$HOME")|g" \
    -e "s|@XKB_LAYOUT@|$(sed_escape "$XKB_LAYOUT")|g" \
    "$REPO_DIR/desktop/wayvnc.config" > "$HOME/.config/wayvnc/config"
chmod 0600 "$HOME/.config/wayvnc/config"

# wayvnc needs a TLS cert/key plus an RSA key in traditional PKCS#1 format.
if [ ! -s "$HOME/.config/wayvnc/tls_key.pem" ]; then
    openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 \
        -out "$HOME/.config/wayvnc/tls_key.pem" 2>/dev/null
    openssl req -new -x509 -key "$HOME/.config/wayvnc/tls_key.pem" \
        -out "$HOME/.config/wayvnc/tls_cert.pem" -days 3650 \
        -subj "/CN=$(uname -n)" 2>/dev/null
    openssl genrsa -traditional -out "$HOME/.config/wayvnc/rsa_key.pem" 2048 2>/dev/null
fi
chmod 0600 "$HOME/.config/wayvnc/tls_key.pem" \
    "$HOME/.config/wayvnc/tls_cert.pem" "$HOME/.config/wayvnc/rsa_key.pem"
umask "$OLD_UMASK"

# --- Sway snippet -----------------------------------------------------------
sed \
    -e "s|@MAIN_OUTPUT@|$(sed_escape "$main_output")|g" \
    -e "s|@UID@|$(id -u)|g" \
    "$REPO_DIR/sway/laptop-display.conf" > "$HOME/.config/sway/laptop-display.conf"
chmod 0644 "$HOME/.config/sway/laptop-display.conf"

sway_cfg="$HOME/.config/sway/config"
if [ -f "$sway_cfg" ]; then
    if ! grep -q 'laptop-display\.conf' "$sway_cfg"; then
        printf '\n# Secondary laptop display (wayvnc)\ninclude %s\n' \
            "$HOME/.config/sway/laptop-display.conf" >> "$sway_cfg"
        echo "Added include to $sway_cfg"
    fi
else
    echo "Note: $sway_cfg not found. Add this line to your Sway config:"
    echo "  include $HOME/.config/sway/laptop-display.conf"
fi

if [ -n "${XDG_RUNTIME_DIR:-}" ] && command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload 2>/dev/null || true
fi

echo
echo "Desktop side installed."
echo "  Primary output : $main_output"
echo "  Laptop output  : HEADLESS-1 (1366x768, position 1366,0)"
echo "  wayvnc bind    : $DESKTOP_IP:$VNC_PORT (user: $VNC_USERNAME)"
if [ "$VNC_GENERATED" -eq 1 ]; then
    echo "  VNC password   : $VNC_PASSWORD  (generated; use the same one on the laptop)"
else
    echo "  VNC password   : (the value supplied in VNC_PASSWORD)"
fi
echo
echo "Next: reload Sway to load the snippet:"
echo "  swaymsg reload"
echo "The snippet starts laptop-display.service. Verify with:"
echo "  systemctl --user status laptop-display.service"
echo "  ss -ltnp | grep ':${VNC_PORT}'"
