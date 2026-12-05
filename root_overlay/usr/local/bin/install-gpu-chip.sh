#!/usr/bin/env bash
# XFCE GPU chip: an xfce4-genmon-plugin item in panel-1, plus SUPER+G - the XFCE
# counterpart of the Hyprland bar chip (quickshell/shell.qml -> gpu-switch.sh).
#
#   install-gpu-chip.sh [--user NAME] [--check]
#
# New installs get this from /etc/skel via the live ISO; run this on an existing
# system (as root) to wire the chip and the shortcut into a user that predates
# it, or to repair them. Safe to run repeatedly. It stops and starts the user's
# panel and installs xfce4-genmon-plugin if it is missing.
#
# Why this is a script and not just a file copy: xfce4-panel rewrites
# xfce4-panel.xml from its own memory when it exits, and xfconfd caches the
# channel, so editing the XML under a running session is silently reverted.
# With a session up the keys must go through xfconf-query while the panel is
# stopped; with no session (a fresh restore) the snapshot XML that restore.sh
# already copied is used as-is and applies at first login.
set -euo pipefail

USER_NAME=""
CHECK=0
while [ $# -gt 0 ]; do
    case "$1" in
        --user)   USER_NAME=${2:?--user needs a name}; shift ;;
        --user=*) USER_NAME=${1#*=} ;;
        --check)  CHECK=1 ;;
        -h|--help) sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "install-gpu-chip: unknown argument: $1" >&2; exit 2 ;;
    esac
    shift
done

[ "$(id -u)" -eq 0 ] || { echo "install-gpu-chip: run as root" >&2; exit 1; }
if [ -z "$USER_NAME" ]; then
    USER_NAME=$(getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 && $7 !~ /(nologin|false)$/ {print $1; exit}')
fi
[ -n "${USER_NAME:-}" ] || { echo "install-gpu-chip: no desktop user found" >&2; exit 1; }

HOME_DIR=$(getent passwd "$USER_NAME" | cut -d: -f6)
CHIP="$HOME_DIR/.local/bin/gpu-chip.sh"
MENU="$HOME_DIR/.local/bin/gpu-switch.sh"
PLUGIN=15
MODULE=/usr/lib64/xfce4/panel/plugins/libgenmon.so

asuser() {   # run a command in the user's live X session
    su - "$USER_NAME" -c "export DISPLAY=:0 XAUTHORITY=$HOME_DIR/.Xauthority DBUS_SESSION_BUS_ADDRESS='$DBUS'; $1"
}
session_up() { pgrep -u "$USER_NAME" xfce4-panel >/dev/null 2>&1; }

echo "user   : $USER_NAME ($HOME_DIR)"
echo "chip   : $CHIP"

# ---------------------------------------------------------------- prerequisites
if [ -e "$MODULE" ]; then
    echo "plugin : genmon present"
else
    echo "plugin : MISSING ($MODULE)"
    if [ "$CHECK" -eq 1 ]; then
        exit 1
    fi
    emerge --oneshot --quiet-build=y xfce-extra/xfce4-genmon-plugin
fi
for f in "$CHIP" "$MENU"; do
    [ -x "$f" ] || echo "warning: $f is missing or not executable (restore.sh copies it from this snapshot)"
done

if ! session_up; then
    echo "session: none running - the snapshot XML applies at next login, nothing to push"
    if [ "$CHECK" -eq 1 ]; then
        exit 0
    fi
    chown "$USER_NAME:" "$HOME_DIR/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml" 2>/dev/null || true
    exit 0
fi

DBUS=$(tr '\0' '\n' < /proc/"$(pgrep -u "$USER_NAME" xfce4-panel | head -1)"/environ \
       | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')

if [ "$CHECK" -eq 1 ]; then
    echo "command: $(asuser "xfconf-query -c xfce4-panel -p /plugins/plugin-$PLUGIN/command" 2>&1)"
    echo "period : $(asuser "xfconf-query -c xfce4-panel -p /plugins/plugin-$PLUGIN/update-period" 2>&1)"
    echo "SUPER+g: $(asuser "xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super>g'" 2>&1)"
    exit 0
fi

# ------------------------------------------------------- panel stopped, then set
echo "panel  : stopping"
asuser "xfce4-panel -q" || true
i=0
while session_up && [ "$i" -lt 40 ]; do sleep 0.25; i=$((i + 1)); done
session_up && echo "warning: panel did not stop; settings may be overwritten on exit"

set_key() {  # set_key <path> <type> <value>
    asuser "xfconf-query -c xfce4-panel -p '$1' --create -t $2 -s '$3'" >/dev/null
}
set_key "/plugins/plugin-$PLUGIN"                 string genmon
set_key "/plugins/plugin-$PLUGIN/command"         string "$CHIP"
set_key "/plugins/plugin-$PLUGIN/update-period"   int    5000
set_key "/plugins/plugin-$PLUGIN/use-label"       bool   false
set_key "/plugins/plugin-$PLUGIN/text"            string ""
set_key "/plugins/plugin-$PLUGIN/enable-single-row" bool  true
asuser "xfconf-query -c xfce4-panel -p /plugins/plugin-$PLUGIN/Command -r" 2>/dev/null || true
asuser "xfconf-query -c xfce4-panel -p /plugins/plugin-$PLUGIN/Period -r" 2>/dev/null || true
echo "keys   : plugin-$PLUGIN = genmon, command=$CHIP, 5 s"

# the panel has to list the new id; put it in front of the clock if it is absent
IDS=$(asuser "xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids" | grep -oE '^[0-9]+$' | tr '\n' ' ')
case " $IDS " in
    *" $PLUGIN "*)
        echo "panel  : plugin-$PLUGIN already in the item list ($IDS)" ;;
    *)
        CLOCK=""
        for id in $IDS; do
            name=$(asuser "xfconf-query -c xfce4-panel -p /plugins/plugin-$id" 2>/dev/null || true)
            [ "$name" = clock ] && { CLOCK=$id; break; }
        done
        NEW=""; inserted=""
        for id in $IDS; do
            [ "$id" = "$CLOCK" ] && [ -z "$inserted" ] && { NEW="$NEW $PLUGIN"; inserted=1; }
            NEW="$NEW $id"
        done
        [ -n "$inserted" ] || NEW="$NEW $PLUGIN"
        ARGS=""
        for id in $NEW; do ARGS="$ARGS -t int -s $id"; done
        # shellcheck disable=SC2086
        asuser "xfconf-query -c xfce4-panel -p /panels/panel-1/plugin-ids $ARGS" >/dev/null
        echo "panel  : item list now$NEW (inserted before the clock)" ;;
esac

# ------------------------------------------------------------------- SUPER+G bind
asuser "xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super>g' --create -t string -s '$MENU'" >/dev/null
echo "keys   : SUPER+G -> $MENU"

echo "panel  : starting"
asuser "setsid xfce4-panel >/dev/null 2>&1 < /dev/null &"
sleep 4

echo
echo "result :"
asuser "xfconf-query -c xfce4-panel -p /plugins/plugin-$PLUGIN -l -v" | sed 's/^/  /'
asuser "xfconf-query -c xfce4-keyboard-shortcuts -p '/commands/custom/<Super>g'" | sed 's/^/  SUPER+g = /'
pgrep -u "$USER_NAME" -f "wrapper-2.0.*genmon" >/dev/null && echo "  genmon wrapper: running" || echo "  genmon wrapper: NOT running"
