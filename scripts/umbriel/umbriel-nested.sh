#!/usr/bin/env bash
# Run a nested Umbriel/umbrielfx inside the XRING-O3 outer niri-anland session.
# P0 bring-up only: distribution Mesa zink + MaliBridge format ICD, plus the
# private card0 compatibility shim installed under /usr/local/libexec/umbriel-p0.
set -euo pipefail

uid=$(id -u)
runtime="${XDG_RUNTIME_DIR:-/run/user/$uid}"
: "${WAYLAND_DISPLAY:?umbriel-nested must run inside the outer Wayland session}"
export XDG_RUNTIME_DIR="$runtime"
export XDG_CURRENT_DESKTOP=umbriel
export XDG_SESSION_DESKTOP=umbriel
export XDG_SESSION_TYPE=wayland
export PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/bin
export TMPDIR=/tmp
export VKBRIDGE_SOCKET=/opt/mb-sock/mali.sock
export VK_DRIVER_FILES=/opt/mali-stack/current/share/vulkan/icd.d/droidbridge-format.json
export LD_LIBRARY_PATH=/opt/mali-stack/current/lib
export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
export MESA_LOADER_DRIVER_OVERRIDE=zink
export GALLIUM_DRIVER=zink
export WLR_BACKENDS=wayland
export WLR_RENDER_DRM_DEVICE=/dev/dri/card0
export WLR_RENDERER_ALLOW_SOFTWARE=1
export LD_PRELOAD=/usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so
# The nested compositor chooses its own IPC/display socket (observed:
# $runtime/umbriel-wayland-0.sock and $runtime/wayland-0). Do not inherit a
# caller's UMBRIEL_SOCKET pointing at the outer compositor.
unset LIBGL_KOPPER_DISABLE LIBGL_ALWAYS_SOFTWARE WAYLAND_SOCKET DISPLAY UMBRIEL_SOCKET

exec /usr/bin/stdbuf -oL -eL /usr/bin/umbriel \
    -c "${UMBRIEL_P0_CONFIG:-/usr/local/share/droidspaces/umbriel-p0.toml}"
