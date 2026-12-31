# Droidspaces Arch + Noctalia / Fedora + KDE RootFS 构建（XRING-O3）

本仓库原名 `Droidspaces-Arch-Niri-rootfs-builder`，现已更名为 **`Droidspaces-Arch-Noctalia-rootfs-builder`**；GitHub 旧地址会自动重定向。默认分支仍为 `xring-o3-mali`。

为 **小米平板 9 Pro Max（M367FC / XRING-O3 / Android 17 / Mali-G2-Ultra-NX MC16）** 构建可直接导入 Droidspaces 的 ARM64 rootfs，目前支持三种系统：

| 系统 | 桌面 | 默认会话 | 定位 |
| --- | --- | --- | --- |
| **Arch Linux** | **Umbriel + Noctalia** | 原生 Anland 零拷贝（无 niri）；Release 另附可重装的 stage/ICD | 已完成原生 `zc3` 真机验收 |
| **Arch Linux** | **niri + Noctalia** | `niri-anland` | 长期验证路径 |
| **Fedora 45** | **KDE Plasma 6.8** | Anland patched KWin | Fedora 新系统与 MaliBridge 适配路径 |

三条路径共用同一套 XRING-O3 Mali 栈（Mesa + `libvulkan_droidbridge` ICD + `libgbm` 垫片 + `zc-run`/`mbctl`）、设备档案、`desktop-session` 编排和偏好设置机制。

> **GPU / 零拷贝基线**：修改会话环境、`zc-run`、应用 wrapper、Mali 栈或 systemd 会话单元前，先读 [`docs/gpu-zero-copy.md`](docs/gpu-zero-copy.md)。Arch + Umbriel 的原生 Anland 后端、补丁和部署方式见 [`docs/umbriel-candidate.md`](docs/umbriel-candidate.md) 与 [`scripts/umbriel/native/README.md`](scripts/umbriel/native/README.md)。

## 0. 设备统一前提（三种系统相同）

本仓库只产出容器 rootfs。设备侧需先完成下列准备；这些步骤不属于 rootfs 构建流水线。

### 0.1 临时 root 与内核能力

1. 用 **CVE-2026-98260** 取得临时 root；不刷 boot、不加内核模块、不解锁 bootloader。设备重启后临时 root 失效，需要重新执行。
2. 安装 **KernelSU** 并加载 **lkm4ctr**（如 4.0.5）的 KSU 模块，补齐 Droidspaces 所需的 LKM 能力。
3. 检查：`adb shell su -c id` 为 root，且 `/data/local/Droidspaces/bin/droidspaces check --json` 的 `requirements_met` 为 `1`。
4. 安装 **Droidspaces 7.6.0**（当前设备实测版本；`droidspaces version` 显示 `v7.6.0`）；后续命令使用 `/data/local/Droidspaces/bin/droidspaces`（不在默认 `PATH`）。

### 0.2 宿主显示链

