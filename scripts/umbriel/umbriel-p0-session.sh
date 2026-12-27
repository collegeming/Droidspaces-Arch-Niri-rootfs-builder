#!/usr/bin/env bash
# P0 session: keep the verified niri-anland as the Anland host and start one
# nested Umbriel on top of it. Replace this wrapper only after a native Anland
# backend is implemented; the niri host is the rollback path.
set -euo pipefail

runtime="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
log="$runtime/umbriel-p0.log"
install -d -m 0700 "$runtime"

(
    outer=''
    for _ in $(seq 1 120); do
        for name in wayland-1 wayland-0; do
            # A socket inode can survive a killed compositor. Probe the
            # connection, not just the file type, so a stale socket cannot
            # make nested Umbriel start before the new niri is accepting.
            if [[ -S "$runtime/$name" ]] &&
                timeout 2 env WAYLAND_DISPLAY="$name" /usr/bin/wayland-info >/dev/null 2>&1; then
                outer="$name"
                break 2
            fi
        done
        sleep 0.5
    done
    if [[ -z "$outer" ]]; then
        echo "[umbriel-p0] outer Wayland socket did not appear" >&2
        exit 1
    fi
    # Clean only stale sockets for the non-outer display names. Umbriel selects
    # the first free Wayland name for its nested output.
    for name in wayland-0 wayland-1; do
        [[ "$name" == "$outer" ]] && continue
        rm -f "$runtime/$name" "$runtime/$name.lock" \
            "$runtime/umbriel-$name.sock" 2>/dev/null || true
    done
    export WAYLAND_DISPLAY="$outer"
    exec /usr/local/bin/umbriel-nested
) >>"$log" 2>&1 &

exec /usr/bin/niri-anland
