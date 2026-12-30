#!/usr/bin/env bash
# Install a released Umbriel native-Anland stage + client ICD bundle into the
# current container rootfs. Verifies checksums, prepares a versioned DMA-BUF
# profile, and leaves the running P1/native service untouched.
set -euo pipefail

usage() {
    echo "usage: $0 <umbriel-native-stage-*.tar.gz> <umbriel-linear-icd.tar.gz> [profile-name]" >&2
    exit 2
}

[[ $# -ge 2 && $# -le 3 ]] || usage
stage_archive=$(realpath "$1")
icd_archive=$(realpath "$2")
profile=${3:-zc3}
[[ -f $stage_archive && -f $icd_archive ]] || { echo "missing archive" >&2; exit 1; }
[[ $profile =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]{0,63}$ ]] || { echo "invalid profile name" >&2; exit 1; }

verify_sha() {
    local archive=$1 sha_file=$2
    [[ -f $sha_file ]] || { echo "missing checksum file: $sha_file" >&2; exit 1; }
    (cd "$(dirname "$archive")" && sha256sum -c "$(basename "$sha_file")")
}
verify_sha "$stage_archive" "${stage_archive}.sha256"
verify_sha "$icd_archive" "${icd_archive}.sha256"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/stage" "$work/icd"
tar -xzf "$stage_archive" --no-same-owner -C "$work/stage"
tar -xzf "$icd_archive" --no-same-owner -C "$work/icd"
stage_dirs=("$work"/stage/*/)
[[ ${#stage_dirs[@]} -eq 1 ]] || { echo "stage archive must contain one top-level directory" >&2; exit 1; }
stage=${stage_dirs[0]%/}

stage_sha=$(sha256sum "$stage_archive" | awk '{print $1}')
UMBRIEL_NATIVE_STAGE_SHA256=$stage_sha \
    bash "$stage/deploy/install-native-stage.sh" "$stage_archive"
bash /opt/umbriel-native/current/deploy/install-native-session.sh
bash /opt/umbriel-native/current/deploy/prepare-dmabuf-profile.sh \
    "$stage" "$work/icd" "$profile"

cat <<EOF

Installed profile: /opt/umbriel-native/profiles/$profile
The running desktop was not changed. To activate the native zero-copy session:
  systemctl disable --now desktop-session.service
  install -d -m 0755 /etc/systemd/system/umbriel-native-session.service.d
  install -m 0644 /opt/umbriel-native/profiles/$profile/90-umbriel-dmabuf.conf \\
    /etc/systemd/system/umbriel-native-session.service.d/90-umbriel-dmabuf.conf
  systemctl daemon-reload
  systemctl enable --now umbriel-native-session.service

To return to the P1 nested desktop:
  systemctl disable --now umbriel-native-session.service
  rm -f /etc/systemd/system/umbriel-native-session.service.d/90-umbriel-dmabuf.conf
  systemctl daemon-reload
  systemctl enable --now desktop-session.service
EOF
