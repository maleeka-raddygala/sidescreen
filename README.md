# sidescreen

Use a spare Linux laptop as a second monitor for another Linux computer, over a
Thunderbolt/USB4 cable or any network.

```
 sender (your main computer)                    receiver (the spare laptop)
 ┌──────────────────────────┐   Thunderbolt    ┌──────────────────────────┐
 │ virtual screen ─ Sunshine │ ═══ network ═══▶ │ Moonlight, fullscreen    │
 └──────────────────────────┘    link          └──────────────────────────┘
```

On the sender, the receiver shows up as one more monitor that you arrange in
your normal display settings. When you disconnect, it goes away again.

## What this is, and is not

A laptop's USB-C, Thunderbolt and HDMI ports are video **outputs**. No software
can turn them into a video input, so a laptop can never be a plug-and-play
monitor. sidescreen gets the same result differently:

- the cable is used as a direct, very fast **network link** (Thunderbolt
  networking), and
- the sender **streams** a screen over it with
  [Sunshine](https://github.com/LizardByte/Sunshine), which the receiver shows
  with [Moonlight](https://github.com/moonlight-stream/moonlight-qt).

sidescreen is the glue: it sets up the link, creates and removes the virtual
screen, and starts the stream with the receiver's own resolution.

Consequences worth knowing before you start:

- It is compressed video. On a cable it looks and feels close to a real
  monitor, but it is not pixel-identical and adds a few milliseconds.
- Both machines have to be booted and logged in. It does not work for a BIOS
  screen, a console, a phone or a games console.
- While connected, the receiver's keyboard and trackpad control the sender.

## Support

| Sender desktop | Mirror | Extended screen |
|---|---|---|
| KDE Plasma 6 (Wayland) | yes | **yes — tested** |
| Hyprland | yes | experimental, untested |
| Sway | yes | experimental, untested |
| GNOME, X11, others | yes | not automatic — see [Other desktops](#other-desktops) |

The receiver can be any Linux desktop that runs Moonlight.

The link can be a Thunderbolt 3/4 or USB4 cable between two Thunderbolt/USB4
ports (recommended), or Ethernet or Wi-Fi with `--host`. A plain USB-C port
without Thunderbolt/USB4 does not create a network link.

Developed and tested with an Arch Linux sender (Plasma 6.8, Sunshine 2026.914)
and a Debian 13 receiver (Plasma, Moonlight 6.2) over Thunderbolt 4:
2880x1800, about 1 ms network latency.

## Install

**Receiver** — the machine that becomes the display:

```sh
git clone https://github.com/maleeka-raddygala/sidescreen.git && cd sidescreen
./install.sh
```

This downloads Moonlight (AppImage, checksum-verified) if you do not have it,
creates a NetworkManager profile for the cable, and links the `sidescreen`
command into `~/.local/bin`. No root needed.

**Sender** — the computer whose desktop you want to extend:

1. Install Sunshine from a native package (Arch: `yay -S sunshine-bin`; others:
   see the [Sunshine docs](https://docs.lizardbyte.dev/projects/sunshine)).
   The Flatpak build is not supported for the extended screen.
2. From your graphical session:

   ```sh
   git clone https://github.com/maleeka-raddygala/sidescreen.git && cd sidescreen
   host/install.sh
   ```

   This installs the `sidescreen-display` helper, adds a "Sidescreen" app to
   Sunshine, points Sunshine at the virtual screen, and creates the network
   profile. It backs up the Sunshine files it edits (`*.pre-sidescreen`).
3. Open <https://localhost:47990> and set a Sunshine username and password.

**Pair** (once): connect the cable, run `sidescreen pair` on the receiver, and
enter the PIN it prints on the sender at <https://localhost:47990> → PIN.

## Use

```sh
sidescreen                      # connect; the new screen appears on the sender
sidescreen --mirror             # mirror the sender's own screen instead
sidescreen --host 192.168.1.20  # no cable: use the sender's network address
sidescreen status               # what is connected, what is missing
sidescreen stop                 # or press Ctrl+Alt+Shift+Q
```

While connected, position the new screen in the sender's display settings.
On Plasma the position, scale and refresh rate are remembered.

Options: `--res WxH`, `--fps N`, `--bitrate Kbps`, `--codec auto|H.264|HEVC|AV1`,
`--windowed`, `--stats`. The same settings can go in
`~/.config/sidescreen/config` as `SIDESCREEN_HOST=…`, `SIDESCREEN_RES=…`, etc.

## How it works

- **Link.** Two Thunderbolt/USB4 hosts connected by a cable get a
  `thunderbolt0` network interface. The receiver takes `10.99.0.1` and the
  sender `10.99.0.2`; the sender's internet stays on its own connection.
- **Virtual screen.** Sunshine runs `sidescreen-display up` before a stream and
  `down` after it. On Plasma this starts `krfb-virtualmonitor`, which asks KWin
  for a virtual output named `Virtual-Sidescreen` sized to the receiver's
  panel; Sunshine captures it with its KWin Screencast mode. The helper blocks
  krfb's VNC listener, and ties the screen to the cable so unplugging removes it.
- **Stream.** `sidescreen` finds the sender on the link, clears any stale
  session, and starts Moonlight fullscreen at the receiver's resolution and
  refresh rate.

## Other desktops

Where the compositor cannot create a virtual output, `sidescreen --mirror`
still works. For a real extended screen you need the sender to believe a
monitor is attached:

- an **HDMI/DisplayPort dummy plug**, or
- a **forced connector**: boot with `video=HDMI-A-1:1920x1080@60e` on an unused
  port (optionally with a custom EDID via `drm.edid_firmware=`).

Then set that output as "Output name" in Sunshine's web UI and connect with
`sidescreen --app Desktop`.

Backends live in `host/sidescreen-display`; each is three small functions
(`up`, `down`, `status`). Reports and patches for Hyprland, Sway and GNOME are
welcome.

## Related projects

sidescreen covers the whole path from a spare laptop to a working second
screen, including the receiver side and the Thunderbolt link. If you only need
a virtual display for Sunshine on the sender, these are worth a look:

- [Sunveil](https://github.com/ImStillBlue/sunshine-virtual-display) — on-demand
  virtual display for Sunshine on Plasma 6 Wayland, using the same KWin mechanism.
- [sunshine_virt_display](https://github.com/frostplexx/sunshine_virt_display) —
  virtual displays through EDID overrides; not tied to one desktop.
- [sunshine-hyprland-virtual-display](https://github.com/jhonsnake/sunshine-hyprland-virtual-display)
  — headless display for Sunshine on Hyprland.
- [Deskreen](https://github.com/pavlobu/deskreen) — any device with a browser as
  a second screen, over Wi-Fi.

## Troubleshooting

- **`sidescreen status` shows no link** — both ports must be Thunderbolt/USB4
  and the cable must be a Thunderbolt/USB4 cable. Check `boltctl list`.
- **Link is up but no sender** — on the sender check `systemctl --user status`
  for Sunshine, that `thunderbolt0` has `10.99.0.2`, and that a firewall allows
  TCP 47984–47990, 48010 and UDP 47998–48000.
- **Black screen or wrong screen** — Sunshine's log
  (`journalctl --user -u '*unshine*'`) shows which output it captured.
- **Not paired** — run `sidescreen pair` again.
- **Virtual screen never appears on Plasma** — `krfb-virtualmonitor` has had
  crashes on some KWin releases ([KDE bug 521662](https://bugs.kde.org/show_bug.cgi?id=521662),
  reported against 6.7.0). Run `sidescreen-display up` by hand on the sender to
  see the error.
- The receiver's log of the last run is `~/.local/share/sidescreen/last-run.log`.

## Uninstall

```sh
./install.sh --uninstall        # receiver
host/install.sh --uninstall     # sender; restores Sunshine's previous settings
```

## License

MIT
