#!/usr/bin/env bash
# Prepare a versioned native profile. No live file, service or default is switched.
# Inputs are trusted, SHA-verified, extracted CI bundles (desktop + client-only).
set -euo pipefail
[[ $# == 3 ]] || { echo 'usage: prepare-dmabuf-profile.sh STAGE ICD_DIR PROFILE_NAME' >&2; exit 2; }
stage=$(realpath "$1")
icds=$(realpath "$2")
name=$3
[[ $name =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$ ]]
root=${ROOTFS_DIR:-};root=${root%/}
profile=/opt/umbriel-native/profiles/$name
out=$root$profile
[[ ! -e $out && ! -L $out ]] || { echo 'profile already exists' >&2; exit 1; }
for dir in "$stage" "$icds"; do
    (cd "$dir"; sha256sum -c --strict SHA256SUMS)
done
for f in "$stage/bin/umbriel" "$stage/deploy/umbriel-native-desktop" "$root/usr/local/bin/noctalia-dt" "$root/usr/bin/Xwayland"; do [[ -x $f ]]; done
[[ -r $root/usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so ]]
[[ -r $root/usr/share/glvnd/egl_vendor.d/50_mesa.json ]]
grep -aqF 'XRING: retained card0 for linux-dmabuf feedback' "$stage/bin/umbriel"
stack=/opt/mali-stack/current
for f in conf/noctalia-env.conf mesa/kopper/default-egl-vendor.json lib/libgbm.so.1 vkbridge/shim/libvkb_wl_gone.so; do [[ -r $root$stack/$f ]]; done
cmp "$stage/deploy/umbriel-keybinds.toml" "$root/usr/local/share/droidspaces/umbriel-keybinds.toml"
mkdir -p "${out%/*}"
tmp=$(mktemp -d "${out%/*}/.profile.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/icds"
for kind in desktop hook-fixed; do
    mkdir "$tmp/icds/$kind"
    install -m644 "$icds/$kind/icd.json" "$tmp/icds/$kind/"
    install -m755 "$icds/$kind/libvulkan_droidbridge.so" "$tmp/icds/$kind/"
done
cp -a "$stage/bin" "$stage/lib" "$tmp/"
# The compositor keeps its known-good format ICD. Only spawned applications use
# the corrected LINEAR client, and only Noctalia receives the wl-gone shim.
sed -e "s|/opt/umbriel-native/current|$profile|g" \
    -e "s|/etc/umbriel-native-desktop.toml|$profile/desktop.toml|g" \
    "$stage/deploy/umbriel-native-desktop" > "$tmp/start"
chmod 755 "$tmp/start"
bash -n "$tmp/start"
grep -Fq "$profile/bin/umbriel -c $profile/desktop.toml" "$tmp/start"
sed "s|^NOCTALIA_ICD=.*|NOCTALIA_ICD=$profile/icds/hook-fixed/icd.json|" \
    "$root$stack/conf/noctalia-env.conf" > "$tmp/noctalia.conf"
grep -Fxq "NOCTALIA_ICD=$profile/icds/hook-fixed/icd.json" "$tmp/noctalia.conf"
# Keep the card0 compatibility shim and the GBM override local to Xwayland.
# Unlike regular Wayland clients, this server needs the distribution EGL vendor.
cat > "$tmp/xwayland" <<'EOF'
#!/bin/sh
set -eu
export LD_LIBRARY_PATH=/opt/mali-stack/current/lib:/usr/lib
export __EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json
export XWAYLAND_GBM_DEVICE=/dev/dri/card0
unset LIBGL_ALWAYS_SOFTWARE XWAYLAND_NO_GLAMOR
export LD_PRELOAD=/usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so
exec /usr/bin/Xwayland "$@"
EOF
chmod 755 "$tmp/xwayland"
sh -n "$tmp/xwayland"
cat > "$tmp/desktop.toml" <<EOF
[general]
show_cheatsheet = false
autostart = ["/usr/local/bin/noctalia-dt", "/usr/bin/kitty"]

[appearance.blur]
radius = 3

[environment]
LD_PRELOAD = ""
LD_LIBRARY_PATH = "$stack/mesa/kopper/candidate/usr/lib"
__EGL_VENDOR_LIBRARY_FILENAMES = "$stack/mesa/kopper/default-egl-vendor.json"
VK_DRIVER_FILES = "$profile/icds/desktop/icd.json"
ZC_ICD = "$profile/icds/desktop/icd.json"
NOCTALIA_ENV_FILE = "$profile/noctalia.conf"
GALLIUM_DRIVER = "zink"
MESA_LOADER_DRIVER_OVERRIDE = "zink"
LIBGL_KOPPER_DISABLE = "false"
XWAYLAND_GBM_DEVICE = "/dev/dri/card0"
WEBKIT_WEB_RENDER_DEVICE_FILE = "/dev/dri/card0"
WEBKIT_DMABUF_RENDERER_DISABLE_GBM = "1"
WEBKIT_DISABLE_DMABUF_RENDERER = "0"

[output."ANLAND-1"]
scale = 2.0

[include]
files = ["/usr/local/share/droidspaces/umbriel-keybinds.toml"]
[include.optional]
files = ["/usr/local/share/droidspaces/umbriel-preferences.toml", "~/.config/umbriel/preferences.toml"]
EOF
cat > "$tmp/90-umbriel-dmabuf.conf" <<EOF
[Service]
Environment=UMBRIEL_NATIVE_MESA=kopper
Environment=UMBRIEL_XRING_DMABUF=1
Environment=WLR_XWAYLAND=$profile/xwayland
UnsetEnvironment=LIBGL_ALWAYS_SOFTWARE VKBRIDGE_WSI_SHM VK_ICD_FILENAMES
ExecStart=
ExecStart=$profile/start
EOF
chmod 644 "$tmp/"{desktop.toml,noctalia.conf,90-umbriel-dmabuf.conf}
(cd "$tmp"; sha256sum bin/* lib/* icds/*/* start xwayland desktop.toml noctalia.conf 90-umbriel-dmabuf.conf > SHA256SUMS)
chmod 755 "$tmp"
mv -T "$tmp" "$out"
trap - EXIT
echo "Prepared $profile; validate desktop.toml as the desktop user before testing the drop-in."
