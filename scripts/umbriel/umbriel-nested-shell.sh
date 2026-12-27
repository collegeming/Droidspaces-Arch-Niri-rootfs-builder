#!/usr/bin/env bash
# Start the Noctalia shell as a client of the nested Umbriel session.
# P1 renders the shell on CPU llvmpipe. A Zink/MaliBridge client submits a
# vendor dmabuf that the nested, software-mode Umbriel cannot present (its
# window stays black while solid decoration draws). SHM/software clients such
# as foot, llvmpipe kitty and this shell render correctly, including children
# launched by Noctalia.
set -euo pipefail
export HOME="${HOME:-/home/colle}"
export XDG_CURRENT_DESKTOP=umbriel
export XDG_SESSION_DESKTOP=umbriel
export XDG_SESSION_TYPE=wayland
export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/bin
unset LIBGL_KOPPER_DISABLE NIRI_SOCKET DISPLAY LD_LIBRARY_PATH \
    VK_DRIVER_FILES VKBRIDGE_SOCKET VKBRIDGE_WSI_SHM \
    __EGL_VENDOR_LIBRARY_FILENAMES WLR_BACKENDS WLR_RENDER_DRM_DEVICE \
    WLR_RENDERER_ALLOW_SOFTWARE LD_PRELOAD
export LIBGL_ALWAYS_SOFTWARE=1
export GALLIUM_DRIVER=llvmpipe
export MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
# Record this exact shell PID so the next desktop-session start can retire an
# orphaned shell from a previous nested compositor without pkill-by-name.
printf '%s\n' "$$" > "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/umbriel-p0-shell.pid"
if [[ -z "${UMBRIEL_SOCKET:-}" ]]; then
    if [[ -n "${WAYLAND_DISPLAY:-}" && -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/umbriel-${WAYLAND_DISPLAY}.sock" ]]; then
        export UMBRIEL_SOCKET="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/umbriel-${WAYLAND_DISPLAY}.sock"
    fi
fi
exec /usr/bin/stdbuf -oL -eL /usr/bin/noctalia
