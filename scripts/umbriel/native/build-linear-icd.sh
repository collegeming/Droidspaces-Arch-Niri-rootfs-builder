#!/usr/bin/env bash
# Build two relocatable client-only ICDs. Never install into the running system.
set -euo pipefail
[[ $# == 3 ]] || { echo 'usage: build-linear-icd.sh <checkout> <new-work-dir> <new-output-dir>' >&2; exit 2; }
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
cp "$patches"/000{1-format-capacity,2-mappable-shared-linear-images}.patch stage/build-info/
printf '%s\n' "$rev" > stage/build-info/revision
gcc --version > stage/build-info/compiler.txt
cmake --version > stage/build-info/cmake.txt
apply_patch_file() {
    git -C source apply --check --whitespace=error "$1"
    git -C source apply "$1"
}
apply_patch_file "$work/stage/build-info/0001-format-capacity.patch"
echo 'f291cdb43a9d7a3e360c7956772dfb01bcc98964b388d77524d101a321f8352a  source/client/wsi_wayland.c' | sha256sum -c -
cmake -S source -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
for mode in baseline candidate; do
    if [[ $mode == candidate ]]; then
        apply_patch_file "$work/stage/build-info/0002-mappable-shared-linear-images.patch"
    fi
    cmake --build build --target vulkan_droidbridge --parallel 4
    dest=stage/$mode
    mkdir "$dest"
    lib=$dest/libvulkan_droidbridge.so
    install -m 0755 build/libvulkan_droidbridge.so "$lib"
    readelf -h "$lib" | grep 'Machine:.*AArch64'
    readelf -d "$lib" > "stage/build-info/$mode-dynamic.txt"
    printf '%s\n' '{"file_format_version":"1.0.0","ICD":{"library_path":"./libvulkan_droidbridge.so","api_version":"1.4.341"}}' > "$dest/icd.json"
    python3 -I - "$dest/icd.json" <<'PY'
import ctypes, json, pathlib, sys
p = pathlib.Path(sys.argv[1])
lib = ctypes.CDLL(str((p.parent / json.loads(p.read_text())['ICD']['library_path']).resolve()))
getattr(lib, 'vk_icdGetInstanceProcAddr')
PY
done
if cmp -s stage/{baseline,candidate}/libvulkan_droidbridge.so; then
    echo 'unexpectedly identical clients' >&2; exit 1
fi
(
    cd stage
    sha256sum baseline/* candidate/* build-info/* > SHA256SUMS
    sha256sum -c SHA256SUMS
)
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner -czf "$out/umbriel-linear-icd.tar.gz" -C stage .
cd "$out"
sha256sum umbriel-linear-icd.tar.gz > umbriel-linear-icd.tar.gz.sha256
