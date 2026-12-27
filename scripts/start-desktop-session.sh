#!/usr/bin/env bash
set -euo pipefail

config="${DROIDSPACES_DESKTOP_CONFIG:-/etc/droidspaces-desktop.conf}"
[[ -r "$config" ]] || { echo "缺少桌面配置文件：$config" >&2; exit 1; }
source "$config"

case "${DESKTOP:-}:${DISPLAY_BACKEND:-}" in
    none:x11) command_line='exit 0' ;;
    kde:x11) command_line='export DISPLAY="${DISPLAY:-:5}"; exec startplasma-x11' ;;
    # KDE 走 Anland 的 patched KWin：KWin 6.8 需要 RenderDevice，容器只有
    # /dev/dri/card0，因此会话环境必须提供 KWIN_RENDER_NODES。GPU 侧使用发行版
    # Mesa（zink）+ MaliBridge format ICD，不能带 niri 的 kopper Mesa：
    # kopper 26.3 的 EGL 不接受发行版 libgbm 创建的 gbm_device（实测 eglInitialize
    # 段错误）。环境脚本由镜像安装，缺失时退回 /etc/environment。
    kde:anland-wayland)
        kde_gpu_env="${DROIDSPACES_KDE_GPU_ENV:-/usr/local/lib/droidspaces/kde-session-env.sh}"
        if [[ -r "$kde_gpu_env" ]]; then
            # shellcheck source=kde-session-env.sh
            source "$kde_gpu_env"
        fi
        command_line='exec startplasma-wayland'
        ;;
    kde-mobile:anland-wayland) command_line='exec startplasmamobile' ;;
    gnome:anland-wayland) command_line='exec gnome-session --session=gnome' ;;
    # Anland Next 的会话本体就是包内的 anland-session（会话 D-Bus + wayland
    # 链接 + rootless Xwayland + mini-wm），不经过任何桌面环境。用 /usr/bin 下
    # 的系统路径，不依赖用户家目录里的副本；XDG_RUNTIME_DIR 由脚本自己算，
    # systemd 用户管理器不可用时它只告警继续，所以不需要用户级单元先起来。
    anland-next:anland-wayland) command_line='exec /usr/bin/anland-session' ;;
    # niri 会话使用设备上已验证的 kopper + format 组合：会话级环境与 Android host 侧
    # gpu-app-bridge 一致，niri、Xwayland 和 niri 派生的应用都从这套 Mesa/ICD 启动。
    # 未安装 Mali stack 时该脚本不导出任何变量，回退到 /etc/environment。
    niri:anland-wayland)
        session_gpu_env="${XRING_O3_SESSION_GPU_ENV:-/usr/local/lib/droidspaces/device/xring-o3/session-gpu-env.sh}"
        if [[ -r "$session_gpu_env" ]]; then
            # shellcheck source=device/xring-o3/session-gpu-env.sh
            source "$session_gpu_env"
        fi
        command_line='exec /usr/bin/niri-anland'
        ;;
    # Umbriel 候选 rootfs：上游尚无 Anland 输出后端。此阶段由已验证的
    # niri-anland 继续充当外层显示宿主，umbriel-p0-session 在其 Wayland
    # 会话上启动一个带发行版 Mesa zink→MaliBridge 的 nested umbrielfx。
    # 仅用于 P0 能力验证；原生后端完成后再改用直接 exec /usr/bin/umbriel。
    umbriel:anland-wayland)
        session_gpu_env="${XRING_O3_SESSION_GPU_ENV:-/usr/local/lib/droidspaces/device/xring-o3/session-gpu-env.sh}"
        if [[ -r "$session_gpu_env" ]]; then
            # shellcheck source=device/xring-o3/session-gpu-env.sh
            source "$session_gpu_env"
        fi
        command_line='exec /usr/local/bin/umbriel-p0-session'
        ;;
    hyprland:anland-wayland) command_line='exec /usr/bin/hyprland-anland' ;;
    mango:anland-wayland) command_line='exec /usr/bin/mango-anland' ;;
    denial:anland-wayland) command_line='exec /usr/bin/denial-anland' ;;
    *)
        echo "不支持的桌面会话：${DESKTOP:-未设置}/${DISPLAY_BACKEND:-未设置}" >&2
        exit 1
        ;;
esac

if [[ "${DROIDSPACES_SESSION_DRY_RUN:-false}" == true ]]; then
    printf '%s\n' "$command_line"
    exit 0
fi

