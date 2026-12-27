#!/usr/bin/env bash
# Start the Noctalia shell as a client of the nested Umbriel session.
# This script is launched by Umbriel's [general] autostart, therefore the
# compositor's distro-Mesa zink environment is already inherited.
set -euo pipefail
export HOME="${HOME:-/home/colle}"
export XDG_CURRENT_DESKTOP=umbriel
export XDG_SESSION_DESKTOP=umbriel
export XDG_SESSION_TYPE=wayland
export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/bin
unset LIBGL_KOPPER_DISABLE NIRI_SOCKET DISPLAY
# Record this exact shell PID so the next desktop-session start can retire an
# orphaned shell from a previous nested compositor without pkill-by-name.
printf '%s\n' "$$" > "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/umbriel-p0-shell.pid"
if [[ -z "${UMBRIEL_SOCKET:-}" ]]; then
    if [[ -n "${WAYLAND_DISPLAY:-}" && -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/umbriel-${WAYLAND_DISPLAY}.sock" ]]; then
        export UMBRIEL_SOCKET="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/umbriel-${WAYLAND_DISPLAY}.sock"
    fi
fi
exec /usr/bin/stdbuf -oL -eL /usr/bin/noctalia
