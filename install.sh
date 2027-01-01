#!/usr/bin/env bash
# Receiver install: run this on the machine that will act as the display.
# Installs for the current user only; no root needed.
#
#   ./install.sh               install
#   ./install.sh --uninstall   remove everything this script created
#
# Environment:
#   SIDESCREEN_IFACE   link interface to configure   (default: thunderbolt0)
#   SIDESCREEN_ADDR    this machine's link address   (default: 10.99.0.1/24)
# No pipefail: checks like `cmd | grep -q` end the pipe early, and pipefail would
# turn that into a random failure.
set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/sidescreen"
BIN_DIR="$HOME/.local/bin"
APP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
IFACE="${SIDESCREEN_IFACE:-thunderbolt0}"
ADDR="${SIDESCREEN_ADDR:-10.99.0.1/24}"
NM_PROFILE="sidescreen-link"

MOONLIGHT_VERSION="6.2.0"
MOONLIGHT_SHA256="787b0dcbd42ae90620e76fb8d77d7c441ba6473a91c2d7fc3a0fc2466f992437"
MOONLIGHT_URL="https://github.com/moonlight-stream/moonlight-qt/releases/download/v${MOONLIGHT_VERSION}/Moonlight-${MOONLIGHT_VERSION}-x86_64.AppImage"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }

if [ "${1:-}" = "--uninstall" ]; then
  rm -f "$BIN_DIR/sidescreen" "$APP_DIR/sidescreen.desktop"
  rm -rf "$DATA_DIR"
  if command -v nmcli >/dev/null 2>&1 && nmcli -t -f NAME con show | grep -qx "$NM_PROFILE"; then
    nmcli con delete "$NM_PROFILE" >/dev/null
  fi
  say "sidescreen removed."
  exit 0
fi

mkdir -p "$DATA_DIR" "$BIN_DIR" "$APP_DIR"

# --- Moonlight ---------------------------------------------------------------
have_moonlight() {
  command -v moonlight-qt >/dev/null 2>&1 || command -v moonlight >/dev/null 2>&1 ||
    [ -x "$DATA_DIR/Moonlight.AppImage" ] ||
    { command -v flatpak >/dev/null 2>&1 && flatpak info com.moonlight_stream.Moonlight >/dev/null 2>&1; }
}
if have_moonlight; then
  say "Moonlight already available"
elif [ "$(uname -m)" = "x86_64" ]; then
  say "Downloading Moonlight $MOONLIGHT_VERSION (AppImage)…"
  tmp="$DATA_DIR/Moonlight.AppImage.part"
  curl -fL --progress-bar -o "$tmp" "$MOONLIGHT_URL"
  echo "$MOONLIGHT_SHA256  $tmp" | sha256sum -c --quiet - ||
    { rm -f "$tmp"; echo "Moonlight download failed its checksum" >&2; exit 1; }
  chmod +x "$tmp"; mv "$tmp" "$DATA_DIR/Moonlight.AppImage"
else
  warn "No Moonlight AppImage for $(uname -m). Install moonlight-qt from your distro or Flatpak:"
  warn "  flatpak install flathub com.moonlight_stream.Moonlight"
fi

# --- link network profile ----------------------------------------------------
iface_has_profile() { # is some existing profile already pinned to $IFACE?
  local u
  for u in $(nmcli -t -f UUID con show); do
    [ "$(nmcli -g connection.interface-name con show "$u" 2>/dev/null)" = "$IFACE" ] && return 0
  done
  return 1
}
# "shared" gives this machine a fixed address and hands one out by DHCP, so a
# sender that was not set up with host/install.sh still gets connectivity.
if ! command -v nmcli >/dev/null 2>&1; then
  warn "NetworkManager not found. Give $IFACE the address $ADDR yourself when the cable is in."
elif nmcli -t -f NAME con show | grep -qx "$NM_PROFILE"; then
  say "Network profile $NM_PROFILE already exists"
elif iface_has_profile; then
  warn "Another network profile is already bound to $IFACE — leaving networking alone."
else
  say "Creating network profile $NM_PROFILE for $IFACE ($ADDR)"
  nmcli con add type ethernet ifname "$IFACE" con-name "$NM_PROFILE" \
    ipv4.method shared ipv4.addresses "$ADDR" ipv6.method link-local \
    connection.autoconnect yes connection.autoconnect-priority 50 >/dev/null ||
    warn "Could not create the profile (try: sudo $0, or create it by hand)."
fi

# --- command and launcher ----------------------------------------------------
chmod +x "$HERE/sidescreen"
ln -sf "$HERE/sidescreen" "$BIN_DIR/sidescreen"
cat >"$APP_DIR/sidescreen.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Sidescreen
Comment=Use this machine as a display for another computer
Exec=$BIN_DIR/sidescreen
Icon=video-display
Terminal=true
Categories=Utility;
EOF

say "Installed."
case ":$PATH:" in *":$BIN_DIR:"*) ;; *) warn "$BIN_DIR is not on your PATH — add it to use the 'sidescreen' command." ;; esac
cat <<EOF

Next:
  1. On the other computer (the sender), run host/install.sh from this project.
  2. Connect the two machines (Thunderbolt/USB4 cable, or any network).
  3. Here:  sidescreen pair     (once)
            sidescreen          (every time)
EOF
