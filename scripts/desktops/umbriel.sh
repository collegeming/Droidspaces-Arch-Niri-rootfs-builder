#!/usr/bin/env bash
# XRING-O3 Umbriel/umbrielfx candidate desktop profile.
# This is a bring-up profile: it installs the upstream Arch package and keeps
# the verified XRING-O3 Mali environment. Native Anland integration is separate.
set -euo pipefail

source "${ROOTFS_DIR:-}/etc/os-release"

desktop=umbriel
xdg_desktop=umbriel

profile_dir="${DROIDSPACES_DEVICE_PROFILE_DIR:-/usr/local/lib/droidspaces/device}"
profile_file="${XRING_O3_PROFILE_FILE:-${profile_dir}/xring-o3/profile.sh}"
if [[ ! -r "$profile_file" ]]; then
    echo "缺少 XRING-O3 设备档案：$profile_file" >&2
    exit 1
fi
# shellcheck source=../device/xring-o3/profile.sh
source "$profile_file"

configure_environment() {
    local backend="${1:-}"
    local environment_file="${ROOTFS_DIR:-}/etc/environment"
    local temporary_file keys_file assignment key
    local -a assignments=() managed_keys=()

    [[ "$backend" == anland-wayland ]] || {
        echo "$desktop 显示后端无效：$backend" >&2
        return 1
    }
    xring_o3_require_active || return 1

    mapfile -t assignments < <(xring_o3_environment_assignments)
    assignments+=("XDG_CURRENT_DESKTOP=$xdg_desktop" "XDG_SESSION_DESKTOP=$xdg_desktop" \
        "MOZ_DRM_DEVICE=${XRING_O3_DRM_DEVICE}" "MOZ_ENABLE_WAYLAND=1")

    for assignment in "${assignments[@]}"; do
        managed_keys+=("${assignment%%=*}")
    done
    while IFS= read -r key; do
        [[ -n "$key" ]] && managed_keys+=("$key")
    done < <(xring_o3_obsolete_environment_keys)

    touch "$environment_file"
    temporary_file="$(mktemp "${environment_file}.tmp.XXXXXXXX")"
    keys_file="$(mktemp)"
    printf '%s\n' "${managed_keys[@]}" | sort -u > "$keys_file"
    awk -v keys_file="$keys_file" '
        BEGIN {
            while ((getline k < keys_file) > 0) {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", k)
                if (k != "") drop[k] = 1
            }
        }
        {
            line = $0
            for (k in drop) {
                if (line ~ "^[[:space:]]*(export[[:space:]]+)?" k "[[:space:]]*=") next
            }
            print
        }
    ' "$environment_file" > "$temporary_file"
    printf '%s\n' "${assignments[@]}" >> "$temporary_file"
    chmod 0644 "$temporary_file"
    cat "$temporary_file" > "$environment_file"
    rm -f -- "$temporary_file" "$keys_file"
}

install_umbriel_arch() {
    # Arch extra ships Umbriel 1.1.0 with its matching wlroots 0.20 series and
    # the portal. Install the packaged runtime rather than building a private
    # prefix, so the candidate can be reproduced from pacman metadata alone.
    pacman -S --noconfirm --needed \
        umbriel wlroots0.20 xorg-xwayland xdg-desktop-portal-umbriel strace gcc binutils \
        xdg-desktop-portal xdg-desktop-portal-gtk \
        noctalia swaylock wl-clipboard kitty nemo \
        brightnessctl playerctl \
        pipewire pipewire-alsa pipewire-pulse wireplumber upower \
        mesa-utils vulkan-tools vulkan-icd-loader libdrm zstd clinfo dmidecode wayland-utils \
        webkitgtk-6.0 \
        xdg-user-dirs glmark2 vkmark \
        gst-plugins-base gst-plugins-good libcanberra sound-theme-freedesktop \
        noto-fonts noto-fonts-cjk noto-fonts-emoji

    # P0 nested bring-up: private shim + launcher installed outside system
    # libraries. Only the candidate Umbriel process gets LD_PRELOAD.
    install -d -m 0755 /usr/local/libexec/umbriel-p0 /usr/local/share/droidspaces
    gcc -O2 -Wall -Wextra -Werror -fPIC -shared \
        -o /usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so \
        /usr/local/libexec/umbriel-p0/card0-render-node.c
    install -m 0755 /usr/local/libexec/umbriel-p0/umbriel-nested.sh /usr/local/bin/umbriel-nested
    install -m 0755 /usr/local/libexec/umbriel-p0/umbriel-p0-session.sh /usr/local/bin/umbriel-p0-session
    install -m 0644 /usr/local/libexec/umbriel-p0/umbriel-p0.toml /usr/local/share/droidspaces/umbriel-p0.toml
    install -m 0755 /usr/local/libexec/umbriel-p0/umbriel-nested-shell.sh /usr/local/bin/umbriel-nested-shell
    install -m 0644 /usr/local/libexec/umbriel-p0/umbriel-p1.toml /usr/local/share/droidspaces/umbriel-p1.toml
    install -m 0644 /usr/local/libexec/umbriel-p0/umbriel-keybinds.toml /usr/local/share/droidspaces/umbriel-keybinds.toml
}

install_profile() {
    case "$ID:${VERSION_ID:-}" in
        arch:*|archarm:*|archlinux:*) install_umbriel_arch ;;
        *) echo "$desktop 目前只支持 XRING-O3 的 Arch ARM64 候选：$ID $VERSION_ID" >&2; return 1 ;;
    esac
}

case "${1:-install}" in
    install) install_profile ;;
    configure-environment) configure_environment "${2:-}" ;;
    *) echo "$desktop profile 操作无效：$1" >&2; exit 1 ;;
esac
