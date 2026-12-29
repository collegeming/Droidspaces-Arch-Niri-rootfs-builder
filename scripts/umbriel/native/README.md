# Umbriel 原生 Anland 候选部署

本目录提供原生 Anland 后端候选的部署脚本与模板。候选服务 `umbriel-native-session.service` 与默认 `desktop-session.service`（外层 niri-anland + 内层 Umbriel P1）互斥运行；安装脚本不改 `/usr/bin/umbriel`、系统库或默认桌面服务。

## 文件

| 文件 | 作用 |
| --- | --- |
| `install-native-stage.sh` | 校验 staging 包的 SHA-256、路径与 `SHA256SUMS`，安装到 `/opt/umbriel-native/releases/<archive-sha16>` 并切换 `current` 与 `umbriel-native-session` 启动器。 |
| `install-native-session.sh` | 把本目录的 wrapper、systemd unit 与配置文件安装到目标 rootfs；不启动、不启用服务。 |
| `umbriel-native-desktop` | 以子进程方式运行 Umbriel，保留 card0 render-node 的 `LD_PRELOAD`，避免系统服务上下文下 `systemd-run --user --scope` 失败。 |
| `umbriel-native-session.service` | 候选服务单元。 |
| `umbriel-native-desktop.toml` | `ANLAND-1` 默认缩放 200%，启动 `umbriel-nested-shell` 与 `kitty`。 |
| `umbriel-keybinds.toml` | P1 和原生会话共用的 Super 快捷键。源码位于上一级目录，打包后位于 `deploy/`。必须和主配置一起安装。 |

## 安装

1. 下载该分支 CI 的 `umbriel-native-anland-full-<run_id>` 产物；校验 `umbriel-native-stage-<run_id>.tar.gz.sha256` 后再解压。升级前先停止原生服务，记录 `current` 的原链接目标，并备份已有原生启动器、单元与主配置。桌面账户须为 UID 1000，启动器按该账户读取用户名和主目录。
2. 把 `scripts/umbriel/native/install-native-stage.sh` 与 staging 包复制到目标 rootfs 的 `/root`。
3. 在容器内执行：

```bash
UMBRIEL_NATIVE_STAGE_SHA256=<archive-sha256> \
  /root/install-native-stage.sh /root/umbriel-native-stage-<run_id>.tar.gz
bash /opt/umbriel-native/current/deploy/install-native-session.sh
```

也可直接从仓库目录安装 wrapper、unit 与配置：`bash scripts/umbriel/native/install-native-session.sh --root <rootfs>`。

安装分两步。第一步只在版本目录内容与归档相同时复用目录，在启动器写入后切换 `current`。第二步安装服务文件。如果 P1 共享键位文件与新包不同或为符号链接，第二步会拒绝安装，不会自动撤销第一步。先核对差异，将个人键位放入用户偏好，再决定是否同步两套模板。两个安装器都不写入用户偏好。

4. 需要切换到候选桌面时，先停止默认服务，再启动候选服务：

```bash
systemctl stop desktop-session.service
systemctl start umbriel-native-session.service
```

两个服务不得同时启动。正常使用时保持 `desktop-session.service` 为默认服务与回退路径。

首次连接时，服务通过 `ANLAND_INITIAL_CONNECT_WAIT_MS=120000` 给 Android 消费端约两分钟的前台启动时间；直接运行二进制时默认约两秒。该等待仅适用于显示守护进程已连接、还没有消费端的情况。服务为 `Type=simple`，`active` 不等于已出图，需再确认 `ANLAND-1` 已启用且提交计数增加。

`Super+T` 和 `Super+Return` 打开终端，`Super+Shift+T` 切换浮动，`Super+Shift+Space` 循环切换当前工作区布局。要覆盖单个键位，在 `~/.config/umbriel/preferences.toml` 的 `[keybinds]` 表中设置同名键，不要直接改安装器管理的共享片段。

## 合成器的 Mesa 选项

默认使用发行版 Mesa。要单独测试 Kopper，在原生服务的临时 systemd drop-in 中写入下列配置，重载单元后按上面的顺序切换会话。退出测试时停止原生服务，仅移除测试用的 drop-in，再执行 `systemctl daemon-reload`。不要把这些变量写进系统全局环境。

```ini
[Service]
Environment=UMBRIEL_NATIVE_MESA=kopper
```

Kopper 需要带 EGL 设备选择补丁的 Umbriel。启动器选择设备 0，允许带软件标志的 EGL 设备，并保留 `/opt/mali-stack/current/lib` 下的 GBM 兼容库。缺少该库时，即使日志显示 Mali，内部特效缓冲也可能因导入尺寸不匹配而黑屏。验收时核对 `GL renderer`、`umbriel outputs --json` 的提交计数和实际画面。普通应用由 `[environment]` 指定发行版 EGL，避免 kitty 继承合成器的 Kopper 驱动。

