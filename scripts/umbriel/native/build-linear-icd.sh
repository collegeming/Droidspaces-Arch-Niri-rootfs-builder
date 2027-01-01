#!/usr/bin/env bash
# Build relocatable desktop and optional Noctalia ICDs. Do not install them.
build_dir=build
set -euo pipefail
[[ $# == 3 || $# == 4 ]] || { echo 'usage: build-linear-icd.sh <checkout> <new-work-dir> <new-output-dir> [xring-kit]' >&2; exit 2; }
kit=
if [[ $# == 4 ]]; then
    kit=$(realpath "$4")
    [[ $(git -C "$kit" rev-parse HEAD) == 98bb3785f94aa4785595bd240ae049ec37e43a9f ]]
    [[ -z $(git -C "$kit" status --porcelain -- patches/malibridge) ]]
fi
src=$(realpath "$1")
work=$(realpath -m "$2")
out=$(realpath -m "$3")
patches=$(realpath "$(dirname "$0")/../../../patches/umbriel-native/malibridge")
rev=47ec18eaa9d9f83c359d56ba412a17d61ba59a66
[[ $(uname -m) == aarch64 && $(git -C "$src" rev-parse HEAD) == "$rev" ]]
[[ $(git -C "$src" rev-parse HEAD:client/memory.c) == dd957ce1aa9d2e5db4ea51953ee8b00e65ebee5d ]]
[[ $(git -C "$src" rev-parse HEAD:client/wsi_wayland.c) == e43880a5d35f5f6be33e9619039fbf1af45c997d ]]
mkdir "$work" "$out"
cd "$work"
mkdir source stage stage/build-info
git -C "$src" archive "$rev" | tar -xf - -C source
cp "$patches"/000{1-format-capacity,2-mappable-shared-linear-images,4-wayland-surface-event-pump}.patch stage/build-info/
cp "$patches/0004-wayland-surface-event-pump-hook.patch" stage/build-info/
printf '%s\n' "$rev" > stage/build-info/revision
gcc --version > stage/build-info/compiler.txt
cmake --version > stage/build-info/cmake.txt
apply_patch_file() {
    git -C source apply --check --whitespace=error "$1"
    git -C source apply "$1"
}
apply_patch_file "$work/stage/build-info/0001-format-capacity.patch"
echo 'f291cdb43a9d7a3e360c7956772dfb01bcc98964b388d77524d101a321f8352a  source/client/wsi_wayland.c' | sha256sum -c -
apply_patch_file "$work/stage/build-info/0004-wayland-surface-event-pump.patch"
cmake -S source -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
build_client() {
    local mode=$1 dest lib
    if [[ $mode == candidate ]]; then
        apply_patch_file "$work/stage/build-info/0002-mappable-shared-linear-images.patch"
    fi
    cmake --build "${build_dir:-build}" --target vulkan_droidbridge --parallel 4
    dest=stage/$mode
    mkdir "$dest"
    lib=$dest/libvulkan_droidbridge.so
    install -m 0755 "${build_dir:-build}/libvulkan_droidbridge.so" "$lib"
    readelf -h "$lib" | grep 'Machine:.*AArch64'
    readelf -d "$lib" > "stage/build-info/$mode-dynamic.txt"
    printf '%s\n' '{"file_format_version":"1.0.0","ICD":{"library_path":"./libvulkan_droidbridge.so","api_version":"1.4.341"}}' > "$dest/icd.json"
    python3 -I - "$dest/icd.json" <<'PY'
import ctypes, json, pathlib, sys
p = pathlib.Path(sys.argv[1])
lib = ctypes.CDLL(str((p.parent / json.loads(p.read_text())['ICD']['library_path']).resolve()))
getattr(lib, 'vk_icdGetInstanceProcAddr')
PY
}
build_client baseline
build_client candidate
cp "$patches/0003-listen-at-registry-bind.patch" stage/build-info/
apply_patch_file "$work/stage/build-info/0003-listen-at-registry-bind.patch"
build_client desktop
if [[ -n $kit ]]; then
    git clone -q --local --no-hardlinks "$src" hook
    git -C hook checkout -q --detach "$rev"
    git -C "$kit" rev-parse HEAD > stage/build-info/kit-revision
    for patch in format-capacity wsi-lifecycle wl-gone hook2; do
        python3 "$kit/patches/malibridge/malibridge-$patch-patch.py" "$work/hook"
    done
    git -C hook apply --check --whitespace=error "$work/stage/build-info/0004-wayland-surface-event-pump-hook.patch"
    git -C hook apply --whitespace=error "$work/stage/build-info/0004-wayland-surface-event-pump-hook.patch"
    cmake -S hook -B hook-build -G Ninja -DCMAKE_BUILD_TYPE=Release
    build_dir=hook-build
    build_client hook-base
    git -C hook apply --whitespace=error "$work/stage/build-info/0003-listen-at-registry-bind.patch"
    # hook-base is the unpatched baseline used for A/B comparison. The shipped
    # hook-fixed ICD must also carry the LINEAR mappable-texture fix, otherwise
    # plain `vkcube` (no --use_staging) still gets a black textured face.
    git -C hook apply --check --whitespace=error "$work/stage/build-info/0002-mappable-shared-linear-images.patch"
    git -C hook apply --whitespace=error "$work/stage/build-info/0002-mappable-shared-linear-images.patch"
    build_client hook-fixed
    nm -D stage/hook-fixed/libvulkan_droidbridge.so > stage/build-info/hook-symbols.txt
    grep -q ' T vkb_wayland_surface_gone$' stage/build-info/hook-symbols.txt
    ! cmp -s stage/{hook-base,hook-fixed}/libvulkan_droidbridge.so || exit 1
fi
if cmp -s stage/{baseline,candidate}/libvulkan_droidbridge.so; then
    echo 'unexpectedly identical clients' >&2; exit 1
fi
(
    cd stage
    sha256sum */* > SHA256SUMS
    sha256sum -c SHA256SUMS
)
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -czf "$out/umbriel-linear-icd.tar.gz" -C stage .
cd "$out"
sha256sum umbriel-linear-icd.tar.gz > umbriel-linear-icd.tar.gz.sha256
