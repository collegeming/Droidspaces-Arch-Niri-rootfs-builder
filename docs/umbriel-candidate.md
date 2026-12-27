# Umbriel/umbrielfx 候选 rootfs（XRING-O3）

> 每次 `publish_release=true` 使用新的 `image_version`；工作流按版本创建独立的
> `umbriel-rootfs-<version>` prerelease，已有标签资产不可覆盖。已验收的修正版为
> `umbriel-p1-20261227-r2`（提交 `8972cf3`）。

本候选用于验证 Umbriel 能否在 MiPad9PM（M367FC / Mali-G2-Ultra-NX）容器中运行。它不替换默认发布的 `Arch-Niri`，也不改变现有设备容器。

## 当前可构建内容

- 桌面 slug：`Umbriel`（内部 `umbriel`）；仅 `Arch`，显示后端沿用 `anland-wayland` 作为设备能力标记。
- 外层宿主：暂装已验证的 `niri-anland`；Umbriel 自身目前没有 Anland 输出后端，不能直接替代 `niri-anland` 作为外层合成器。
- Umbriel 运行时：发行版 `umbriel 1.1.0`（内置 `umbrielfx`）、`wlroots0.20`、`xdg-desktop-portal-umbriel`、`strace`、`gcc/binutils`（仅用于构建镜像时编译私有兼容 shim），与 Arch-Niri 相同的 XRING-O3 Mali 栈、Noctalia、PipeWire、fcitx5 等基础包。
- 候选会话配置：`/etc/droidspaces-desktop.conf` 为 `DESKTOP=umbriel, DISPLAY_BACKEND=anland-wayland`；候选 workflow 默认 `desktop_autostart=true`。`desktop-session` 启动外层 niri-anland，并由 `umbriel-p0-session` 等到外层 socket 真正可连接后自动启动一个 nested Umbriel。P1 默认让外层 niri 不启动 Noctalia，并用 `window-rule` 把 nested `wlroots` 的 `WL-1` 全屏；Noctalia 由 `umbriel-p1.toml` 的 `autostart` 作为 Umbriel 内层客户端启动。Umbriel 目前仍不是原生 Anland 输出后端，失败时可回到普通 niri 候选。

## 触发构建

工作流：`build-umbriel-rootfs.yml`（`workflow_dispatch`）。在归属仓库的默认分支需包含该文件。

```sh
gh workflow run build-umbriel-rootfs.yml \
  -R collegeming/Droidspaces-Arch-Niri-rootfs-builder \
  --ref feat/umbriel-rootfs \
  -f image_version=umbriel-p1-20261227 \
  -f custom_username=colle \
  -f desktop_autostart=true \
  -f enable_fcitx5=true \
  -f publish_release=true
```

工作流在 `ubuntu-24.04-arm` 上以 `Arch.Dockerfile` 原生构建；Mali 栈固定为 `2026.11.12-v1` 及其发布摘要，输出 `Arch-Umbriel-Droidspaces-rootfs-aarch64-<version>.tar.xz`，校验 `xz -t` 与 SHA-256 后上传 artifact。发布时每个 `image_version` 使用独立 prerelease 标签 `umbriel-rootfs-<version>`，因为已发布 Release 的资产不可覆盖；同一版本重复发布会失败。构建不触碰 `Arch-Niri` 的发布资产，也不在设备上执行导入。