## 独立的 MaliBridge 客户端对照包

在手动构建工作流中，`target=icd` 只构建客户端，`desktop` 只构建桌面，`all` 两项并行。客户端产物 `umbriel-linear-icd-<run_id>` 不会写入桌面包，也不包含服务器。`baseline` 与 `candidate` 均以 `47ec18e` 为基线并扩充 Wayland 格式表；只有 `candidate` 为可共享 LINEAR 图像增加可映射内存类型的回退。

使用新的空目录，先按归档旁的 `.sha256` 校验，再解压并在解压目录执行 `sha256sum -c SHA256SUMS`。有可用 Wayland 会话和 MaliBridge 服务时，按相同命令分别运行 `baseline` 和 `candidate`：

```bash
VKBRIDGE_SOCKET=/opt/mb-sock/mali.sock VK_DRIVER_FILES="$PWD/candidate/icd.json" \
  vkcube --wsi wayland
```

测试默认纹理上传时不要加 `--use_staging`。同时核对选中的 GPU、`vkMapMemory` 日志和立方体表面；能打开窗口不能证明纹理上传成功。命令退出后环境变量自动失效，不改系统 ICD。

## 应用 DMA-BUF 候选（独立目录，需手动切换）

候选需要两份同分支 CI 包：`desktop` 的原生合成器和 `icd` 的客户端。先校验两个压缩包的 SHA-256，再分别解压至空目录。原生服务、共享快捷键和 Mali stack 须已安装。

```bash
bash scripts/umbriel/native/prepare-dmabuf-profile.sh \
  /path/to/umbriel-native-stage-RUN_ID /path/to/extracted-icds zc1
```

安装器在 `/opt/umbriel-native/profiles/zc1/` 生成独立启动器、配置、二进制和 `90-umbriel-dmabuf.conf`。重用已有名称会失败。安装器不修改 `current`，不重启桌面，也不自动安装服务覆盖文件。使用桌面用户的主目录校验 `desktop.toml`，核对 `SHA256SUMS`，再安排会话切换。切换前须保存工作并退出应用；运行中的合成器不能通过配置重载增加 Wayland 全局协议。

`UMBRIEL_XRING_DMABUF=1` 只在指定 card0 和 EGL 设备 0、Kopper 无法返回 DRM 描述符时保留已打开的设备。普通应用使用 `desktop` ICD，包含 LINEAR 映射与 Wayland 监听器修复。Noctalia 单独使用 `hook-fixed` 与 wl-gone；`hook-base` 用于同源对照。原 `baseline` 与 `candidate` 仍只比较 LINEAR 修复。

验收时先检查 `wayland-info` 的 `zwp_linux_dmabuf_v1`，再用 `WAYLAND_DEBUG=client` 核对窗口尺寸的 `create_immed` 和同一 `wl_buffer` 的 `attach`。启动时的 SHM 缓冲、辅助表面与持续整窗回退分别记录。要验证画面，还须检查实际像素；有 GPU 进程并不能证明应用通过 DMA-BUF 提交。回退时停止候选并检查残留进程，仅移除本次安装的 `90-umbriel-dmabuf.conf`，重载 systemd，启动原生服务即可恢复先前客户端配置。

## 回退

```bash
systemctl stop umbriel-native-session.service
systemctl start desktop-session.service
```

以上命令只回退运行中的会话。要回退原生版本，在原生服务停止时用已校验的旧归档重新执行第一步，恢复备份的原生启动器、单元与主配置，再执行 `systemctl daemon-reload`。按记录的 PID 和启动时间核实遗留进程，不按名称 `pkill`。

## 已知边界

- staging 包只包含 `/opt/umbriel-native` 下的候选运行文件与 `deploy/` 模板；`install-native-stage.sh` 只写 `/opt/umbriel-native` 与 `/usr/local/bin/umbriel-native-session`。
- MiPad9PM 的发行版 Mesa 原生会话已通过两轮 200% 缩放重连。Kopper 仅作候选，不能把发行版 Mesa 的重连结果当作它的长稳结论。单字符输入法提交、纯文本剪贴板和扬声器抽检不覆盖中文组合输入、富文本或多小时负载。
- 候选服务使用独立的 `/etc/umbriel-native-desktop.toml` 与 `/etc/systemd/system/umbriel-native-session.service`；部署前请确认目标 rootfs 已具备 `/usr/local/bin/wait-for-mali-bridge`、MaliBridge 与 `umbriel-nested-shell`。
