#!/usr/bin/env bash
# Sender install: run this on the computer whose screen you want to extend
# onto the receiver. Run it from inside your graphical session, as your user.
#
#   host/install.sh                install / update
#   host/install.sh --uninstall    undo what this script changed
#
# Options:
#   --name NAME        name of the virtual screen            (default: Sidescreen)
#   --skip-network     do not create the link network profile
#   --skip-service     do not enable/restart Sunshine
#
# Environment:
#   SIDESCREEN_IFACE      link interface          (default: thunderbolt0)
#   SIDESCREEN_ADDR       this machine's address  (default: 10.99.0.2/24)
#   SUNSHINE_CONFIG_DIR   Sunshine config dir     (default: ~/.config/sunshine)
# No pipefail: checks like `cmd | grep -q` end the pipe early, and pipefail would
# turn that into a random failure.
set -eu

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${SIDESCREEN_BIN_DIR:-$HOME/.local/bin}"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/sidescreen"
SUN_DIR="${SUNSHINE_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/sunshine}"
IFACE="${SIDESCREEN_IFACE:-thunderbolt0}"
ADDR="${SIDESCREEN_ADDR:-10.99.0.2/24}"
NM_PROFILE="sidescreen-link"
APP_NAME="Sidescreen"
NAME="Sidescreen"
UNINSTALL=0; SKIP_NET=0; SKIP_SVC=0

while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall) UNINSTALL=1 ;;
    --name) NAME="${2:?--name needs a value}"; shift ;;
    --skip-network) SKIP_NET=1 ;;
    --skip-service) SKIP_SVC=1 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m  %s\n' "$*" >&2; exit 1; }

sunshine_unit() {
  systemctl --user list-unit-files --no-legend 2>/dev/null |
    awk '$1 ~ /[Ss]unshine.*\.service$/ && !found {print $1; found=1}'
}

# --- Sunshine config helpers -------------------------------------------------
conf_set() { # conf_set KEY VALUE — replace or append "KEY = VALUE" in sunshine.conf
  local f="$SUN_DIR/sunshine.conf" key="$1" val="$2"
  touch "$f"
  if grep -qE "^[[:space:]]*$key[[:space:]]*=" "$f"; then
    sed -i -E "s|^[[:space:]]*$key[[:space:]]*=.*|$key = $val|" "$f"
  else
    printf '%s = %s\n' "$key" "$val" >>"$f"
  fi
}
conf_get() { # conf_get KEY — current value, empty if unset
  sed -n -E "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*(.*[^[:space:]])[[:space:]]*$/\\1/p" "$SUN_DIR/sunshine.conf" 2>/dev/null | tail -n1
}
conf_restore() { # conf_restore KEY OURS PREVIOUS — undo conf_set unless the user changed it since
  local f="$SUN_DIR/sunshine.conf"
  [ -f "$f" ] && [ -n "$2" ] && [ "$(conf_get "$1")" = "$2" ] || return 0
  if [ -n "$3" ]; then conf_set "$1" "$3"
  else sed -i -E "/^[[:space:]]*$1[[:space:]]*=/d" "$f"; fi
}

apps_edit() { # apps_edit add|remove — maintain the Sidescreen entry in apps.json
  python3 - "$SUN_DIR/apps.json" "$1" "$APP_NAME" <<'PY'
import json, sys
path, action, name = sys.argv[1:4]
with open(path) as f:
    data = json.load(f)
apps = [a for a in data.get("apps", []) if a.get("name") != name]
if action == "add":
    apps.insert(0, {
        "name": name,
        "image-path": "desktop.png",
        "prep-cmd": [{"do": "sidescreen-display up", "undo": "sidescreen-display down"}],
    })
data["apps"] = apps
env = data.setdefault("env", {})
if ".local/bin" not in env.get("PATH", ""):
    env["PATH"] = "$(PATH):$(HOME)/.local/bin"
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY
}

