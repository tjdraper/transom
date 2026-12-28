#!/usr/bin/env bash
# Runs a command inside the Linux computer's desktop session, over SSH: Scripts/run-linux.sh <ssh host> <command…>
set -euo pipefail
host="$1"
shift
ssh -o BatchMode=yes "$host" bash -s <<REMOTE
export XDG_RUNTIME_DIR=/run/user/\$(id -u)
export WAYLAND_DISPLAY=\$(cd \$XDG_RUNTIME_DIR && ls -d wayland-? | head -1)
export HYPRLAND_INSTANCE_SIGNATURE=\$(ls -t \$XDG_RUNTIME_DIR/hypr | head -1)
export DBUS_SESSION_BUS_ADDRESS=unix:path=\$XDG_RUNTIME_DIR/bus
export QT_IM_MODULE=fcitx
# Qt sends its warnings to the journal when there's no terminal.
export QT_FORCE_STDERR_LOGGING=1
cd ~/transom-prototype
$*
REMOTE
