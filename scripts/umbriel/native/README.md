# Umbriel 原生 Anland 零拷贝部署

本目录提供原生 Anland 后端（`zc3`）的部署脚本、systemd 单元与配置模板。原生服务 `umbriel-native-session.service` 与默认 `desktop-session.service`（P1 嵌套）互斥；安装器不覆盖 `/usr/bin/umbriel`、系统库或默认桌面服务，也不自动切换运行中的会话。

> 由 `build-xring-o3-release.yml` 构建的 Arch + Umbriel rootfs 会在镜像构建阶段自动完成 stage/session 安装、生成 `zc3` profile、安装 `90-umbriel-dmabuf.conf` drop-in 并默认启用原生服务；本页的手动步骤只用于升级/重装已有容器。

## 文件

| 文件 | 作用 |
| --- | --- |
| `install-native-stage.sh` | 校验 staging 包 SHA-256、路径与 `SHA256SUMS`，安装到 `/opt/umbriel-native/releases/<sha16>` 并切换 `current` 与 `umbriel-native-session` 启动器。 |
| `install-native-session.sh` | 安装 wrapper、systemd unit、配置、共享键位和 `60-arch-umbriel.conf`（仅在缺失时）；不启动、不启用服务。 |
| `umbriel-native-desktop` | 以子进程运行 Umbriel，保留 card0 render-node 的 `LD_PRELOAD`。 |
| `umbriel-native-session.service` | 原生服务单元。 |
| `umbriel-native-desktop.toml` | 基础 `ANLAND-1` 配置；完整的 `zc3` 配置由 `prepare-dmabuf-profile.sh` 生成。 |
| `60-arch-umbriel.conf` | 与 `desktop-session.service` 互斥的 drop-in。 |
| `prepare-dmabuf-profile.sh` | 用 stage + ICD 生成独立 `/opt/umbriel-native/profiles/<name>/`（含 `90-umbriel-dmabuf.conf`）；不改 `current`、不重启桌面。 |
| `install-umbriel-native-release.sh` | 校验 Release 资产并依次执行 stage 安装、会话安装、profile 生成；适合直接使用 Release 中的 stage/ICD。 |
| `umbriel-keybinds.toml` | P1 与原生共用的 Super 快捷键；源码在上一级目录，打包后在 `deploy/`。 |

## 从 Release 安装（推荐）

Release 中需要以下三个文件（stage 与 ICD 各自带 `.sha256`，安装脚本直接从 Release 下载）：

- `umbriel-native-stage-<run_id>.tar.gz`
- `umbriel-linear-icd.tar.gz`
- `install-umbriel-native-release.sh`

在容器内以 root 执行：

```bash
cd /root
bash install-umbriel-native-release.sh \
  umbriel-native-stage-<run_id>.tar.gz \
  umbriel-linear-icd.tar.gz \
  zc3
```

脚本会校验 SHA-256、安装 stage 与会话单元、生成 `/opt/umbriel-native/profiles/zc3/`，但**不会切换当前桌面**。首次使用前确认容器已有 `/usr/local/bin/noctalia-dt`、`/usr/bin/Xwayland`、`/usr/local/libexec/umbriel-p0/libumbriel-card0-render-node.so`、Mali stack 和 P1 共享键位（这些由 Arch+Umbriel rootfs 提供）。

## 手动安装

1. 将 stage 解压后的目录、ICD 解压目录（含 `SHA256SUMS`）和脚本复制到容器 `/root`。
2. 执行：

```bash
UMBRIEL_NATIVE_STAGE_SHA256=<stage-archive-sha256> \
  bash <stage-dir>/deploy/install-native-stage.sh <stage-archive>
bash /opt/umbriel-native/current/deploy/install-native-session.sh
bash /opt/umbriel-native/current/deploy/prepare-dmabuf-profile.sh \
  <stage-dir> <icd-dir> zc3
```

也可从仓库目录直接安装会话文件：`bash scripts/umbriel/native/install-native-session.sh --root <rootfs>`。

## 切换到原生桌面

保存工作，保持 Anland consumer 在前台。在容器内以 root 执行：

```bash
systemctl disable --now desktop-session.service
install -d -m 0755 /etc/systemd/system/umbriel-native-session.service.d
install -m 0644 /opt/umbriel-native/profiles/zc3/90-umbriel-dmabuf.conf \
  /etc/systemd/system/umbriel-native-session.service.d/90-umbriel-dmabuf.conf
systemctl daemon-reload
systemctl enable --now umbriel-native-session.service
```

`90-umbriel-dmabuf.conf` 设置 `UMBRIEL_NATIVE_MESA=kopper`、`UMBRIEL_XRING_DMABUF=1`、独立 Xwayland 包装和 profile 的 `ExecStart`。`60-arch-umbriel.conf` 由安装器在缺失时安装，确保原生与 P1 不会同时运行。

首次连接最多等待约 120 秒（`ANLAND_INITIAL_CONNECT_WAIT_MS=120000`）；`active` 不等于已出图，需检查 `umbriel outputs --json` 的 `ANLAND-1` 启用状态和提交计数，以及实际画面。

## 回退

```bash
systemctl disable --now umbriel-native-session.service
rm -f /etc/systemd/system/umbriel-native-session.service.d/90-umbriel-dmabuf.conf
systemctl daemon-reload
systemctl enable --now desktop-session.service
```

只回退运行会话时保留 stage 目录；需要回退原生版本时，用已校验的旧归档重新执行 `install-native-stage.sh`，或恢复备份的 `/opt/umbriel-native/current` 与单元配置，再 `systemctl daemon-reload`。按记录 PID 与启动时间核实遗留进程，不要按名称批量 `pkill`。

## 偏好

原生 profile 的 `desktop.toml` 同时 include：

- `/usr/local/share/droidspaces/umbriel-preferences.toml`（受管片段：外观、输入、半屏布局、窗口/层规则）
- `~/.config/umbriel/preferences.toml`（用户覆盖，可选）

P1 与原生共用同一套偏好；用户文件不会被安装器覆盖。详见 `docs/umbriel-preferences.md`。

## 已知边界

- stage 只写 `/opt/umbriel-native` 与 `/usr/local/bin/umbriel-native-session`；`install-native-session.sh` 另写 `/usr/local/bin/umbriel-native-desktop`、`/etc/umbriel-native-desktop.toml`、unit、共享键位和互斥 drop-in。
- 启动时可能记录一次 `Failed to pick primary buffer format`，随后正常出图；不宣称直接 scanout。
- 原生 `zc3` 已通过约半小时运行、两次重连和半屏/DMA-BUF 验收；更长负载、所有浏览器实屏和中文组合输入仍需继续验证。
- 不要同时启动 P1 与原生服务；切换前保存工作。
