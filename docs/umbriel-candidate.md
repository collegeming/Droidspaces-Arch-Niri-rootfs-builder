# Arch + Umbriel/Noctalia（XRING-O3）实现与验收

本文说明 builder 中 Umbriel 路径的结构、原生零拷贝实现与验收边界。部署命令见 [`xring-o3-deploy.md`](xring-o3-deploy.md)。

## 纯原生主路径与 P1 回退

| 层 | 启动方式 | 用途 | 渲染路径 |
| --- | --- | --- | --- |
| **原生 `zc3`** | `umbriel-native-session.service` → `ANLAND-1` 直接输出 | **三系统 Release 默认**；不安装 niri-anland/niri | 合成器与客户端经 MaliBridge + DMA-BUF |
| **P1 嵌套（旧回退）** | `desktop-session.service` → 外层 `niri-anland` + 内层 `umbriel 1.1.0` | 仅保留在独立手动工作流 `build-umbriel-rootfs.yml` | 内层软件呈现（llvmpipe）workaround |

三系统工作流先把原生 stage/ICD 构建出来，再嵌入 Arch+Umbriel rootfs，生成 `zc3` profile 并默认启用 `umbriel-native-session.service`；同时移除 P1 的 `desktop-session.service` 自启和 niri 相关文件。Release 仍附带 stage/ICD 与独立安装脚本，用于升级或修复已有 profile。P1 嵌套 rootfs 不再进入三系统 Release，只在独立手动工作流中用于回退/调试。

## 原生实现组成

- **wlroots 0.20.3 新增 Anland 后端**（`patches/umbriel-native/anland-wlroots/`）：
  - `backend/anland.c`、`buffer.c`、`input.c`、`output.c`、`internal.h`、`frame-pacing.h`
  - 通过 `libdisplay_producer.so`（Anland 5.24 上游源码构建）与 Anland daemon/consumer 握手，导入外部 swapchain，提交显示缓冲，处理输出模式、重连、触摸/键盘/指针输入、剪贴板/文本输入和音频 fd。
  - `frame-pacing.h` 在没有消费端时暂停离线空闲重绘，恢复后继续；避免断连时持续分配导致显存上涨。
- **wlroots/Umbriel 补丁**（`patches/umbriel-native/0001…0010-*.patch`）：
  - 外部 swapchain 渲染/输出钩子、未启动 seat 保护、wlroots Meson Anland backend 选项；
  - Umbriel backend manager 选择原生 Anland、强制 EGL 设备索引、SDR8 主格式、触摸诊断、构建失败后跳过重试、剪贴板/文本输入、保留 card0 DRM fd 以发布 `zwp_linux_dmabuf_v1`。
- **MaliBridge 补丁**（`patches/umbriel-native/malibridge/0001…0003-*.patch`）：
  - format-capacity、可映射 LINEAR 共享图像、在 registry bind 时注册 WSI 监听器；
  - `build-linear-icd.sh` 以 `ASEbrahim/MaliBridge` `47ec18e` 为基线，产出 `desktop`、`hook-fixed`（Noctalia + wl-gone）等 ICD。
- **部署脚本**（`scripts/umbriel/native/`）：
  - `install-native-stage.sh`：校验 stage SHA/路径/`SHA256SUMS`，安装到 `/opt/umbriel-native/releases/<sha16>` 并切换 `current`；
  - `install-native-session.sh`：安装 wrapper、unit、配置、共享键位和互斥 drop-in，不启动/不启用；
  - `prepare-dmabuf-profile.sh`：用 stage + ICD 生成独立 `/opt/umbriel-native/profiles/<name>/`（含 `90-umbriel-dmabuf.conf`），不修改 `current`、不重启桌面；
  - `install-umbriel-native-release.sh`：校验 Release 资产并串联以上步骤，生成 `zc3` profile；
  - `umbriel-native-desktop`、`umbriel-native-session.service`、`60-arch-umbriel.conf`。