已验证的构建运行：[52062218012](https://github.com/collegeming/Droidspaces-Arch-Niri-rootfs-builder/actions/runs/52062218012)，产出归档 1,027,686,568 字节，SHA-256 `1b752a0c4885501e781dd7992b6f5573b926ecd38cce23e3e69846e4e5a68b9c`。

含 P0 自动 nested 脚本的构建运行：[52065615885](https://github.com/collegeming/Droidspaces-Arch-Niri-rootfs-builder/actions/runs/52065615885) 的构建与 artifact 上传成功，产物 `Arch-Umbriel-Droidspaces-rootfs-aarch64-umbriel-p0-20261227.tar.xz`，SHA-256 `37769b29d05b7db78167137da03625ac596a2d96e0f2b0822ca848c8a0f24715`；artifact `Arch-Umbriel-rootfs-umbriel-p0-20261227`（id `17958997148`，zip 1,028,105,237 字节，2026-12-30 06:09 UTC 过期）。该次运行的发布步骤因向已有不可变 prerelease 上传资产返回 HTTP 422 失败；提交 `116204c` 改为按版本创建独立标签后，run [52068808820](https://github.com/collegeming/Droidspaces-Arch-Niri-rootfs-builder/actions/runs/52068808820) 构建、上传与发布全部成功，prerelease 为 `umbriel-rootfs-umbriel-p0-20261227-r2`。

P1 提交 `651d3cd` 增加内层 Noctalia、外层全屏与记录 PID 的重启清理；对应构建为 run [52071257959](https://github.com/collegeming/Droidspaces-Arch-Niri-rootfs-builder/actions/runs/52071257959)，默认 `image_version=umbriel-p1-20261227`。

## P0 nested 调试结论

本轮在独立 `Arch-Umbriel` 容器（从 r108 归档加装同版本发行版包）实测：

1. 默认 `WLR_BACKENDS=wayland` 在只有 `/dev/dri/card0` 的环境找不到 render node，渲染器初始化失败。
2. `WLR_RENDERER_FORCE_SOFTWARE=1` 可创建 zink 到 MaliBridge 的 GLES 3.2 渲染器并编译 FX shader，但 allocator 需要 `/dev/udmabuf`，本机不存在。
3. 用临时 LD_PRELOAD 探测 shim 让 `drmGetNodeTypeFromFd` 把 card0 视为 render 节点（类型 2），配合 `WLR_RENDERER_ALLOW_SOFTWARE=1` 与发行版 Mesa zink + MaliBridge format ICD，可创建 `zink Vulkan 1.4(Mali-G2-Ultra-NX MC16)` 渲染器并运行 nested Wayland 会话。
4. `umbriel outputs` 报告 `WL-1` enabled/focused；`umbriel windows` 看到 kitty 窗口；`mbctl` 同时看到外层 niri/Noctalia、umbriel 与 kitty 客户端；真实设备截图已保存工作区证据。
5. 上述调试已收敛到镜像内脚本：`scripts/umbriel/umbriel-nested.sh` 仅给 nested Umbriel 进程设环境与私有 `LD_PRELOAD`，`scripts/umbriel/umbriel-p0-session.sh` 在外层会话中就绪后启动它；shim 源在 `scripts/umbriel/card0-render-node.c`。设备候选容器用 `start-desktop-session` 新脚本与 `DESKTOP=umbriel` 实测服务 active/running、外层 niri 与 nested Umbriel 同存，nested 输出 `wayland-0`、Xwayland `:1`，Mali 渲染器及 FX shader 成功；`umbriel windows` 可列 kitty，`mbctl` 同时计到外层 niri/Noctalia、Umbriel 和 kitty。等待外层 socket 时同时做真实连接探测并清理非外层 stale socket，避免重启时误连旧 inode。
6. P1 的 `umbriel-nested-shell` 由 nested Umbriel autostart 拉起 Noctalia；设备实测内外层角色正确：外层 niri IPC 仅见 `app_id=wlroots,title="wlroots - WL-1"`，`tile_size/window_size=1704×1136`，内层 `umbriel outputs` 为 `WL-1 Enabled/Focused`，`mbctl` 只计外层 niri、nested Umbriel、内层 Noctalia 3 个客户端。`umbriel-p0-session` 与 shell 分别记录精确 PID，重启时只终止记录且 `/proc/$pid/comm` 匹配的旧进程，避免孤儿累积。

7. P1 画面验证发现：nested Umbriel 自身可用发行版 Mesa Zink→MaliBridge 初始化 umbrielfx 并绘制装饰边框，但 Zink/MaliBridge GPU 客户端提交的 dmabuf 在内层呈黑窗；`VKBRIDGE_WSI_SHM=1` 未改变 Zink EGL 分配路径。CPU foot 与 `LIBGL_ALWAYS_SOFTWARE=1` 的 llvmpipe kitty 通过 SHM 正常显示；将 `umbriel-nested-shell` 切换到 llvmpipe 后，Noctalia 的壁纸、顶栏及欢迎面板可由 `grim` 真实截取。`umbriel-p1.toml` 的 `[environment]` 同时为 Umbriel/Noctalia 派生的应用设置软件呈现环境。这是可用性 workaround，不应当成 GPU 零拷贝或最终原生实现；原生后端需直接解决 dmabuf 导入/呈现。

这证明 Mali 路径上具备运行 Umbriel 的基础渲染能力，但仍是调试原型：shim 未合入上游源码，尚无原生 Anland 后端、直接 DRM 输出、完整 TOML 配置迁移与整会话替换。正式切换前需将兼容处理做成可审查补丁，实装 Anland producer 输出/输入/fence/剪贴板/音频，并重新做 20–30 轮或 30 分钟以上验收。原始日志与截图见工作区 `DroidSpaces/.references/evidence/20261227-umbriel-impl/`。
