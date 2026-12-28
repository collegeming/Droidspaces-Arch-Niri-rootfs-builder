# Umbriel 原生 Anland 候选部署

本目录提供原生 Anland 后端候选的部署脚本与模板。候选服务 `umbriel-native-session.service` 与默认 `desktop-session.service`（外层 niri-anland + 内层 Umbriel P1）互斥运行；安装脚本不改 `/usr/bin/umbriel`、系统库或默认桌面服务。

## 文件

| 文件 | 作用 |
| --- | --- |
| `install-native-stage.sh` | 校验 staging 包的 SHA-256、路径与 `SHA256SUMS`，安装到 `/opt/umbriel-native/releases/<archive-sha16>` 并切换 `current` 与 `umbriel-native-session` 启动器。 |
| `install-native-session.sh` | 把本目录的 wrapper、systemd unit 与配置文件安装到目标 rootfs；不启动、不启用服务。 |
| `umbriel-native-desktop` | 以子进程方式运行 Umbriel，保留 card0 render-node 的 `LD_PRELOAD`，避免系统服务上下文下 `systemd-run --user --scope` 失败。 |
| `umbriel-native-session.service` | 候选服务单元。 |
| `umbriel-native-desktop.toml` | 候选桌面配置；`ANLAND-1` 输出缩放默认 `scale = 1.0`，autostart 为 `umbriel-nested-shell` 与 `kitty`。 |

## 安装

1. 下载该分支 CI 的 `umbriel-native-anland-full-<run_id>` 产物；校验 `umbriel-native-stage-<run_id>.tar.gz.sha256` 后再解压。
2. 把 `scripts/umbriel/native/install-native-stage.sh` 与 staging 包复制到目标 rootfs 的 `/root`。
3. 在容器内执行：

```bash
UMBRIEL_NATIVE_STAGE_SHA256=<archive-sha256> \
  /root/install-native-stage.sh /root/umbriel-native-stage-<run_id>.tar.gz
bash /opt/umbriel-native/current/deploy/install-native-session.sh
```

也可直接从仓库目录安装 wrapper、unit 与配置：`bash scripts/umbriel/native/install-native-session.sh --root <rootfs>`。

4. 需要切换到候选桌面时，先停止默认服务，再启动候选服务：

```bash
systemctl stop desktop-session.service
systemctl start umbriel-native-session.service
```

两个服务不得同时启动。正常使用时保持 `desktop-session.service` 为默认服务与回退路径。

## 回退

```bash
systemctl stop umbriel-native-session.service
systemctl start desktop-session.service
```

按记录 PID 清理 native 与 P1 遗留进程，不按名称 `pkill`。根文件系统其他文件、`/usr/bin/umbriel`、系统库与 P1 wrapper 保持不变。

## 已知边界

- staging 包只包含 `/opt/umbriel-native` 下的候选运行文件与 `deploy/` 模板；`install-native-stage.sh` 只写 `/opt/umbriel-native` 与 `/usr/local/bin/umbriel-native-session`。
- 截至 2026-12-29，原生候选已验证显示、触摸、剪贴板文本往返与 0.3 s/3 s 单音扬声器输出；输出 `scale = 2.0` 重连时的 `EGL_BAD_ALLOC` 与重连异常、麦克风采集、富文本/图片剪贴板、Android 输入法 text-input-v3 提交、指针 motion/button 与长时间稳定性仍未验收。
- 候选服务使用独立的 `/etc/umbriel-native-desktop.toml` 与 `/etc/systemd/system/umbriel-native-session.service`；部署前请确认目标 rootfs 已具备 `/usr/local/bin/wait-for-mali-bridge`、MaliBridge 与 `umbriel-nested-shell`。