Anland 源码（Android APK、daemon、`libdisplay_producer.so`）保持上游 5.24，不应用任何 patch；新增的是 wlroots 侧后端和 Umbriel/MaliBridge 补丁。

### MaliBridge 上游状态与基线升级

- builder 当前固定 `ASEbrahim/MaliBridge` 基线 `47ec18e`，并在其上应用 `0001-format-capacity`、`0002-mappable-shared-linear-images`、`0003-listen-at-registry-bind` 三个补丁。
- 已按上游最新 `main`（`faae0c1`）拆分提交两个独立 PR：`#134`（format/modifier 容量）与 `#135`（共享 LINEAR 图像的可映射内存回退）。`0003` 的监听器竞态已由上游在 `registry_global` 中直接修复，不再提交 PR。
- 升级建议：等 `#134/#135` 合并或确认后，把 builder 的基线升到当时的上游 main，删除已合并的补丁并移除 `0003`；重建 ICD/stage，跑 `test-install.sh`、零拷贝客户端与真机 `zc3` 验收后再替换设备上的旧 ICD。当前已验证的旧基线 ICD 保留作回退，不在未验证时直接更换设备。

## 构建与发布

- `umbriel-native-anland-build.yml` 在 `ubuntu-24.04-arm` + Arch 容器中构建：
  - wlroots `0.20.3`（`4748d7d6088bf598e8f0858f128b9d2c99f3f6e0`）
  - Umbriel `v1.1.0`（`612abd99c7713c36c07567bd1126533b5c75dc48`）
  - Anland `5.24`（`715e8e08c246d0f1808a39c3d2d27e53d9ea8a30`）
  - 产出 `umbriel-native-stage-<run>.tar.gz`（含 deploy 脚本）和 `umbriel-linear-icd.tar.gz`。
- `build-xring-o3-release.yml` 的 `all` 会同时构建 Arch+Umbriel P1 rootfs、Arch+niri rootfs、Fedora KDE rootfs 和上述原生资产，并发布到一个 Release。
- `build-umbriel-rootfs.yml` 只构建 P1 rootfs；`build-rootfs-releases.yml` 的单系统构建也支持 `Umbriel` 选项。

## 真机验收（2026-12-30，`zc3`）

- 设备：小米平板 9 Pro Max，Droidspaces 7.6.0，Anland 5.24 上游，Mali stack `2026.11.12-v1`。
- `ANLAND-1`：3408×2272@120，2x 缩放，逻辑 1704×1136；默认半屏终端 836×1080。
- Noctalia 与 kitty 分别与合成器共享 6、3 个 DMA-BUF inode，均无 `mesa-shared` 映射。
- 正式桌面新建终端：3 个 1672×2160 DMA-BUF、33 次 attach、0 个 SHM 池。
- 连续运行 31 分 52 秒，服务重启 0 次；日志记录 2 次 5 缓冲重连；无预算拒绝、设备丢失、交换链创建失败。
- 退到 Android 桌面 85 秒内合成器桥接占用保持 336.4 MB，回前台后同 PID 继续提交；更长 20 分钟采样中桥接占用 336.4–383.2 MB。
- 应用矩阵（Qt、GTK4、Chromium、Electron、WebKitGTK、Zen、JBR、XWayland 等）在隔离输出中验证过 DMA-BUF 提交；部分应用有辅助 SHM，JBR 未覆盖完整 IDE，XWayland 未逐个真实应用全测。

## 边界

- 启动时仍记录一次 `Failed to pick primary buffer format`，随后正常出图。
- P1 内层是软件呈现，不是零拷贝；原生 `zc3` 才走 Mali GPU 零拷贝路径。
- 不宣称直接 scanout；应用→合成器 DMA-BUF 已有证据。
- 当前验证覆盖约半小时运行和一次前后台切换，不等于多小时无泄漏；需要继续观察多任务、浏览器实屏和长时间负载。
- 原生 stage 安装后需要手动切换服务；旧 P1 和旧原生版本保留作回退。
