#!/bin/bash
# Run inside the Arch-Umbriel candidate container as root.
# Reads a self-contained staging directory; does not modify the running P1.
set -euo pipefail
STAGE="${1:?usage: $0 <stage-dir>}"

echo '== binary'
"$STAGE/bin/umbriel" --version
echo '== ldd (staging libs first)'
LD_LIBRARY_PATH="$STAGE/lib" ldd "$STAGE/bin/umbriel" | grep -E 'libwlroots|libdisplay_producer|libEGL|libinput|libdrm|not found' || true

echo '== kopper EGL device probe (distro libEGL would be a different result)'
runuser -u colle -- env \
  HOME=/home/colle USER=colle LOGNAME=colle \
  XDG_RUNTIME_DIR=/run/user/1000 \
  PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/bin \
  LD_LIBRARY_PATH=/opt/mali-stack/current/mesa/kopper/candidate/usr/lib \
  __EGL_VENDOR_LIBRARY_FILENAMES=/opt/mali-stack/current/mesa/kopper/default-egl-vendor.json \
  VKBRIDGE_SOCKET=/opt/mb-sock/mali.sock \
  VK_DRIVER_FILES=/opt/mali-stack/current/share/vulkan/icd.d/droidbridge-format.json \
  VKBRIDGE_LOG_LEVEL=1 \
  MESA_LOADER_DRIVER_OVERRIDE=zink GALLIUM_DRIVER=zink LIBGL_KOPPER_DISABLE=false \
  LD_PRELOAD=/usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so \
  "$STAGE/bin/egl-device-probe"
