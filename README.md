# Sway Laptop Display

Turn an Ethernet-connected laptop into a real second monitor for a **Sway** (wlroots) desktop using a virtual output and **wayvnc**.

The desktop creates a headless Sway output (`HEADLESS-1`, 1366×768) to the right of the primary monitor and serves it over authenticated, TLS-encrypted VNC on a direct Ethernet link. The laptop autostarts a fullscreen TigerVNC viewer pointed at that output. Because the viewer's keyboard and touchpad arrive as Sway virtual input devices, you can work on the laptop screen with its own keyboard and touchpad — and switch the touchpad between the laptop display and the main monitor with a keybind.

```
┌──────────────────────────── Desktop (Sway) ────────────────────────────┐
│  HDMI-A-1 / primary output          HEADLESS-1 / virtual output        │
│  1366×768 at 0,0                    1366×768 at 1366,0                 │
│  workspaces 1–5                     workspaces 6–10                    │
│          │                                  │                          │
│          └──────────── Sway / wlroots ──────┘                          │
│                            │ wayvnc (RA2 + TLS)                        │
└────────────────────────────┼───────────────────────────────────────────┘
                             │ direct Ethernet (192.168.50.1:5900)
┌────────────────────────────┼───────────────────────────────────────────┐
│  Laptop (X11/LXQt)         ▼                                           │
│  TigerVNC fullscreen viewer → shows HEADLESS-1                         │
│  laptop keyboard + touchpad → virtual keyboard/pointer in Sway         │
└────────────────────────────────────────────────────────────────────────┘
```

## Features

- Virtual Sway output created and positioned automatically; no dummy HDMI plug or second GPU required.
- Authenticated wayvnc using TigerVNC's `RA2_256`/`RA2` security and a locally generated TLS certificate/keys.
- Laptop viewer reconnects automatically and waits for the desktop VNC server at boot.
- Fullscreen-lock workaround for Openbox/LXQt (uses EWMH fullscreen if the viewer starts maximized).
- Laptop touchpad/pointer can be toggled between the laptop display and the main monitor at runtime (`Super+Shift+p` by default).
- Credentials and keys are never stored in this repository; installers generate or prompt for them locally.

## Requirements

**Desktop**

- Arch Linux (or similar) with Sway / wlroots supporting `swaymsg create_output` and virtual pointers.
- `wayvnc`, `openssl`, `python`, `sway` (`swaymsg`), `systemd` user services.
- A spare Ethernet interface (or VLAN) cabled directly to the laptop, statically addressed.

**Laptop**

- X11 desktop session (this setup was built for LXQt/Openbox, but any X11 autostart session works) — or adapt the viewer to run on Wayland/Xwayland.
- `tigervnc`, `xdotool`, `xorg-xprop`.

**Network**

The scripts default to a direct link between:

| Host    | Address         |
|---------|-----------------|
| Desktop | `192.168.50.1`  |
| Laptop  | `192.168.50.40` |

No DHCP or gateway is required on this link. Either assign a static address manually, for example:

```sh
# desktop
sudo ip addr add 192.168.50.1/24 dev enp2s0
sudo ip link set enp2s0 up

# laptop
sudo ip addr add 192.168.50.40/24 dev eth0
sudo ip link set eth0 up
```

or configure the same static IPv4 `/24` in NetworkManager/systemd-networkd. If you use different addresses, pass `DESKTOP_IP=...` to both installers, and set `MAIN_OUTPUT` / adjust the Sway snippet as described below.

## Installation

### 1. Desktop

Clone the repo on the desktop and run the installer as your normal desktop user (not root):

```sh
git clone https://github.com/Miz8686/sway-laptop-display.git
cd sway-laptop-display
./install-desktop.sh
```

The installer:

- installs `~/.config/sway/scripts/laptop-display.sh` and `laptop-pointer.sh`
- installs `~/.config/systemd/user/laptop-display.service`
- writes `~/.config/wayvnc/config` (mode 0600) and generates TLS/RSA keys if absent
- generates a random VNC password (or uses `VNC_PASSWORD=...`) and prints it once
- writes `~/.config/sway/laptop-display.conf` and appends an `include` line to `~/.config/sway/config` if it exists

Environment overrides for the desktop installer:

| Variable | Default | Meaning |
|----------|---------|---------|
| `DESKTOP_IP` | `192.168.50.1` | Address wayvnc binds to |
| `VNC_PORT` | `5900` | TCP port |
| `VNC_USERNAME` | current user | wayvnc username |
| `VNC_PASSWORD` | generated | wayvnc password |
| `MAIN_OUTPUT` | auto-detected / `HDMI-A-1` | primary Sway output name |
| `XKB_LAYOUT` | `us` | wayvnc keyboard layout |

Reload Sway to load the new snippet and start the service:

```sh
swaymsg reload
```

> **Sway config notes**
> - Include the generated snippet **after** `set $mod Mod4` (or whatever modifier you use) so `$mod+Shift+p` resolves.
> - The snippet maps workspaces 1–5 to the primary output and 6–10 to `HEADLESS-1`. If your primary monitor is not 1366 px wide, change `position 1366 0` to your primary width so the laptop sits to its right.
> - Inspect the generated file at any time: `~/.config/sway/laptop-display.conf`.

