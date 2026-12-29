#!/usr/bin/env bash
# Install an Umbriel native-Anland staging bundle into a candidate rootfs.
#
# The bundle is the deployment payload produced by the manual native CI. This
# installer only writes under /opt/umbriel-native plus one launcher under
# /usr/local/bin. It never replaces /usr/bin/umbriel, system libraries, the
# running P1 nested session or the desktop-session unit.
set -euo pipefail

die() {
    echo "install-native-stage: $*" >&2
    exit 1
}

usage() {
    echo "usage: $0 <stage.tar.gz> [--root <rootfs-dir>]" >&2
}

stage_archive="${1:-}"
[[ -n "$stage_archive" ]] || { usage; exit 2; }
shift
[[ -f "$stage_archive" ]] || die "missing staging archive: $stage_archive"

root="${ROOTFS_DIR:-}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --root)
            [[ -n "${2:-}" ]] || { usage; exit 2; }
            root="$2"
            shift 2
            ;;
        *)
            echo "install-native-stage: unknown option: $1" >&2
            usage
            exit 2
            ;;
    esac
done

root="${root%/}"
destination="$root/opt/umbriel-native"
launcher_dir="$root/usr/local/bin"

expected_sha="${UMBRIEL_NATIVE_STAGE_SHA256:-}"
archive_sha="$(sha256sum "$stage_archive" | awk '{print $1}')"
if [[ -n "$expected_sha" && "$archive_sha" != "$expected_sha" ]]; then
    die "archive SHA-256 mismatch: expected $expected_sha, got $archive_sha"
fi

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/umbriel-native-install.XXXXXX")"
pending= launcher_tmp=
cleanup() {
    rm -rf -- "$work_dir"
    if [[ -n $pending ]]; then rm -rf -- "$pending"; fi
    if [[ -n $launcher_tmp ]]; then rm -f -- "$launcher_tmp"; fi
}
trap cleanup EXIT

tar -tzf "$stage_archive" > "$work_dir/listing.txt"
if grep -qE '(^/|(^|/)\.\.(/|$))' "$work_dir/listing.txt"; then
    die "archive contains an absolute or parent-relative path"
fi
if ! grep -q '^[^/]\+/bin/umbriel$' "$work_dir/listing.txt"; then
    die "archive does not contain a top-level stage directory with bin/umbriel"
fi

tar -xzf "$stage_archive" -C "$work_dir" --no-same-owner
shopt -s nullglob
stage_dirs=("$work_dir"/*/)
shopt -u nullglob
[[ ${#stage_dirs[@]} -eq 1 ]] || die "expected exactly one top-level directory"
stage_dir="${stage_dirs[0]%/}"

[[ -f "$stage_dir/SHA256SUMS" ]] || die "stage is missing SHA256SUMS"
(
    cd "$stage_dir"
    sha256sum -c SHA256SUMS
) > "$work_dir/checksums.log" || {
    cat "$work_dir/checksums.log" >&2
    die "stage checksum verification failed"
}
cat "$work_dir/checksums.log"

for required in \
    bin/umbriel \
    bin/egl-device-probe \
    lib/libwlroots-0.20.so \
    lib/libdisplay_producer.so \
    tools/native-stage-run.sh \
    tools/native-stage-probe.sh \
    etc/umbriel-native-test.toml
do
    [[ -f "$stage_dir/$required" ]] || die "stage is missing $required"
done

release_id="${archive_sha:0:16}"
release_dir="$destination/releases/$release_id"
mkdir -p "$destination/releases" "$launcher_dir"
pending=$(mktemp -d "$destination/.install.XXXXXX")
if [[ -e $release_dir || -L $release_dir ]]; then
    [[ -d $release_dir && ! -L $release_dir ]] && \
        diff -qr --no-dereference "$stage_dir" "$release_dir" || \
        die "existing release differs from archive: $release_id"
else
    cp -a "$stage_dir" "$pending/release"
    mv -T "$pending/release" "$release_dir"
fi

launcher_tmp=$(mktemp "$launcher_dir/.umbriel-native-session.XXXXXX")
cat > "$launcher_tmp" <<'EOF'
#!/bin/bash
exec /opt/umbriel-native/current/tools/native-stage-run.sh /opt/umbriel-native/current "${1:-native}" "${2:-}"
EOF
chmod 0755 "$launcher_tmp"
mv -Tf "$launcher_tmp" "$launcher_dir/umbriel-native-session"
launcher_tmp=
ln -s "releases/$release_id" "$pending/current"
mv -Tf "$pending/current" "$destination/current"

echo "install-native-stage: installed $release_id"
echo "  destination: $destination/current"
echo "  launcher:    $launcher_dir/umbriel-native-session"
echo "  archive SHA: $archive_sha"
