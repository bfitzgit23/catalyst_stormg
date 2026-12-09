# Session modes

StormOS boots into **AuroraDE** on the live medium and on an installed system.
XFCE stays installed and selectable as the fallback desktop.

## Default: AuroraDE under LightDM

| Where | Setting | Value |
| --- | --- | --- |
| Live image | `root_overlay/etc/lightdm/lightdm.conf` | `user-session=aurora-de` |
| Live image | `root_overlay/etc/lightdm/lightdm.conf` | `autologin-session=aurora-de` |
| Installed | `root_overlay/etc/calamares/modules/displaymanager.conf` | `desktopFile: aurora-de` |
| Installed | `root_overlay/etc/calamares/modules/displaymanager.conf` | `executable: storm-session` |
| Installed | `shellprocess@aurora` | rewrites `lightdm.conf` after the DM module |

`user-session` is what the greeter preselects; `autologin-session` is what
autologin starts. Both name the desktop file without its `.desktop` suffix.

The session entry is `/usr/share/xsessions/aurora-de.desktop`
(`Name=AuroraDE`, `Exec=/usr/bin/storm-session`).

## Fallback: XFCE

`/usr/share/xsessions/xfce.desktop` is shipped by `xfce-base/xfce4-meta`.
Pick **XFCE Session** in the greeter, or make it the default:

```sh
sudo sed -i -e 's/^user-session=.*/user-session=xfce/' \
            -e 's/^autologin-session=.*/autologin-session=xfce/' \
            /etc/lightdm/lightdm.conf
```

If the shell exits non-zero (no Electron and no supported browser, or a crash
before the first window), `storm-session` starts `startxfce4` instead of
leaving a black screen. A deliberate logout exits cleanly and does not trigger
this.

## No display manager

LightDM remains the default. To boot straight to a text console instead:

```sh
sudo rc-update del display-manager default
```

Then log in on tty1 and run `startx`. `~/.xinitrc` execs
`/usr/bin/storm-session`, so the same shell starts without a greeter. To get
back the graphical login:

```sh
sudo rc-update add display-manager default
```

## Electron and the browser fallback

AuroraDE is an Electron shell. Gentoo's main tree has no `electron` atom, so
`/usr/bin/stormui` checks for Electron first and otherwise runs Firefox or
Chromium in kiosk mode against the same `/usr/lib/stormui/...` pages:

- Electron host: borderless, always-on-top, skip-taskbar desktop layer.
- Browser host: a normal fullscreen window. The UI is identical because it
  only speaks HTTP to `stormd` on `127.0.0.1:9876`.

On Arch the `electron` package is installed, so the native host is used.

## Session processes

`storm-session` starts only the Xfce substrate Aurora needs:

- `xfsettingsd` — XSETTINGS for GTK theme/font/cursor
- `xfwm4` — window manager and compositor
- `xfce4-notifyd` — `org.freedesktop.Notifications`
- a polkit authentication agent, when one is installed
- `stormd` — the Python system bridge
- `stormui` — the shell; the session ends when it exits

`xfce4-session` and `xfce4-panel` are deliberately not started.