1. 安装 **Anland 5.24 上游版**：Android APK（`Anland-v5.24.apk`）与 daemon（`anland-daemon.zip`），启动一次，确认出现 `/data/local/Droidspaces/Net/anland-*.sock`。本仓库**不修改 Anland 本体**，也不发布自编译 APK。
2. 从配套仓库 [`collegeming/xring-o3-droidspaces-package`](https://github.com/collegeming/xring-o3-droidspaces-package) 的 `xring-o3-mali-host-2026.11.08-2` Release 安装宿主 MaliBridge 包，或安装同版本 KSU 模块 `xring-o3-mali-host-ksu-2026.11.08-2.zip`。
3. 确认设备为 `/dev/mali0`、`/dev/dri/card0`，且没有 `renderD*`。
4. 启动并检查：
   ```sh
   adb shell su -c 'sh /data/local/tmp/xring-o3-host/start-bridge.sh'
   adb shell su -c 'sh /data/local/tmp/xring-o3-host/anland-link.sh'
   adb shell su -c 'sh /data/local/tmp/xring-o3-host/verify-host.sh'
   ```
   修改 `host.env` 的 `CTR`、`ROOTFS`、`ANLAND_LINK` 以匹配实际容器名；同一时间只能有一个容器上屏。

### 0.3 Mali 栈与容器配置

- 固定使用 Mali 栈 **`2026.11.12-v1`**：
  - URL：`https://github.com/collegeming/xring-o3-droidspaces-package/releases/download/xring-o3-mali-stack-2026.11.12/xring-o3-mali-stack-2026.11.12-v1.tar.zst`
  - SHA-256：`b628b688ccd287a4d7c953c4ae93743b9a79d4e0e6f1cdaac15a2f7e047d3e06`
- 容器配置至少包含：
  ```ini
  enable_anland=1
  enable_gpu_mode=1
  bind_mounts=/dev/dma_heap:/dev/dma_heap
  ```
  Droidspaces 会将 Anland 显示 socket 挂载为容器内 `/run/display.sock`；手动配置时把 `$ANLAND_LINK` 绑定到 `/run/display.sock`，并且先刷新别名再创建/重启容器。
- 启动容器后，Android 前台用 Anland consumer 打开窗口：
  ```sh
  adb shell am start -W --user 0 -a android.intent.action.MAIN -f 0x18080000 \
    -n com.anland.consumer/.SecondaryActivity \
    --es socket_path /data/local/tmp/<CTR>-display.sock \
    --es window_name <CTR>
  ```
- 桌面启动后若长时间黑屏，先检查宿主 `start-bridge.sh`、`anland-link.sh`、`verify-host.sh` 与容器 `desktop-session` 日志，再检查是否同时启动了两个显示生产者。

详细的三系统分步部署见 [`docs/xring-o3-deploy.md`](docs/xring-o3-deploy.md)。

## 1. 三种系统的产物

| 系统 | 归档名 | 桌面/显示链 | 附加资产 |
| --- | --- | --- | --- |
| Arch + Umbriel/Noctalia | `Arch-Umbriel-Droidspaces-rootfs-aarch64-<version>.tar.xz` | **纯原生 Anland**：不安装 niri-anland/niri，默认 `umbriel-native-session.service` + `zc3` profile；显示链直达 `ANLAND-1` | `umbriel-native-stage-*.tar.gz`、`umbriel-linear-icd.tar.gz`、`install-umbriel-native-release.sh` |
| Arch + niri/Noctalia | `Arch-Niri-Droidspaces-rootfs-aarch64-<version>.tar.xz` | `niri-anland` + Noctalia | 无 |
| Fedora 45 + KDE | `Fedora-KDE-Droidspaces-rootfs-aarch64-<version>.tar.xz` | `startplasma-wayland` + Anland patched KWin 6.8 | 无 |

### Arch + Umbriel 的纯原生实现

- `patches/umbriel-native/` 提供 wlroots 0.20.3 的 Anland 输出后端、Umbriel 补丁和 MaliBridge 零拷贝补丁；`umbriel-native-anland-build.yml` 在 ARM64 CI 中构建 `umbriel-native-stage-*.tar.gz` 与 `umbriel-linear-icd.tar.gz`。
- 三系统工作流先构建原生 stage/ICD，再把它们嵌入 Arch+Umbriel rootfs，生成独立 `zc3` profile，禁用并移除 P1 的 `desktop-session.service`，默认启用 `umbriel-native-session.service`。**镜像中不安装 niri-anland/niri**，显示链为 Umbriel Anland 后端直达 `ANLAND-1`。
- Release 仍附带 stage、ICD 和 `install-umbriel-native-release.sh`，用于手动升级、修复或给已有 rootfs 加装独立 profile；安装器不会自动切换运行中的会话。
- 旧的 P1 嵌套 rootfs（外层 niri-anland + 内层软件渲染 Umbriel）只保留在独立手动工作流 `build-umbriel-rootfs.yml` 作为回退/调试，不再进入三系统 Release。

## 2. 构建工作流与 Release

### 2.1 三系统统一构建（推荐）

入口：`.github/workflows/build-xring-o3-release.yml`（Actions → **构建 XRING-O3 三系统 RootFS 并发布**）。

| 输入 | 说明 |
| --- | --- |
| `build_scope` | `all`、`arch-umbriel`、`arch-niri`、`fedora-kde` |
| `image_version` | 写入归档文件名与 Release 标签；已存在同名 Release 时失败，需换新值 |
| `custom_username` | 桌面用户，默认 `colle`（UID 1000） |
| `desktop_autostart` / `apply_preferences` / `enable_fcitx5` | 桌面偏好开关 |
| `publish_release` | 发布为一个包含所选系统的 GitHub Release |
| `mark_latest` | 发布后标记为 Latest |

`all` 会并行构建三套 rootfs 和 Umbriel 原生 stage/ICD，并在同一个 Release 中提供全部归档、`SHA256SUMS`、独立安装脚本和部署说明。`publish_release=false` 时仍会生成汇总 artifact，方便先验收。

### 2.2 单系统与手动工作流

- `build-rootfs-releases.yml` / `build-rootfs-releases-en.yml`：通用单系统构建，`desktop` 选择中已包含 `Umbriel`（该入口的 Umbriel 是 P1 回退构建）；`device_profile=xring-o3` 时只接受 Arch+niri、Arch+umbriel、Fedora-45+kde。要构建纯原生无 niri 的 Arch+Umbriel，请使用三系统统一工作流。
- `build-umbriel-rootfs.yml`：只构建旧的 P1 嵌套 Umbriel rootfs（含 niri-anland，用于回退/调试），不进入三系统 Release。
- `umbriel-native-anland-build.yml`：构建原生 Anland 后端桌面 stage 与零拷贝客户端 ICD；可手动运行，也被三系统工作流调用。
- `build-anland-kde-packages.yml`：从 Fedora 45 KWin SRPM 构建 Anland patched KWin RPM，发布到版本化 Release `anland-kde-packages-20261230`；Fedora rootfs 构建会读取该 Release。

固定上游版本：wlroots `0.20.3`（`4748d7d6…`）、Umbriel `v1.1.0`（`612abd99…`）、Anland `5.24`（`715e8e08…`）、xring kit `c3a4ea4a…`。rootfs 构建使用滚动软件源，同一提交重建不保证逐字节相同；发布包以各自 SHA-256 为准。

## 3. 主要改动与仓库结构

### 3.1 Umbriel 路径

- `scripts/desktops/umbriel.sh`：安装 Arch 发行版 `umbriel 1.1.0`、`wlroots0.20`、portal、Noctalia、输入法、字体和工具。
- `patches/umbriel-native/`：wlroots 外部 swapchain 与 Anland 后端、Umbriel backend manager/EGL/SDR8/输入/剪贴板/帧调度补丁、MaliBridge format-capacity、LINEAR 共享图像和 WSI 监听器修复；`anland-wlroots/` 是新增后端源码（不是标准 `.patch` 文件）。
- `scripts/umbriel/native/`：stage 安装器、会话安装器、独立 DMA-BUF profile 生成器、零拷贝客户端安装脚本和 systemd 单元。
- 这些 Umbriel 补丁与 MaliBridge 补丁**只在 builder 仓库维护**，随 rootfs/Release 打包，不放入 xring 仓库的 `patches/` 索引；xring 仓库仍负责宿主脚本、Mali 栈 bundle 和 niri 软件包。

### 3.2 niri 与 Fedora KDE 路径

- niri 继续使用 xring 的 `anland-niri-packages`、`session-gpu-env.sh`、`zc-run` 和 Noctalia GPU 插件；builder 负责 rootfs 安装、偏好、桌面条目包装和验收。
- Fedora 45 使用发行版 Mesa + zink + MaliBridge format ICD，不加载 kopper Mesa；`scripts/kde-session-env.sh` 设置 `KWIN_RENDER_NODES=/dev/dri/card0`，`scripts/desktops/kde.sh` 安装 Plasma 6.8 组件，`scripts/configure-fedora-kde.sh` 固化终端、输入法、浏览器和偏好。
- Fedora KDE 的 KWin 来自 `anland-kde-packages-20261230` Release；`.github/kde/kwin-fedora45.patch` 是上游 Anland KWin 补丁针对 Fedora 45 的适配版本。升级 KWin 时使用新的版本化标签重新构建 Release 和 rootfs。

### 3.3 仓库结构

| 路径 | 内容 |
| --- | --- |
| `Arch.Dockerfile` / `Fedora-45.Dockerfile` | Arch（niri/Umbriel）与 Fedora 45（KDE）rootfs 构建 |
| `scripts/desktops/` | `niri.sh`、`umbriel.sh`、`kde.sh` 等桌面安装脚本 |
| `scripts/configure-desktop.sh` | 桌面会话、niri/Umbriel 输出与 KDE 输出缩放配置 |
| `scripts/start-desktop-session.sh` | niri / Umbriel P1 / KDE 会话启动 |
| `scripts/kde-session-env.sh` | KDE 会话 GPU 环境（card0 + 发行版 Mesa + format ICD） |
| `scripts/configure-fedora-kde.sh` | Fedora KDE 偏好与启动器固化 |
| `scripts/preferences/` | 偏好资产与 `apply-preferences.sh`（Arch/niri/Umbriel） |
| `scripts/umbriel/native/` | Umbriel 原生 stage/ICD 部署、DMA-BUF profile、systemd 单元 |
| `patches/umbriel-native/` | wlroots/Umbriel/MaliBridge 补丁与新增 Anland 后端源码 |
| `.github/workflows/build-xring-o3-release.yml` | 三系统统一构建与 Release |
| `.github/workflows/umbriel-native-anland-build.yml` | 原生 Anland 桌面与零拷贝 ICD 构建 |
| `.github/workflows/build-anland-kde-packages.yml` | Fedora 45 patched KWin 构建 |
| `.github/kde/` | KWin Fedora 45 补丁与构建说明 |
| `docs/xring-o3-deploy.md` | 新设备复刻三种系统的统一前提与分步操作 |
| `docs/umbriel-preferences.md` | Umbriel 偏好迁移与同步记录 |
| `docs/gpu-zero-copy.md` | GPU/零拷贝基线、应用矩阵与硬规则 |

## 4. 偏好设置怎么处理

偏好资产集中在 `scripts/preferences/assets/`，由 `scripts/preferences/apply-preferences.sh` 在 rootfs 构建末尾应用（`APPLY_PREFERENCES=true`）。Arch + niri 与 Arch + Umbriel 共用同一套资产，但 Umbriel 额外有 TOML 偏好层；Fedora KDE 走独立的 `configure-fedora-kde.sh`。

### 4.1 Umbriel 的两层 TOML 偏好

| 层 | 文件 | 行为 |
| --- | --- | --- |
| 受管片段 | `/usr/local/share/droidspaces/umbriel-preferences.toml`（来自 `assets/umbriel/preferences.toml`） | 每次构建按模板重写；包含外观、输入、窗口/层规则和默认半屏布局 |
| 用户覆盖 | `~/.config/umbriel/preferences.toml`（模板 `assets/umbriel/user-preferences.toml`） | 文件不存在时才生成注释模板；已有内容保留，不覆盖用户修改 |

原生 profile 按“受管片段 → 用户覆盖”的 `[include.optional]` 顺序加载，用户层可覆盖同名键；P1 回退模板也使用同一加载链。受管片段默认包含：

```toml
[layout.scrolling]
default_extent_fraction = 0.5
center_underfull_strip = true
center_focused = "never"

[input]
tiled_edge_resize = true
```

因此新 rootfs 默认就是半屏平铺，并支持拖动平铺窗口边缘调整宽度；需要个人宽度或开关时，在用户文件写同名键即可。构建时 `step_umbriel` 会用 `umbriel config validate` 校验组合配置，校验失败会回滚受管片段；纯原生构建随后再校验 `zc3` 的 `desktop.toml`。

### 4.2 从 niri 同步到 Umbriel 的偏好

以下改动已在设备 `Arch-Niri` 容器中调整、同步到 `Arch-Umbriel`，并已固化进 builder 资产：

- **Noctalia 动态取色**：`assets/noctalia/settings.toml` 合并了顶栏 `network_tx`/`network_rx`、`source=wallpaper`、`m3-content`、`sync_color_scheme=true`、默认/各输出壁纸和 `anland-0`/`WL-1`/`ANLAND-1` 锁屏控件；`assets/noctalia/theme-dynamic.toml` 启用 Nyxuri 模板。
- **壁纸驱动的深/浅色模式**：Noctalia 内置 `mode="auto"` 按 `[location]` 的日出日落切换，不读取壁纸明暗；默认 `mode="dark"`，并通过 `noctalia-wallpaper-mode` hook（`started` / `wallpaper_changed`）用 ffmpeg 采样当前壁纸平均亮度，低于 0.50 切 dark、否则 light，避免纯黑壁纸仍显示浅色界面。
- **Noctalia 面板统一吸附**：六个外壳面板 `launcher`、`clipboard`、`control_center`、`wallpaper`、`session`、`polkit` 的 `*_placement` 全部设为 `attached`，`floating_offset=0`、`transparency_mode="glass"`；Mali GPU 内存管理插件的 `budget_placement="attached"`。同一组值同时写入 `config.toml` 基础模板和 `settings.toml` 覆盖模板，Niri 与 Umbriel 共用；`settings_window_translucent=false`。设置窗口是普通应用窗口，不是 layer 面板，无法吸附到顶栏。
- **Umbriel Companion 插件**：Noctalia 官方 `noctalia/umbriel-companion` v1.4.1（MIT，plugin API 54）的完整目录固化在 `scripts/preferences/assets/noctalia/plugins/umbriel-companion/`，由 `apply-preferences.sh` 离线安装到 `~/.local/share/noctalia/plugins/umbriel-companion/`（本地插件目录，优先级高于官方源）。`settings.toml` 的 `[plugins].enabled` 加入该插件，`bar.default.end` 在 `wallpaper` 后加入 `bar`，并设 `[widget.bar] type = "noctalia/umbriel-companion:bar"`：顶栏显示当前工作区布局或子映射的图标/名称，点击打开吸附的布局与窗口面板，滚轮可切换布局；在非 Umbriel 会话中插件自动隐藏。上游：<https://github.com/noctalia-dev/official-plugins/tree/main/umbriel-companion>。
- **输入与截图键**：保持交接中的 F1 区域截图、F3 剪贴板贴图逻辑。`scripts/configure-mark-shot.sh` 同时为 Arch-Niri 和 Arch-Umbriel 安装 `mark-shot-bin`；`scripts/umbriel/umbriel-keybinds.toml` 增加 `F1 -> spawn /usr/bin/mark-shot` 与 `F3 -> spawn /usr/bin/mark-shot --pin-clipboard`。这两个键由 `Gold_Keyboardremaps` 的 Anland 方案把顶排映射为 F1–F12 后送入容器，Fn 层系统键经 `android_mapping` 的 `Xiaomi Keyboard SysKeys` 节点回 Android；两者不能混用同一条输出通道。
- **原生 Umbriel 会话服务**：`scripts/umbriel/native/umbriel-native-desktop` 在启动合成器前执行 `fix-magpie-user-desktop --ensure`，并在合成器 socket 就绪后把 `WAYLAND_DISPLAY=wayland-0`、`XDG_CURRENT_DESKTOP` 导入 systemd 用户环境、重启 `xdg-desktop-portal-gtk`，随后启动 `noctalia-location-sync`；与 niri/P1 的 `start-desktop-session.sh` 行为对齐。修改于 2026-12-31，现有 live 会话需在方便时重启原生 Umbriel 才会加载新 wrapper。
- **状态栏毛玻璃**：`bar.default.background_opacity=0.55` 让状态栏保留半透明背景，`umbriel/preferences.toml` 的 bar layer rule `blur_ignore_alpha=0.0` 让透明/半透明顶栏也参与 Umbriel 模糊；Noctalia 的 `capsule` 样式不变。修改后需 `noctalia msg config-reload`（Umbriel 合成器侧 layer rule 通过 `umbriel config-replace <desktop.toml>` 重载）。
- **Nyxuri 模板**：`assets/nyxuri/templates/` 包含 `gtk-3.0.css`、`gtk-4.0.css`、`niri-glow-material-you.kdl`、`palette.toml`；构建时安装到 `~/.config/nyxuri/templates/`。
- **壁纸来源**：builder 不再保存壁纸副本；构建时由 `scripts/preferences/install-wallpapers.sh` 从独立仓库 [collegeming/wallpapers](https://github.com/collegeming/wallpapers) 拉取（默认 `main`，`WALLPAPERS_REF` 可固定 tag/commit），校验 `manifest.json` 计数与默认壁纸后，先暂存到 rootfs 的 `/usr/local/share/droidspaces/wallpapers/`，再安装到 `~/图片/Wallpapers/`。该仓库按夜景都市、日式和风、自然风光、动漫奇幻、温馨生活、科幻赛博、星空抽象 7 类分类，当前 39 张；默认壁纸为 `fuji_evening.webp`（3840×2160，SHA-256 `4a96d02b0e80284894bf17510c55b1454130242cedc389fc3e486042331035bf`），长边超过 3840 的壁纸统一缩到 3840，避免 MaliBridge/Zink 下创建纹理时显存不足而显示黑屏。镜像内另提供 `/usr/local/share/droidspaces/install-wallpapers.sh` 用于运行时刷新；`ember_city_night`（anime-fantasy，3840×2160 平滑版）已按用户确认补回；`mountains` 与 `river` 也已从 1080p 原图 AI 放大为 3840×2160 并同步。
- **kitty**：`assets/kitty/themes/noctalia.conf` 随 Noctalia 动态生成；`kitty.conf` 末尾 `include themes/noctalia.conf`，默认不再使用 Frappé 静态配色。
- **GTK4**：`assets/gtk-4.0/settings.ini` 去掉强制深色，由 Noctalia 的 `color-scheme` 驱动明暗；`gtk-4.0/gtk.css` 提供首启的 Material You 初始样式。
- **路径替换**：资产中的 `/home/colle` 占位在安装时替换为实际用户家目录，自定义用户名也可用。
- **位置**：不把个人城市写死进默认 `settings.toml`；仍由 `noctalia-location-sync` 按公网 IP 更新，离线时保留现有值。

> Noctalia 核心 5.8 没有在线壁纸订阅，只读取本地目录；官方插件 `noctalia/wallhaven` 可在设置中安装，用于浏览 Wallhaven、下载到本地壁纸目录并应用（需要网络，以及 python3/imagemagick）；社区插件 `daily-wallpaper` 可拉取 Bing/NASA 每日图。builder 默认打包本地筛选后的壁纸包，离线可用；在线插件不默认启用。

### 4.3 其他偏好

- Arch 的 kitty、fish/tide/reef、fastfetch、Rime、Nemo、GTK、nvim、Noctalia 胶囊顶栏等仍由 `apply-preferences.sh` 分步安装，详见脚本中的 `STEPS` 和各 `step_*`。
- Fedora KDE 的 kitty/fish/foot/fastfetch/Rime/Chromium/Zen 等由 `scripts/configure-fedora-kde.sh` 处理；不执行 Arch 专属的 pacman 镜像与 `apply-preferences.sh`。
- 重建 rootfs 时 `APPLY_PREFERENCES=false` 会跳过 Arch 偏好；Umbriel 的受管片段与用户模板也不会写入，原生 profile 使用默认值启动。

## 5. 设备部署速查

完整命令、检查项和回退步骤见 [`docs/xring-o3-deploy.md`](docs/xring-o3-deploy.md)。

| 系统 | 导入后的默认会话 | 关键操作 |
| --- | --- | --- |
| Arch + niri/Noctalia | `desktop-session.service` → `niri-anland` | 导入 `Arch-Niri` rootfs，配置 Anland/GPU 后启动容器，前台打开 Anland consumer |
| Arch + Umbriel/Noctalia | `umbriel-native-session.service` → Umbriel 原生 Anland（无 niri） | 导入 rootfs 后直接启动容器；`zc3` profile 已内置。需要重装/升级时使用 Release 的 stage/ICD 与独立安装脚本 |
| Fedora 45 + KDE | `desktop-session.service` → `startplasma-wayland` + patched KWin | 导入 `Fedora-KDE` rootfs，配置相同；确认 `kwin` 为 `.anland` 包，不要升级覆盖 |

## 6. 验证基线与已知边界

- **原生 Umbriel `zc3` 真机验收**：`ANLAND-1` 3408×2272@120、2x 缩放；Noctalia 与 kitty 分别与合成器共享 6 和 3 个 DMA-BUF inode；正式桌面新建终端的 3 个 1672×2160 缓冲共 33 次 attach、0 个 SHM 池；连续运行 31 分 52 秒无重启、无预算拒绝/设备丢失，两次重连成功。证据与边界见 [`docs/umbriel-candidate.md`](docs/umbriel-candidate.md) 与设备验收记录。
- **P1 嵌套**：仅保留在独立手动工作流中；内层当前使用 llvmpipe 软件呈现，外层 niri 只做传输，不是零拷贝实现，也不进入三系统 Release。
- **Anland 本体**：设备上安装的是上游 5.24；新增的是 wlroots Anland 后端和 Umbriel/MaliBridge 补丁。未修改 Anland 源码，也没有向 Anland 上游提交 PR。
- **GPU 硬约束**：不要创建 `renderD128`；不要覆盖系统 Mesa 或执行全局 `ldconfig`；Chromium/Electron/Xwayland 使用发行版 Mesa + 适配 ICD；WebKit 走 `libdrmfake`；容器无 userns，Electron 依赖 SUID helper 或 `--no-sandbox`；单客户端 MaliBridge 预算默认 2048 MB，避免在 live 会话运行整屏 WebKit 动画。
- **Fedora KDE**：使用发行版 Mesa + zink + format ICD；`KWIN_RENDER_NODES=/dev/dri/card0`；KWin 由版本化 Release `anland-kde-packages-20261230`（KWin 6.8.4，Anland 5.24）安装，升级需重建。三系统工作流 52756231113 已成功构建三套 rootfs 与原生 stage/ICD，并发布 Release `xring-o3-20261230`。
- **通用边界**：应用窗口 DMA-BUF 到合成器已取证，但不宣称合成器直接 scanout；启动时仍有 `Failed to pick primary buffer format` 诊断后正常出图；部分应用有辅助 SHM；长时间多任务负载需继续观察；容器内没有 renderD，XWayland 通过 card0 兼容路径使用 GPU。

## 7. 关联项目

| 项目 | 关系 |
| --- | --- |
| [collegeming/xring-o3-droidspaces-package](https://github.com/collegeming/xring-o3-droidspaces-package) | 宿主脚本、KSU 模块、Mali 栈 bundle、niri 软件包与设备补丁 |
| [Goldzxcbug/Droidspaces-rootfs-Desktop-builder](https://github.com/Goldzxcbug/Droidspaces-rootfs-Desktop-builder) | 本仓库上游模板 |
| [ravindu644/Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) | Droidspaces 运行时 |
| [ASEbrahim/MaliBridge](https://github.com/ASEbrahim/MaliBridge) | MaliBridge 上游（builder 以补丁方式维护 Umbriel 路径改动） |
| [SuperTurtleDev/anland](https://github.com/SuperTurtleDev/anland) | Anland 上游（本仓库不修改其源码） |
| [noctalia-dev/umbriel](https://github.com/noctalia-dev/umbriel) / [YaLTeR/niri](https://github.com/YaLTeR/niri) | Umbriel 与 niri 合成器 |
| [noctalia-dev/noctalia](https://github.com/noctalia-dev/noctalia) | 桌面 shell |
| [iDvel/rime-ice](https://github.com/iDvel/rime-ice) | Rime 雾凇拼音 |