# Wayland 下剪贴板内容由持有它的进程（wl-copy）提供。上一次会话或测试脚本
# 残留的 wl-copy 会继续占用所有权、把内容覆盖成旧数据，表现为“复制了却粘贴
# 不出来”。进入新会话前清掉本用户的旧 wl-copy：旧进程连接的是上一个
# compositor，已经无法为新会话服务，清理不会丢失当前会话的剪贴板。
pkill -u "$(id -u)" -x wl-copy 2>/dev/null || true

# mb-tray 是 Noctalia GPU 插件的托盘兜底：插件运行时它收到心跳会撤下自己的
# SNI 项，但进程仍然常驻。上一次会话遗留的实例会继续占用 SNI 名字，新会话
# 自启动又拉起一个，表现为托盘里多个 MaliBridge 图标；进入新会话前清掉。
pkill -u "$(id -u)" -x mb-tray 2>/dev/null || true

# 上一次会话的 fcitx5 可能由 D-Bus/systemd 用户实例拉起（没有 WAYLAND_DISPLAY，
# 报 "Failed to open wayland connection"），并占着 org.fcitx.Fcitx5 总线名。
# 新会话由 niri spawn 启动带正确环境的实例，所以先清掉旧进程。fcitx5 收到
# SIGTERM 会先保存状态，多个残留实例叠在一起时会拖住退出，补一次 KILL。
pkill -u "$(id -u)" -x fcitx5 2>/dev/null || true
sleep 1
pkill -9 -u "$(id -u)" -x fcitx5 2>/dev/null || true

# 上一次会话遗留的 Xwayland（被 reparent 到 pid 1）会一直占着 :N 显示号，
# 其中一些已经不再响应 X 握手。新会话里的应用连到这种显示会卡死在 xcb 连接
# （fcitx5 和 Chrome 都踩过），所以在 niri 启动前清掉本用户的旧 Xwayland，
# 并删除对应的 /tmp/.X11-unix 套接字（套接字残留时 Xwayland 会误判“端口占用”）。
pkill -u "$(id -u)" -x Xwayland 2>/dev/null || true
rm -f /tmp/.X11-unix/X* 2>/dev/null || true

# droidspaces 把宿主（Android）的 TMPDIR=/data/local/tmp 继承进来，但这个路径在
# 容器里不存在也建不出来。Chromium 的 ProcessSingleton 在创建临时 socket 目录时
# 直接失败并以 "Failed to create socket directory" 退出，表现为双击图标没反应。
export TMPDIR=/tmp

# 会话总线地址不一定由 pam_systemd 传进来。缺了它，niri spawn 的 fcitx5 无法
# 注册 org.fcitx.Fcitx5（实测表现为 fcitx5-remote 无回复、D-Bus 激活又起第二个
# 实例），所有需要会话总线的服务都会退化成“各自为政”。缺失时按标准路径补上。
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -S "/run/user/$(id -u)/bus" ]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus"
fi

# systemd 用户单元有自己的环境块，不会自动继承这里导出的变量。缺少
# WAYLAND_DISPLAY 时，xdg-desktop-portal-gtk 无法连接合成器、启动即退出
# （status=1/FAILURE），于是 xdg-desktop-portal 没有后端可用，GTK4 的
# @media (prefers-color-scheme) 收不到设置，深色分支永远不生效（实测表现
# 为窗口背景仍是亮色）。在合成器起来之后把这两个变量补进用户环境。
# 用后台等待：此时合成器还没启动，直接 import 会因为服务尚未可达而失败。
(
    for _ in $(seq 1 60); do
        if [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/${WAYLAND_DISPLAY:-wayland-1}" ]; then
            break
        fi
        sleep 1
    done
    systemctl --user import-environment WAYLAND_DISPLAY 2>/dev/null || true
    systemctl --user restart xdg-desktop-portal-gtk 2>/dev/null || true
) >/dev/null 2>&1 &

# 用户自装的 WebKit 应用可能把自己的真实可执行路径写回用户级 desktop 条目，
# 绕过 zc-run 后菜单启动会白屏（Magpie 实测如此）。这里只在用户已经装了
# Magpie 时把它的用户条目恢复成指向 zc-run 的规范文件；没装则整段跳过。
if [ -x /usr/local/bin/fix-magpie-user-desktop ] &&
    [ -d "$HOME/.local/share/applications" ]; then
    /usr/local/bin/fix-magpie-user-desktop --ensure >/dev/null 2>&1 || true
fi

exec /bin/bash -lc "$command_line"
