#!/usr/bin/env bash
# Install the opt-in native Anland Umbriel launcher, unit and config into a rootfs.
# The service is neither started nor enabled; desktop-session.service stays default.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="${ROOTFS_DIR:-}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --root)
            [[ -n "${2:-}" ]] || { echo "usage: $0 [--root <rootfs-dir>]" >&2; exit 2; }
            root="$2"
            shift 2
            ;;
        *)
            echo "install-native-session: unknown option: $1" >&2
            exit 2
            ;;
    esac
done
root="${root%/}"

keys="$here/umbriel-keybinds.toml"
if [[ ! -f "$keys" && ${here##*/} == native && -f "$here/../umbriel-keybinds.toml" ]]; then
    keys="$here/../umbriel-keybinds.toml"
fi
[[ -f "$keys" ]] || { echo "install-native-session: missing $keys" >&2; exit 1; }
for name in umbriel-native-desktop umbriel-native-session.service umbriel-native-desktop.toml 60-arch-umbriel.conf; do
    [[ -f "$here/$name" ]] || { echo "install-native-session: missing $here/$name" >&2; exit 1; }
done

shared="$root/usr/local/share/droidspaces/umbriel-keybinds.toml"
# P1 also requires this file. Do not silently change its behaviour on rollback.
if [[ -L $shared ]] || { [[ -e $shared ]] && ! cmp -s "$keys" "$shared"; }; then
    echo "install-native-session: conflicting P1 keybindings at $shared; reconcile before installing" >&2
    exit 1
fi
if [[ ! -e $shared ]]; then
    install -Dm0644 "$keys" "$shared"
fi
install -Dm0755 "$here/umbriel-native-desktop" "$root/usr/local/bin/umbriel-native-desktop"
install -Dm0644 "$here/umbriel-native-session.service" "$root/etc/systemd/system/umbriel-native-session.service"
install -Dm0644 "$here/umbriel-native-desktop.toml" "$root/etc/umbriel-native-desktop.toml"
dropin="$root/etc/systemd/system/umbriel-native-session.service.d/60-arch-umbriel.conf"
if [[ ! -e $dropin && ! -L $dropin ]]; then
    install -Dm0644 "$here/60-arch-umbriel.conf" "$dropin"
fi

if [[ -z "$root" && -d /run/systemd/system ]]; then
    systemctl daemon-reload
fi

echo "install-native-session: installed launcher, unit and config under ${root:-/}"
echo "  start:    systemctl start umbriel-native-session.service"
echo "  rollback: systemctl stop umbriel-native-session.service; systemctl start desktop-session.service"