# --- uninstall ---------------------------------------------------------------
if [ "$UNINSTALL" = 1 ]; then
  "$BIN_DIR/sidescreen-display" down 2>/dev/null || true
  rm -f "$BIN_DIR/sidescreen-display"
  if [ -f "$SUN_DIR/apps.json" ] && command -v python3 >/dev/null 2>&1; then apps_edit remove; fi
  if [ -f "$CONF_DIR/host.conf" ]; then
    # shellcheck disable=SC1091
    . "$CONF_DIR/host.conf"
    conf_restore output_name "${SIDESCREEN_OUTPUT:-}" "${SIDESCREEN_PREV_OUTPUT:-}"
    conf_restore capture "${SIDESCREEN_CAPTURE:-}" "${SIDESCREEN_PREV_CAPTURE:-}"
    rm -f "$CONF_DIR/host.conf"; rmdir "$CONF_DIR" 2>/dev/null || true
  fi
  if [ "$SKIP_NET" = 0 ] && command -v nmcli >/dev/null 2>&1 &&
     nmcli -t -f NAME con show | grep -qx "$NM_PROFILE"; then
    nmcli con delete "$NM_PROFILE" >/dev/null 2>&1 || warn "run: sudo nmcli con delete $NM_PROFILE"
  fi
  if [ "$SKIP_SVC" = 0 ]; then u=$(sunshine_unit); [ -n "$u" ] && systemctl --user try-restart "$u"; fi
  say "sidescreen sender setup removed (Sunshine itself was left installed)."
  exit 0
fi

# --- checks ------------------------------------------------------------------
if ! command -v sunshine >/dev/null 2>&1; then
  . /etc/os-release 2>/dev/null || true
  case "${ID:-} ${ID_LIKE:-}" in
    *arch*) hint="yay -S sunshine-bin   (AUR)" ;;
    *) hint="https://docs.lizardbyte.dev/projects/sunshine → Getting Started (use a native package, not Flatpak)" ;;
  esac
  die "Sunshine is not installed. Install it first: $hint"
fi
command -v python3 >/dev/null 2>&1 || die "python3 is needed to edit Sunshine's apps.json."

chmod +x "$HERE/sidescreen-display"
backend=$(SIDESCREEN_BACKEND="" "$HERE/sidescreen-display" backend)
say "Desktop backend: $backend"

capture=""; output=""
case "$backend" in
  kde)
    command -v krfb-virtualmonitor >/dev/null 2>&1 ||
      die "krfb-virtualmonitor not found — install the 'krfb' package."
    command -v kscreen-doctor >/dev/null 2>&1 ||
      die "kscreen-doctor not found — install 'kscreen' / 'libkscreen'."
    if grep -aq 'kwingrab' "$(readlink -f "$(command -v sunshine)")"; then
      capture="kwin"; output="Virtual-$NAME"
    else
      warn "This Sunshine build has no 'KWin Screencast' capture, which the extended"
      warn "screen needs on Plasma. Update Sunshine; until then only --mirror will work."
    fi ;;
  hyprland|sway)
    capture="wlr"
    warn "$backend support is experimental and untested. After the first run, set"
    warn "'Output name' in Sunshine's web UI to the headless output if the wrong"
    warn "screen is streamed." ;;
  *)
    warn "No virtual-display backend for this desktop (${XDG_CURRENT_DESKTOP:-unknown})."
    warn "Mirroring will work ('sidescreen --mirror'). For an extended screen see"
    warn "'Other desktops' in the README (HDMI dummy plug or a forced connector)." ;;
esac

# --- helper ------------------------------------------------------------------
mkdir -p "$BIN_DIR" "$CONF_DIR" "$SUN_DIR"
# Remember what Sunshine was set to, so --uninstall can put it back. On an
# update, keep the values recorded by the first install.
prev_capture=$(conf_get capture); prev_output=$(conf_get output_name)
if [ -f "$CONF_DIR/host.conf" ]; then
  prev_capture=$(sed -n 's/^SIDESCREEN_PREV_CAPTURE=//p' "$CONF_DIR/host.conf")
  prev_output=$(sed -n 's/^SIDESCREEN_PREV_OUTPUT=//p' "$CONF_DIR/host.conf")
