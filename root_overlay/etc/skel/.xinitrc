#!/bin/sh
# ~/.xinitrc — start AuroraDE from a text console with `startx`.
# Use this only when no display manager is enabled; LightDM starts the same
# session through /usr/share/xsessions/aurora-de.desktop.
exec /usr/bin/storm-session
