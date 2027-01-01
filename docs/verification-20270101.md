# 原生 Umbriel / MaliBridge 验收补充（2027-01-01）

本文记录在 `xring-o3-20270101-r2` 前后完成、且不能只凭“版本号/进程存活”判定的验收口径与结果。

## MaliBridge Wayland WSI

- 根因：MaliBridge 客户端 WSI 的 `vkCreateWaylandSurfaceKHR` / surface 查询入口不读取 Wayland display；标准 Vulkan 客户端（例如原版 vkcubepp）只 `wl_display_dispatch_pending()`，在 swapchain 创建前的 `xdg_surface.configure` 不会被处理，导致不 map。
- 修复：`patches/malibridge/0004-wayland-surface-event-pump.patch`（以及下游 hook-fixed 树的 `-hook.patch`）在 WSI 查询入口用临时私有事件队列做 display roundtrip，只派发临时队列 sync，不调用应用回调、不干扰 swapchain present 私有队列。
- 回归：原版 `vkcubepp` 与 `vkcube` 正常映射并显示 LUNARG 贴图；无应用二进制修改。builder/xring-o3-mali 与 package/main 均已包含；上游 PR：ASEbrahim/MaliBridge#141。

## Portal ScreenCast

- `xdg-desktop-portal-umbriel 1.1.0-1`（未改二进制）在旧后端进程状态异常时，consumer 可连接并完成格式协商，但收不到首帧。
- 重启 `xdg-desktop-portal-umbriel` 用户服务后，连续新的 ScreenCast 会话 `Start=0`，PipeWire node 正常，GStreamer 实际抓帧成功（3408×2272、真实桌面内容，`GST_RC=0`）。
- 正确抓帧命令必须包含 `videoconvert`：`gst-launch-1.0 -e pipewiresrc target-object=<node> num-buffers=1 ! videoconvert ! pngenc ! filesink location=...`。
- `OpenPipeWireRemote` 路径亦已验证：返回 PipeWire fd，`pipewiresrc fd=<fd> target-object=<node>` 实际取得 3408×2272、5,374,221 字节真实桌面 PNG（`GST_RC=0`）。
- 当前无 Portal 源码修改；若复发先重启后端并带 `WAYLAND_DEBUG=1 PIPEWIRE_DEBUG=4` 取证。

## GPU 测试与判定口径

| 项目 | 结果 / 正确用法 |
| --- | --- |
| `vulkaninfo` | 通过；Mali-G2-Ultra-NX MC16，Vulkan 1.4.341，167 个设备扩展 |
| `vkcubepp` / `vkcube` | 通过；窗口、贴图、`--c 60` rc=0 |
| `vkmark` benchmark | 通过；短跑 cube 约 600–800 FPS（短跑波动大，仅功能验证） |
| `vkmark --list-devices` | **vkmark 工具缺陷**：其无条件请求 `VK_KHR_display`，MaliBridge ICD 不提供；测试用 `vulkaninfo --summary` 或 benchmark 日志，不应以 zc-run 伪装修复 |
| `vkgears` | 通过（无帧数上限，按 timeout 终止属预期） |
| `glmark2-es2-wayland` / `glmark2-wayland` | validate 通过（27 Success / 6 Unknown / 0 Failed）；zink Vulkan/Mali |
| `glxinfo` / `glxgears`（XWayland） | 通过；Accelerated yes，OpenGL 4.6 Mesa，约 64–83 FPS（取决于 vsync/短跑） |
| `es2_info` | 通过；有 MESA-EGL 告警后 zink 成功 |
| `eglinfo` | `-p gbm` 失败是**环境预期**：容器无 `renderD`，只有 Anland `card0`（xring_dpu）；使用 `eglinfo -p wayland` / `-p surfaceless` 均通过；不需要 zc-run 包装 |
| `egl-device-probe` | 仅枚举 software EGLDevice 属预期，与 Wayland zink 实际渲染不矛盾 |
| `mbctl status` | 必须用 GPU 所属用户（colle）调用；root 被 `VKBRIDGE_CONTROL_UIDS` 拒绝是设计行为，不放宽 root 白名单 |

### DMA-BUF / 零拷贝门控

- **不要用 `/proc/PID/maps` 的 `/dmabuf` VMA inode 判定共享**：maps 只反映 CPU mmap。应读取 `/proc/PID/fd` 与 fdinfo 的 dma-buf inode 并求交集。
- capture0013 当前：compositor↔Noctalia 6/6、↔kitty 428 3/3、↔kitty 9239 3/3 共享；bridge server.log 有 dma-buf import 记录；`direct_scanout.active=false`（composited）。这证明 DMA-BUF 共享门控通过，但不等于 L-C/AFBC 全链路直通验收通过。

## Wrapper / 应用矩阵

- portal-gtk、xdg-desktop-portal、xdg-desktop-portal-umbriel 均 active；portal-gtk 环境含 `WAYLAND_DISPLAY=wayland-0`、`XDG_CURRENT_DESKTOP=umbriel`；noctalia-location-sync 写入 Fuzhou/26.0614/119.3061；theme-dynamic 为 Umbriel `mode="dark"` 且无 niri hook；`umbriel config validate` valid。
- Chrome（Chromium）、WebKit MiniBrowser、GTK4 gcr-viewer、XWayland glxgears 均通过窗口映射与真实渲染；zc-run/zc-launch 路由正确（桌面环境下使用 desktop ICD；裸 shell 回退 droidformat ICD）。
- Magpie 未安装；`fix-magpie-user-desktop --ensure` 在无 canonical 目录时静默成功（无操作），如需 Magpie 应安装本体或让脚本告警/非零。
- Gecko：安装 Firefox 162.0.2-1 后通过 `zc-run --class gecko` 验证窗口 836×1080、页面与 WebGL 正常渲染，maps 含 desktop ICD / kopper EGL；测试用临时 profile，测后清理。Zen Browser 未安装。
- Gecko DMA-BUF：`apply-preferences.sh` 为 `/etc/firefox/policies`、`/opt/zen-browser-bin/distribution`、`/opt/zen/distribution`、`/usr/lib/firefox/distribution`、`/opt/firefox/distribution` 写入 `gfx.webrender.all=true`、`gfx.webrender.software=false`、`widget.dmabuf.force-enabled=true`。补齐后实测 compositor↔Zen 6 个共享 dmabuf inode、↔Firefox 3 个；此前 Zen 0 个是缺 policies.json。
- MaliBridge GPU 内存预算：compositor 曾达到 2038 MiB 时触发 `budget.pid_mb=2048` 上限，zink `heap=0` 分配失败导致黑屏；host.env 已提高为 total 6144 / pid 3072 / floor 2048 MiB 并验证生效，旧值备份保留。该改动是提高余量，不替代后续对内存增长/泄漏的长期定位。
- Magpie 仓库无包（AUR 有 `magpie-bin`，本机未装、未测）；`archlinuxcn/electron42-bin` 可装但本机未安装独立 Electron 应用测试。
- 额外 GPU 演示（`es2gears_wayland`、`eglgears_wayland`、`egltri_wayland`、`peglgears`、glmark2 其它变体）与 20–30 分钟 soak 尚未执行。
