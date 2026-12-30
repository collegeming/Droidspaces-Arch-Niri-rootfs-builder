# XRING-O3 三系统复刻部署（Arch+Umbriel、Arch+niri、Fedora+KDE）

本文面向另一台 **小米平板 9 Pro Max（M367FC / XRING-O3 / Android 17 / Mali-G2-Ultra-NX）**，从零部署本仓库发布的三种 rootfs。统一前提只写一次，三种系统的差异放在后面的分节。

## 0. 版本矩阵

| 组件 | 版本/位置 | 说明 |
| --- | --- | --- |
| 设备 | 小米平板 9 Pro Max，M367FC，XRING-O3，Android 17 | `/dev/mali0`、`/dev/dri/card0`，无 `renderD*` |
| Root | KernelSU + lkm4ctr **4.0.5** + CVE-2026-98260 临时 root | 重启后重新获取 root、加载 LKM |
| Droidspaces | **7.6.0** | 设备实测 `droidspaces version` 为 `v7.6.0`，`droidspaces check --json` 的 `requirements_met=1` |
| Anland | 上游 **5.24**（`Anland-v5.24.apk` + `anland-daemon.zip`） | 本仓库不修改 Anland 本体，也不发布自编译 APK |
| 宿主 MaliBridge | `xring-o3-mali-host-2026.11.08-2`（host bundle 或同版本 KSU zip） | 来自 [`xring-o3-droidspaces-package`](https://github.com/collegeming/xring-o3-droidspaces-package/releases/tag/xring-o3-mali-host-2026.11.08-2) |
| Mali 栈 | `2026.11.12-v1` | 由 rootfs 构建时安装，或从 xring Release 下载 |
| 原生 Umbriel 依赖 | wlroots `0.20.3`、Umbriel `v1.1.0`、xring kit `c3a4ea4a…` | 由 `umbriel-native-anland-build.yml` 固定并构建 |

Mali 栈固定地址：

```text
https://github.com/collegeming/xring-o3-droidspaces-package/releases/download/xring-o3-mali-stack-2026.11.12/xring-o3-mali-stack-2026.11.12-v1.tar.zst
SHA-256: b628b688ccd287a4d7c953c4ae93743b9a79d4e0e6f1cdaac15a2f7e047d3e06
```

## 1. 统一前提（三套系统都相同）

### 1.1 临时 root、KernelSU 与 lkm4ctr

1. 用 CVE-2026-98260 取得临时 root；不刷 boot、不加内核模块、不解锁 bootloader。重启后 root 失效。
2. 安装 KernelSU 与 lkm4ctr 4.0.5 模块并加载。检查：
   ```sh
   adb shell su -c id
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces check --json'
   ```
   输出中应有 `"version":"7.6.0"` 与 `"requirements_met":1`。
3. 安装 Droidspaces **7.6.0** APK；CLI 位于 `/data/local/Droidspaces/bin/droidspaces`，不在默认 `PATH`。

### 1.2 Anland 与宿主 MaliBridge

1. 安装上游 Anland 5.24 的 Android APK 与 daemon，启动一次，确认出现 `/data/local/Droidspaces/Net/anland-*.sock`。
2. 安装宿主 MaliBridge 包：
   - 下载 `xring-o3-mali-host-2026.11.08-2.tar.zst` 解压后，用其中的 `install-host.sh --bundle ...` 安装；或
   - 在 KernelSU 中安装 `xring-o3-mali-host-ksu-2026.11.08-2.zip`（模块方式）。
3. 编辑 `/data/local/tmp/xring-o3-host/host.env`（或安装时生成的默认值），把 `CTR`、`ROOTFS`、`ANLAND_LINK` 改成实际容器名。例如：
   ```ini
   CTR=Arch-Umbriel
   ROOTFS=/data/local/Droidspaces/Containers/Arch-Umbriel/rootfs
   ANLAND_LINK=/data/local/tmp/Arch-Umbriel-display.sock
   ```
   三套系统分别使用不同容器名，不要共用同一个 rootfs 路径。
4. 启动并校验：
   ```sh
   adb shell su -c 'sh /data/local/tmp/xring-o3-host/start-bridge.sh'
   adb shell su -c 'sh /data/local/tmp/xring-o3-host/anland-link.sh'
   adb shell su -c 'sh /data/local/tmp/xring-o3-host/verify-host.sh'
   ```
   `verify-host.sh` 在容器未启动时会提示容器相关项，这是正常的；先完成下一节的容器创建。

### 1.3 容器配置与显示窗口

在 Droidspaces 中创建容器并导入对应 rootfs 归档。容器配置至少包含：

```ini
enable_anland=1
enable_gpu_mode=1
bind_mounts=/dev/dma_heap:/dev/dma_heap
```

Droidspaces 会把 Anland 显示 socket 挂载到容器内 `/run/display.sock`；若手工配置，把 `$ANLAND_LINK` 绑定到 `/run/display.sock`，并且**先刷新别名再创建/重启容器**。同一时间只能有一个容器上屏。

启动容器后，在 Android 前台打开对应窗口：

```sh
adb shell am start -W --user 0 -a android.intent.action.MAIN -f 0x18080000 \
  -n com.anland.consumer/.SecondaryActivity \
  --es socket_path /data/local/tmp/Arch-Umbriel-display.sock \
  --es window_name Arch-Umbriel
```

把 socket 路径和窗口名替换为当前容器。Anland 窗口在前台后，容器内的 `desktop-session.service` 才能把输出提交到屏幕。

## 2. 获取 Release 并校验

在 Actions 运行 **构建 XRING-O3 三系统 RootFS 并发布**，`build_scope=all`。发布后从同一个 Release 下载：

- `Arch-Umbriel-Droidspaces-rootfs-aarch64-<version>.tar.xz`（及 `.sha256`）
- `Arch-Niri-Droidspaces-rootfs-aarch64-<version>.tar.xz`（及 `.sha256`）
- `Fedora-KDE-Droidspaces-rootfs-aarch64-<version>.tar.xz`（及 `.sha256`）
- `umbriel-native-stage-<run_id>.tar.gz`（及 `.sha256`）
- `umbriel-linear-icd.tar.gz`（及 `.sha256`）
- `install-umbriel-native-release.sh`、`SHA256SUMS`、`xring-o3-deploy.md`

校验：

```sh
sha256sum -c SHA256SUMS
for f in *.tar.xz; do xz -t "$f"; done
```

## 3. 三种系统分别部署

### 3.1 Arch + niri/Noctalia

1. 用 Droidspaces 创建 `Arch-Niri` 容器，导入 `Arch-Niri-Droidspaces-rootfs-*.tar.xz`，写入第 1.3 节配置（`CTR=Arch-Niri`）。
2. 启动容器，刷新并启动宿主 bridge，打开 Anland consumer 窗口。
3. 默认由 `desktop-session.service` 启动 `niri-anland` 和 Noctalia。检查：
   ```sh
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces -n Arch-Niri run -- systemctl status desktop-session'
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces -n Arch-Niri run -- niri msg outputs'
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces -n Arch-Niri run -- runuser -u colle -- mbctl status'
   ```
4. 这是长期验证路径；偏好由 `apply-preferences.sh` 写入。不要同时启动其他容器的显示会话。

### 3.2 Arch + Umbriel/Noctalia

#### 第一步：P1 嵌套桌面（默认，先保证可用）

1. 创建 `Arch-Umbriel` 容器，导入 `Arch-Umbriel-Droidspaces-rootfs-*.tar.xz`，写入第 1.3 节配置。
2. 启动容器并打开 Anland 窗口。默认 `desktop-session.service` 启动外层 `niri-anland` + 内层 P1 嵌套 Umbriel/Noctalia；此时内层是软件呈现 workaround，用于首次可用和回退。
3. 检查：
   ```sh
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces -n Arch-Umbriel run -- systemctl status desktop-session'
   ```
   看到壁纸、顶栏和半屏终端后，再决定是否切换到原生零拷贝。

#### 第二步：安装原生 Anland 零拷贝 stage（可选，推荐）

把 Release 中的以下文件复制到容器内 `/root/`：

- `umbriel-native-stage-<run_id>.tar.gz` 与 `.sha256`
- `umbriel-linear-icd.tar.gz` 与 `.sha256`
- `install-umbriel-native-release.sh`

在容器内以 root 执行（不会自动切换当前桌面）：

```bash
cd /root
bash install-umbriel-native-release.sh \
  umbriel-native-stage-<run_id>.tar.gz \
  umbriel-linear-icd.tar.gz \
  zc3
```

脚本会校验 SHA-256、安装 stage 与会话单元、生成独立 `/opt/umbriel-native/profiles/zc3/`，并打印后续切换命令。若脚本不存在，也可手动依次执行：

```bash
UMBRIEL_NATIVE_STAGE_SHA256=<stage-sha256> \
  bash <stage-dir>/deploy/install-native-stage.sh <stage-archive>
bash /opt/umbriel-native/current/deploy/install-native-session.sh
bash /opt/umbriel-native/current/deploy/prepare-dmabuf-profile.sh \
  <stage-dir> <icd-dir> zc3
```

#### 第三步：切换到 `zc3` 原生桌面

保存工作，保持 Anland consumer 在前台。在容器内以 root 执行：

```bash
systemctl disable --now desktop-session.service
install -d -m 0755 /etc/systemd/system/umbriel-native-session.service.d
install -m 0644 /opt/umbriel-native/profiles/zc3/90-umbriel-dmabuf.conf \
  /etc/systemd/system/umbriel-native-session.service.d/90-umbriel-dmabuf.conf
systemctl daemon-reload
systemctl enable --now umbriel-native-session.service
```

`install-native-session.sh` 在 drop-in 不存在时会安装 `60-arch-umbriel.conf`，使原生服务与 `desktop-session.service` 互斥。启动后检查：

```bash
systemctl status umbriel-native-session.service
runuser -u colle -- env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 \
  umbriel outputs --json
runuser -u colle -- mbctl status
```

`ANLAND-1` 应启用、缩放 2.0、提交计数持续增长；Noctalia 和 kitty 应在 `mbctl status` 中出现。首次连接最多等待约 120 秒，`active` 不等于已出图，以实际画面和提交计数为准。

#### 回退

```bash
systemctl disable --now umbriel-native-session.service
rm -f /etc/systemd/system/umbriel-native-session.service.d/90-umbriel-dmabuf.conf
systemctl daemon-reload
systemctl enable --now desktop-session.service
```

旧 P1 配置、旧 stage 目录和用户偏好保留。切换前先保存工作并退出应用。

### 3.3 Fedora 45 + KDE

1. 创建 `Fedora-KDE` 容器，导入 `Fedora-KDE-Droidspaces-rootfs-*.tar.xz`，写入第 1.3 节配置。
2. 构建 rootfs 前确认 `anland-kde-packages` Release 存在 `fedora45` 资产；rootfs 内已安装 patched KWin。
3. 启动容器并打开 Anland consumer 窗口。`desktop-session.service` 启动 `startplasma-wayland`，KWin 通过 `kde-session-env.sh` 使用 `/dev/dri/card0`、发行版 Mesa + zink + MaliBridge format ICD。
4. 检查：
   ```sh
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces -n Fedora-KDE run -- systemctl status desktop-session'
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces -n Fedora-KDE run -- rpm -q kwin'
   adb shell su -c '/data/local/Droidspaces/bin/droidspaces -n Fedora-KDE run -- journalctl -b -u desktop-session | grep -i "anland\\|egl\\|gl"'
   ```
   `rpm -q kwin` 应带 `.anland` 发行号；不要在容器内升级 `kwin*`，否则会覆盖 Anland 后端。需要升级 KWin 时先重建 `anland-kde-packages` Release 和 rootfs。

## 4. 通用验收与排查

```sh
# 容器内
systemctl status desktop-session
readlink -f /opt/mali-stack/current
runuser -u colle -- mbctl status
vulkaninfo --summary | grep -i -A2 Mali
wayland-info | grep -A2 zwp_linux_dmabuf_v1
```

- 黑屏/无输出：检查宿主 `start-bridge.sh`、`anland-link.sh`、`verify-host.sh`，再检查 Anland consumer 是否在前台、`/run/display.sock` 是否指向活跃 socket。
- 只有软件渲染：确认容器配置 `enable_gpu_mode=1`、Mali 栈已安装、`/dev/dri/card0` 存在；不要创建 `renderD128`。
- 原生 Umbriel 起不来：先回退到 `desktop-session.service`（P1），查看 `/tmp/umbriel-native-session.log`，确认 stage 与 ICD 的 SHA-256 和 profile 名称。
- 三套容器不要同时运行显示会话；切换时先停旧容器会话，刷新 `anland-link.sh`，再启动新容器。
- 设备重启后：重新获取临时 root、加载 lkm4ctr、启动 bridge、刷新别名、启动容器并打开 Anland 窗口。
