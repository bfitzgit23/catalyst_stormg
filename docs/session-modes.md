# StormG session modes after the AetherDE port

Squall is no longer copied into the live image by `autocatalyst.sh`. Its source
tree under `squall/` is kept for reference, but the live root has no Squall
binaries, payload, xsessions entry or Calamares hook.

## Default: AetherDE via LightDM

`root_overlay/etc/lightdm/lightdm.conf`:

```ini
logind-check-graphical=false
user-session=aether-de
autologin-session=aether-de
autologin-user=gentoo
```

`aether-session` runs the XFCE substrate (`xfsettingsd`, `xfwm4`), starts
`picom`, the Python bridge and the Node gateway, then opens the web shell.

Gentoo's main repo has no Electron atom, so the launcher prefers `electron`
when present and otherwise uses `firefox-bin`/`firefox`. The Firefox fallback is
a normal window (not `--kiosk`) so the launcher search box and embedded terminal
keep keyboard input, and native apps open above the shell window. Electron is
the only host that pins the shell to the EWMH desktop layer; with Firefox the
shell sits behind native windows instead.

## OpenRC/elogind notes (why the first port broke at login)

- `dbus-update-activation-environment` runs **without** `--systemd`, and both it
  and the optional `systemctl --user import-environment` call are guarded with
  `|| true`/`|| log ...`. Under `set -euo pipefail` an unknown option or missing
  helper used to kill the session before any daemon started.
- `XDG_RUNTIME_DIR` falls back to `~/.cache/aether-de/runtime` when elogind did
  not provide a writable one.
- The Python bridge treats a missing D-Bus session bus as non-fatal.
- `node-pty` is loaded lazily by the gateway, so a failed `npm install` (offline
  live session, no compiler) no longer stops the gateway from starting; the
  terminal shows "terminal unavailable" instead.
- `sys-devel/gcc` and `sys-devel/make` are in the stage1 package list so the
  build-time `npm install` in `livecd_fsscript.sh` can compile `node-pty`.
- The xterm.js assets are UMD bundles: the shell loads `/vendor/xterm/xterm.js`
  and `/vendor/xterm-fit/addon-fit.js` as classic scripts and uses the
  `Terminal` and `FitAddon.FitAddon` globals. The stylesheet is served from
  `/vendor/xterm-css/xterm.css` (the npm package keeps it in `css/`, not
  `lib/`).

## Fallbacks

- **XFCE** is installed from `xfce-base/xfce4-meta` and selectable at the greeter.
- If the Python daemon, Node gateway, or browser fails, `aether-session`
  terminates its children and `exec startxfce4`, logging to
  `$XDG_CACHE_HOME/aether-de/aether-session.log`.
- Calamares fallback installer: `stormos-installer-advanced.desktop`.

## No login manager

`x11-apps/xinit` is installed and `/usr/bin/aether-xinit` is included:

```bash
aether-xinit
# or: startx /usr/bin/aether-session -- -nolisten tcp
```

To boot without LightDM on OpenRC:

1. `rc-update del lightdm default`
2. ensure agetty autologin on tty1 in `/etc/inittab`
3. in the live user's `~/.bash_profile`:

   ```bash
   if [ -z "$DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ]; then
       exec aether-xinit
   fi
   ```

## Installer

`/usr/bin/stormos-installer` starts the Python backend and opens the GUI in
Electron when available, otherwise `firefox-bin`. The backend reads
`/usr/lib/stormos-installer/backend/profile.json` for Gentoo-specific media
globs, `gentoo-chroot` and internally generated fstab, so no `arch-chroot` or
`genfstab` is required.