### 2. Laptop

Clone the repo on the laptop and run:

```sh
git clone https://github.com/Miz8686/sway-laptop-display.git
cd sway-laptop-display
./laptop/setup-laptop.sh
```

It installs the required packages on Arch, prompts for the desktop VNC username and the password printed by the desktop installer, and writes:

- `~/.config/tigervnc/laptop-viewer.sh` (fullscreen viewer loop)
- `~/.config/tigervnc/vnc-password` (mode 0600)
- `~/.config/autostart/laptop-display.desktop`

You can also pass values non-interactively:

```sh
DESKTOP_IP=192.168.50.1 VNC_USERNAME=miz VNC_PASSWORD='...' ./laptop/setup-laptop.sh
```

Start it immediately with `~/.config/tigervnc/laptop-viewer.sh` or log out and back in — the viewer autostarts and keeps retrying until the desktop is reachable.

## Usage

- Move the pointer from the main monitor into the laptop by crossing the right edge (standard Sway multi-output behaviour).
- **BSPWM/Sway window movement:** workspaces 6–10 are normal Sway workspaces; move windows there with your usual `move container to workspace N` bindings.
- **Touchpad toggle:** `Super+Shift+p` runs `laptop-pointer.sh` and remaps the wayvnc virtual pointer between `HEADLESS-1` and the main output, so the laptop touchpad can drive either screen.
- **Verification:**

```sh
# desktop
systemctl --user status laptop-display.service
ss -ltnp | grep ':5900'
swaymsg -t get_outputs
swaymsg -t get_inputs | grep -A2 wlr_virtual_pointer
```

## Troubleshooting

### Laptop shows nothing / viewer keeps retrying

Check the desktop service and listener first:

```sh
systemctl --user status laptop-display.service
journalctl --user -u laptop-display.service -b --no-pager
ss -ltnp | grep ':5900'
```

Common causes:

- **`wayvnc: error while loading shared libraries: libx265.so.217: cannot open shared object file`** (or a similar soname error): a partial system upgrade left a library out of sync. On Arch, run a full `sudo pacman -Syu` and restart the service. Avoid partial upgrades (`pacman -Sy <pkg>` without `-u`).
- **Port not listening on `192.168.50.1`**: the desktop's Ethernet interface is down or has a different address. Check `ip -br addr` and the `address=` line in `~/.config/wayvnc/config`.
- **Viewer not starting fullscreen**: the script handles Openbox/LXQt by forcing EWMH fullscreen via TigerVNC's `Ctrl+Alt+Return` shortcut. On other window managers, ensure the viewer is allowed to fullscreen or adjust the `xdotool`/`xprop` block in `laptop-viewer.sh`.
- **Password mismatch**: re-run the desktop installer with `VNC_PASSWORD=...` (or copy the password from `~/.config/wayvnc/config`) and re-run `laptop/setup-laptop.sh` with the same password.

### Wrong output name / no `HEADLESS-1`

Some compositors name virtual outputs differently. Check `swaymsg -t get_outputs` after starting the service; the scripts default to `HEADLESS-1` and can be overridden with `LAPTOP_OUTPUT=...` in the service environment or the script.

## Files

| Path | Purpose |
|------|---------|
| `install-desktop.sh` | Desktop-side installer (user files, wayvnc config/keys, Sway snippet) |
| `desktop/laptop-display.sh` | Creates/configures `HEADLESS-1`, ensures a laptop workspace exists, runs `wayvnc` |
| `desktop/laptop-pointer.sh` | Toggles the wayvnc virtual pointer between laptop display and main output |
| `desktop/laptop-display.service` | systemd user unit running `laptop-display.sh` |
| `desktop/wayvnc.config` | wayvnc config template (credentials filled at install time) |
| `sway/laptop-display.conf` | Sway include snippet (outputs, workspace policy, pointer mapping, keybind) |
| `laptop/laptop-viewer.sh` | Fullscreen TigerVNC viewer loop for the laptop |
| `laptop/laptop-display.desktop` | XDG autostart entry for the laptop viewer |
| `laptop/setup-laptop.sh` | Laptop-side installer (packages, credentials, autostart) |

## Security notes

- VNC credentials live only in local mode-0600 files: `~/.config/wayvnc/config` on the desktop and `~/.config/tigervnc/vnc-password` on the laptop. This repository contains only placeholders.
- wayvnc uses RA2 authentication over TLS, with keys generated locally by `install-desktop.sh`; keys are git-ignored.
- Keep wayvnc bound to the direct laptop link address (`192.168.50.1`), and do not expose port 5900 to untrusted networks.

## Uninstall

```sh
# desktop
rm -f ~/.config/sway/scripts/laptop-display.sh \
      ~/.config/sway/scripts/laptop-pointer.sh \
      ~/.config/systemd/user/laptop-display.service \
      ~/.config/sway/laptop-display.conf
rm -rf ~/.config/wayvnc
systemctl --user daemon-reload
# then remove the `include .../laptop-display.conf` line from ~/.config/sway/config
# (and the workspace/input lines if you want to drop the layout policy too)

# laptop
rm -f ~/.config/tigervnc/laptop-viewer.sh \
      ~/.config/tigervnc/vnc-password \
      ~/.config/autostart/laptop-display.desktop
```
