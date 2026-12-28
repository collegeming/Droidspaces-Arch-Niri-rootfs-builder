#!/bin/bash
# Run a self-contained staging build as colle without touching the P1 install.
#
# Usage:
#   native-stage-run.sh <stage-dir> native  # native Anland backend
#
# The caller is responsible for stopping desktop-session.service before a
# native run (one Anland producer owns /run/display.sock), and for restarting it
# afterwards. The P1 install is never modified by this script.
set -uo pipefail

STAGE="${1:?usage: $0 <stage-dir> <kopper|native> [egl-index]}"
MODE="${2:-native}"
INDEX="${3:-}"
CONFIG="${UMBRIEL_CONFIG:-/usr/local/share/droidspaces/umbriel-p0.toml}"
OUTER="${UMBRIEL_TEST_OUTER:-wayland-1}"
TIMEOUT_SEC="${UMBRIEL_TEST_TIMEOUT:-20}"
ANLAND_SOCKET="${UMBRIEL_ANLAND_SOCKET:-/run/display.sock}"

if [ ! -x "$STAGE/bin/umbriel" ]; then
	echo "missing executable: $STAGE/bin/umbriel" >&2
	exit 2
fi

COMMON_ENV=(
	HOME=/home/colle
	USER=colle
	LOGNAME=colle
	XDG_RUNTIME_DIR=/run/user/1000
	PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/bin
	VKBRIDGE_SOCKET=/opt/mb-sock/mali.sock
	VK_DRIVER_FILES=/opt/mali-stack/current/share/vulkan/icd.d/droidbridge-format.json
	VKBRIDGE_LOG_LEVEL=1
	LD_PRELOAD=/usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so
)

case "$MODE" in
	kopper)
		if [ -z "$INDEX" ]; then
			echo "kopper mode needs an EGL device index" >&2
			exit 2
		fi
		# Staging libwlroots/libdisplay_producer first; kopper Mesa next.
		LD_LIBRARY_PATH="$STAGE/lib:/opt/mali-stack/current/mesa/kopper/candidate/usr/lib"
		__EGL_VENDOR_LIBRARY_FILENAMES=/opt/mali-stack/current/mesa/kopper/default-egl-vendor.json
		MESA_LOADER_DRIVER_OVERRIDE=zink
		GALLIUM_DRIVER=zink
		LIBGL_KOPPER_DISABLE=false
		WAYLAND_DISPLAY="$OUTER"
		WLR_BACKENDS=wayland
		WLR_RENDER_DRM_DEVICE=/dev/dri/card0
		ENV_EXTRA=(
			"LD_LIBRARY_PATH=$LD_LIBRARY_PATH"
			"__EGL_VENDOR_LIBRARY_FILENAMES=$__EGL_VENDOR_LIBRARY_FILENAMES"
			"MESA_LOADER_DRIVER_OVERRIDE=$MESA_LOADER_DRIVER_OVERRIDE"
			"GALLIUM_DRIVER=$GALLIUM_DRIVER"
			"LIBGL_KOPPER_DISABLE=$LIBGL_KOPPER_DISABLE"
			"WAYLAND_DISPLAY=$WAYLAND_DISPLAY"
			"WLR_BACKENDS=$WLR_BACKENDS"
			"WLR_RENDER_DRM_DEVICE=$WLR_RENDER_DRM_DEVICE"
			"UMBRIEL_EGL_DEVICE_INDEX=$INDEX"
		)
		;;
	native)
		if [ -z "${UMBRIEL_CONFIG:-}" ] && [ -f "$STAGE/etc/umbriel-native-test.toml" ]; then
			CONFIG="$STAGE/etc/umbriel-native-test.toml"
		fi
		LD_LIBRARY_PATH="$STAGE/lib:/opt/mali-stack/current/lib"
		MESA_LOADER_DRIVER_OVERRIDE=zink
		GALLIUM_DRIVER=zink
		WLR_RENDER_DRM_DEVICE=/dev/dri/card0
		ENV_EXTRA=(
			"LD_LIBRARY_PATH=$LD_LIBRARY_PATH"
			"__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json"
			"MESA_LOADER_DRIVER_OVERRIDE=$MESA_LOADER_DRIVER_OVERRIDE"
			"GALLIUM_DRIVER=$GALLIUM_DRIVER"
			"WLR_RENDER_DRM_DEVICE=$WLR_RENDER_DRM_DEVICE"
			"WLR_RENDERER_ALLOW_SOFTWARE=1"
			"UMBRIEL_ANLAND_SOCKET=$ANLAND_SOCKET"
		)
		;;
	*)
		echo "unknown mode: $MODE (expected kopper or native)" >&2
		exit 2
		;;
esac

echo "mode=$MODE config=$CONFIG stage=$STAGE timeout=${TIMEOUT_SEC}s"
if [ "$MODE" = kopper ]; then
	echo "outer=$OUTER egl_device_index=$INDEX"
	UNSET=(WAYLAND_SOCKET DISPLAY UMBRIEL_SOCKET LIBGL_ALWAYS_SOFTWARE)
else
	echo "anland_socket=$ANLAND_SOCKET"
	UNSET=(WAYLAND_DISPLAY WAYLAND_SOCKET DISPLAY WLR_BACKENDS UMBRIEL_SOCKET LIBGL_ALWAYS_SOFTWARE)
fi
printf 'unset: %s\n' "${UNSET[*]}"
printf 'env: %s\n' "${COMMON_ENV[*]}" "${ENV_EXTRA[*]}"

UNSET_ARGS=()
for name in "${UNSET[@]}"; do
	UNSET_ARGS+=(-u "$name")
done

set +e
runuser -u colle -- env "${UNSET_ARGS[@]}" \
	"${COMMON_ENV[@]}" "${ENV_EXTRA[@]}" \
	timeout --kill-after=3 "$TIMEOUT_SEC" \
	"$STAGE/bin/umbriel" -c "$CONFIG"
rc=$?
set -e
echo "umbriel exit=$rc (124=timeout, 139=SIGSEGV)"
exit "$rc"
