# AuroraDE (Storm shell) for StormOS

AuroraDE is the StormOS desktop shell: an Electron/browser front-end over a
Python system bridge, running on the four Xfce pieces a session still needs
(`xfsettingsd`, `xfwm4`, `xfconf`, `xfce4-notifyd`). Everything the user
touches — bar, dock, launcher, Control Center, Files, Terminal — is Storm.

This directory is the canonical source copied into the live root at
`/usr/lib/stormui` and into `/usr/bin` (see `sync-airootfs.sh` in the Arch
profile and `livecd_fsscript.sh` in the catalyst tree).

## Layout

```
main.js                 Electron entry (shell window and --app windows)
package.json            Electron metadata
frontend/               shell UI (index.html, styles.css, renderer.js)
apps/                   Storm Files and Storm Terminal
backend/stormd.py       stdlib-only system bridge on 127.0.0.1:9876
bin/stormui             launcher: Electron, else kiosk browser
bin/storm-session       session: Xfce substrate + stormd + shell
bin/storm-key           hardware-key bridge into stormd
bin/storm-browser       open the first installed browser
share/xsessions/        aurora-de.desktop session entry
share/applications/     Storm Shell desktop entry
etc/skel/.config/storm  default settings for new users
systemd/stormd.service  optional systemd user unit
vendor/xterm/           offline xterm.js assets for Storm Terminal
```

## Gentoo notes

- The Gentoo main tree has no `electron` atom. `bin/stormui` prefers Electron
  when present and otherwise runs Firefox/Chromium in kiosk mode against the
  same `file:///usr/lib/stormui/...` pages. The browser window is a normal
  fullscreen window, not an EWMH desktop layer; every shell feature still
  works because the UI only speaks HTTP to `stormd`.
- `backend/stormd.py` uses OpenRC commands for reboot/poweroff and `emerge`
  for the update action. Missing optional tools (`pactl`, `nmcli`,
  `bluetoothctl`, `brightnessctl`, `envycontrol`, `cpupower`,
  `powerprofilesctl`) are reported as unsupported instead of failing.
- The terminal loads xterm.js from `vendor/xterm/`, so it works with no network.

## Arch notes

Arch ships `electron`, so the native desktop-layer window is used. The same
files are installed by the `stormui-git` PKGBUILD in this directory.

## Selecting the session

LightDM: `user-session=aurora-de` (greeter default) and
`autologin-session=aurora-de` (autologin). XFCE remains available as
`xfce.desktop`; pick it in the greeter or set `user-session=xfce`.
