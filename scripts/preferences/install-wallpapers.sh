#!/bin/bash
# Fetch the curated wallpapers from collegeming/wallpapers at build time (or
# for a runtime refresh). The builder repository intentionally keeps no copy of
# the wallpaper images; the dedicated wallpaper repository is the single source.
#
# Usage:
#   TARGET="$HOME/图片/Wallpapers" bash install-wallpapers.sh
#   bash install-wallpapers.sh --stage /usr/local/share/droidspaces/wallpapers
#
# Environment:
#   WALLPAPERS_REPO        default collegeming/wallpapers
#   WALLPAPERS_REF         branch, tag or commit; default main
#   WALLPAPERS_SOURCE_DIR  use an already-extracted local repo (tests/offline)
#   GH_MIRROR_PREFIX       mirror prefix; default https://gh-proxy.com/
set -euo pipefail

REPO=${WALLPAPERS_REPO:-collegeming/wallpapers}
REF=${WALLPAPERS_REF:-main}
TARGET=${TARGET:-${HOME:-/home/colle}/图片/Wallpapers}
MODE=install
if [ "${1:-}" = "--stage" ]; then
    [ -n "${2:-}" ] || { echo 'install-wallpapers: --stage needs a directory' >&2; exit 2; }
    MODE=stage
    TARGET=$2
fi

tmpbase=${TMPDIR:-/tmp}
if [ ! -d "$tmpbase" ] || [ ! -w "$tmpbase" ]; then
    tmpbase=$PWD
fi
tmp=$(mktemp -d "$tmpbase/wallpapers.XXXXXX")
cleanup() { rm -rf "$tmp"; }
trap cleanup EXIT

if [ -n "${WALLPAPERS_SOURCE_DIR:-}" ]; then
    SRC=$WALLPAPERS_SOURCE_DIR
    [ -d "$SRC/wallpapers" ] && [ -f "$SRC/manifest.json" ] || {
        echo "install-wallpapers: $SRC is not a collegeming/wallpapers checkout" >&2
        exit 1
    }
else
    archive=$tmp/wallpapers.tar.gz
    downloaded=false
    mirror=${GH_MIRROR_PREFIX:-https://gh-proxy.com/}
    mirror=${mirror%/}
    for url in \
        "$mirror/https://github.com/$REPO/archive/$REF.tar.gz" \
        "https://github.com/$REPO/archive/$REF.tar.gz" \
        "https://codeload.github.com/$REPO/tar.gz/$REF"; do
        if curl -fsSL --retry 2 --retry-delay 2 --max-time 300 -o "$archive" "$url"; then
            if tar -tzf "$archive" >/dev/null 2>&1; then
                downloaded=true
                break
            fi
        fi
        echo "install-wallpapers: download failed, trying next source: $url" >&2
    done
    [ "$downloaded" = true ] || { echo "install-wallpapers: cannot download $REPO@$REF" >&2; exit 1; }
    mkdir -p "$tmp/src"
    tar -xzf "$archive" -C "$tmp/src"
    SRC=$(find "$tmp/src" -mindepth 1 -maxdepth 1 -type d | head -n 1)
    [ -n "$SRC" ] && [ -d "$SRC/wallpapers" ] && [ -f "$SRC/manifest.json" ] || {
        echo "install-wallpapers: archive has no wallpapers/ or manifest.json" >&2
        exit 1
    }
fi

# manifest.json is authoritative: verify the count and the default wallpaper
# before touching the destination. Do not invent a second manifest here.
expected=$(grep -o '"count"[[:space:]]*:[[:space:]]*[0-9]\+' "$SRC/manifest.json" | head -n 1 | grep -o '[0-9]\+' || true)
[ -n "$expected" ] || { echo 'install-wallpapers: manifest has no count' >&2; exit 1; }
mapfile -t files < <(find "$SRC/wallpapers" -type f \
    \( -iname '*.webp' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) | sort)
[ "${#files[@]}" -eq "$expected" ] || {
    echo "install-wallpapers: manifest says $expected wallpapers, found ${#files[@]}" >&2
    exit 1
}
default_ok=false
for f in "${files[@]}"; do
    [ "${f##*/}" = fuji_evening.webp ] && default_ok=true
done
[ "$default_ok" = true ] || { echo 'install-wallpapers: default wallpaper fuji_evening.webp missing' >&2; exit 1; }

if [ "$MODE" = stage ]; then
    rm -rf -- "$TARGET"
    mkdir -p -- "$TARGET"
fi
mkdir -p -- "$TARGET"
for f in "${files[@]}"; do
    cp -f "$f" "$TARGET/${f##*/}"
done
if [ "$MODE" = stage ]; then
    printf 'install-wallpapers: staged %s files from %s@%s into %s\n' "${#files[@]}" "$REPO" "$REF" "$TARGET"
else
    printf 'install-wallpapers: installed %s files into %s\n' "${#files[@]}" "$TARGET"
fi