fi
install -m 755 "$HERE/sidescreen-display" "$BIN_DIR/sidescreen-display"
{
  echo "# written by sidescreen host/install.sh"
  echo "SIDESCREEN_NAME=$NAME"
  echo "SIDESCREEN_IFACE=$IFACE"
  echo "SIDESCREEN_CAPTURE=$capture"
  echo "SIDESCREEN_OUTPUT=$output"
  echo "SIDESCREEN_PREV_CAPTURE=$prev_capture"
  echo "SIDESCREEN_PREV_OUTPUT=$prev_output"
  echo "# SIDESCREEN_SCALE=1.5     # first-run scale of the virtual screen"
  echo "# SIDESCREEN_BACKEND=kde   # kde | hyprland | sway"
} >"$CONF_DIR/host.conf"
say "Installed $BIN_DIR/sidescreen-display"

# --- Sunshine ----------------------------------------------------------------
unit=$(sunshine_unit)
if [ ! -f "$SUN_DIR/apps.json" ]; then
  if [ -f /usr/share/sunshine/apps.json ]; then cp /usr/share/sunshine/apps.json "$SUN_DIR/apps.json"
  else printf '{"env":{},"apps":[{"name":"Desktop","image-path":"desktop.png"}]}\n' >"$SUN_DIR/apps.json"; fi
fi
[ -f "$SUN_DIR/apps.json.pre-sidescreen" ] || cp "$SUN_DIR/apps.json" "$SUN_DIR/apps.json.pre-sidescreen"
[ -f "$SUN_DIR/sunshine.conf" ] && [ ! -f "$SUN_DIR/sunshine.conf.pre-sidescreen" ] &&
  cp "$SUN_DIR/sunshine.conf" "$SUN_DIR/sunshine.conf.pre-sidescreen"

if [ "$backend" != "none" ]; then
  apps_edit add
  say "Added the '$APP_NAME' app to Sunshine"
fi
[ -n "$capture" ] && conf_set capture "$capture"
[ -n "$output" ] && conf_set output_name "$output"

if [ "$SKIP_SVC" = 0 ]; then
  if [ -n "$unit" ]; then
    systemctl --user enable "$unit" >/dev/null 2>&1 || true
    systemctl --user restart "$unit"
    say "Sunshine ($unit) enabled and restarted"
  else
    warn "No Sunshine user service found — start Sunshine yourself."
  fi
fi

# --- link network profile ----------------------------------------------------
iface_has_profile() {
  local u
  for u in $(nmcli -t -f UUID con show); do
    [ "$(nmcli -g connection.interface-name con show "$u" 2>/dev/null)" = "$IFACE" ] && return 0
  done
  return 1
}
if [ "$SKIP_NET" = 1 ]; then :
elif ! command -v nmcli >/dev/null 2>&1; then
  warn "NetworkManager not found. Give $IFACE the address $ADDR yourself when the cable is in."
elif nmcli -t -f NAME con show | grep -qx "$NM_PROFILE"; then
  say "Network profile $NM_PROFILE already exists"
elif iface_has_profile; then
  warn "Another network profile is already bound to $IFACE — leaving networking alone."
else
  nm_args=(con add type ethernet ifname "$IFACE" con-name "$NM_PROFILE"
    ipv4.method manual ipv4.addresses "$ADDR" ipv4.never-default yes
    ipv6.method link-local connection.autoconnect yes connection.autoconnect-priority 50)
  if nmcli "${nm_args[@]}" >/dev/null 2>&1; then
    say "Created network profile $NM_PROFILE for $IFACE ($ADDR)"
  else
    warn "Could not create the network profile as this user. Run:"
    warn "  sudo nmcli ${nm_args[*]}"
  fi
fi

# --- closing notes -----------------------------------------------------------
sun_bin="$(readlink -f "$(command -v sunshine)")"
if [ "$capture" != "kwin" ] && command -v getcap >/dev/null 2>&1 &&
   ! getcap "$sun_bin" 2>/dev/null | grep -q cap_sys_admin; then
  warn "For screen capture on Wayland, Sunshine usually needs:"
  warn "  sudo setcap cap_sys_admin+p $sun_bin"
fi
for fw in ufw firewalld; do
  if systemctl is-active -q "$fw" 2>/dev/null; then
    warn "$fw is active — allow Sunshine's ports (TCP 47984-47990, 48010; UDP 47998-48000) on $IFACE."
  fi
done

cat <<EOF

Done. Next:
  1. Open https://localhost:47990 here and set a Sunshine username/password (first time).
  2. On the receiver:  sidescreen pair   (once), then  sidescreen
  3. While it is connected, arrange the new screen in your display settings.
EOF
