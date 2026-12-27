# umbriel-native：原生 Anland 输出 CI 输入件

本目录只被 `.github/workflows/umbriel-native-anland-build.yml` 的手动触发构建使用。

| 文件 | 目标 | 基线 |
| --- | --- | --- |
| `0001-render-add-external-swapchain.patch` | wlroots `render/swapchain.c`、`include/wlr/render/swapchain.h`：外部 swapchain API | wlroots 0.20.3 (`4748d7d6`) |
| `0002-output-add-external-swapchain-hook.patch` | wlroots `wlr_output_impl.create_external_swapchain` 钩子及两条 swapchain 注入点 | wlroots 0.20.3 |
| `0003-wlroots-meson-anland-backend.patch` | 把 `backend/anland` 纳入 wlroots 构建 | wlroots 0.20.3 |
| `anland-wlroots/` | 后端源码（`backend/{anland,output,buffer}.c` + `internal.h`）与公共头 `include/wlr/backend/anland.h` | 与 0003 配合 |
| `0004-backend-manager-native-anland.patch` | Umbriel 通过 `UMBRIEL_ANLAND_SOCKET` 显式创建 Anland 后端；Meson 用 `cpp.has_header('wlr/backend/anland.h')` 探测并传入 `-DUMBRIEL_HAS_ANLAND_BACKEND`，公共头以 `extern "C"` 包含 | Umbriel v1.1.0 (`612abd99`) |
| `0005-egl-allow-forced-device-index.patch` | 诊断用：允许 `UMBRIEL_EGL_DEVICE_INDEX` 强制选择 `eglQueryDevicesEXT()` 返回的 EGL device，绕过 kopper 在 `drm_fd` 匹配失败后落入 GBM 路径的段错误；未设置时行为不变 | Umbriel v1.1.0 (`612abd99`) |
| `0006-umbriel-sdr8-primary-formats.patch` | 让 Umbriel 的 SDR8 格式序列依次尝试后端实际提供的 `XRGB8888`、`ABGR8888`、`ARGB8888`、`XBGR8888`，避免 Anland 的 `ABGR8888` 因只尝试 `XRGB8888` 而被拒绝 | Umbriel v1.1.0 (`612abd99`) |
| `tools/egl-device-probe.c` | 只读探针：列出 EGL device 数量、DRM/software 属性与 `/dev/dri/card0` 节点；CI 编译到 artifact 供设备侧验证 | 无 |

工作流在 `ubuntu-24.04-arm` 上的 Arch Linux ARM64 容器内构建：Anland 5.24
`libdisplay_producer` → 打 0001–0003 并复制后端源码 → 以 Umbriel 要求的特性
（`session`、`libinput`、`xwayland`、`drm`、`x11`、`gles2`、`gbm`/`udmabuf`、
`color-management` 启用，`libliftoff`/`xcb-errors` 关闭，`werror=false` 兼容
libinput 1.33 新增枚举）编译并安装 patched wlroots 0.20.3 到本地 prefix，校验
`wlr_anland_backend_create` 与 `wlr_swapchain_create_external` 导出符号和
`WLR_HAS_*` 特性 → 对 Umbriel v1.1.0 打 0004–0006 → release 模式配置并编译完整
Umbriel（286 个编译目标），校验二进制中的 `U wlr_anland_backend_create`、
`ldd` 指向本地 wlroots/anland prefix、RUNPATH、`-DUMBRIEL_HAS_ANLAND_BACKEND=1`、
`umbriel --version`，并安装到本地 prefix。编译日志、二进制、`libwlroots-0.20.so`、
`compile_commands.json` 等作为 artifact 上传。仅 `workflow_dispatch`；不发布、
不部署、不触碰设备。

每次成功构建还会输出 `umbriel-native-stage-<run_id>.tar.gz` 及 sidecar SHA-256。
归档按固定顺序与时间戳打包，包含 `bin/umbriel`、`bin/egl-device-probe`、
`lib/libwlroots-0.20.so`、`lib/libdisplay_producer.so`、`tools/` 中的设备侧探针与
运行脚本、`etc/umbriel-native-test.toml` 以及覆盖这些文件的 `SHA256SUMS`。设备侧
从该归档展开后的目录即可单独验证，不需要覆盖 P1 安装或系统库。

实测：GitHub Actions 手动运行已成功，完整 Umbriel v1.1.0 编译链接到本地 patched
wlroots（`libwlroots-0.20.so` 导出 `T wlr_anland_backend_create`、`T
wlr_swapchain_create_external`，Umbriel 二进制为 `U wlr_anland_backend_create`，
`ldd` 解析到本地 `wlroots-prefix/lib`，`UMBRIEL_HAS_ANLAND_BACKEND=1`）。

本地校验：YAML 可解析；workflow 内各 `run` 脚本 `bash -n` 通过；0001–0003 对干净
wlroots 0.20.3 `git apply --check` 通过；0004 对 Umbriel v1.1.0 `git apply --check`
通过。
