# umbriel-native：原生 Anland 输出 CI 输入件

本目录只被 `.github/workflows/umbriel-native-anland-build.yml` 的手动触发构建使用。

| 文件 | 目标 | 基线 |
| --- | --- | --- |
| `0001-render-add-external-swapchain.patch` | wlroots `render/swapchain.c`、`include/wlr/render/swapchain.h`：外部 swapchain API | wlroots 0.20.3 (`4748d7d6`) |
| `0002-output-add-external-swapchain-hook.patch` | wlroots `wlr_output_impl.create_external_swapchain` 钩子及两条 swapchain 注入点 | wlroots 0.20.3 |
| `0003-wlroots-meson-anland-backend.patch` | 把 `backend/anland` 纳入 wlroots 构建 | wlroots 0.20.3 |
| `anland-wlroots/` | 后端源码（`backend/{anland,output,buffer}.c` + `internal.h`）与公共头 `include/wlr/backend/anland.h` | 与 0003 配合 |
| `0004-backend-manager-native-anland.patch` | Umbriel 通过 `UMBRIEL_ANLAND_SOCKET` 显式创建 Anland 后端 | Umbriel v1.1.0 (`612abd99`) |

工作流先构建 Anland 5.24 `libdisplay_producer`，再打 0001–0003 并复制后端源码，
以最小配置（无内置 backend/renderer/allocator）编译 wlroots 0.20.3，检查
`wlr_anland_backend_create` 与 `wlr_swapchain_create_external` 导出符号，最后对
Umbriel v1.1.0 打 0004 做 apply 检查。**不编译完整 Umbriel**，不发布、不部署。

本地校验（已做）：YAML 可解析；workflow 内 9 个 `run` 脚本 `bash -n` 通过；
0001–0003 对干净 wlroots 0.20.3 `git apply --check` 通过；0004 对 Umbriel v1.1.0
`git apply --check` 通过。

预期风险：GitHub 托管的 `ubuntu-24.04-arm` runner 可用性；meson wrap 需在 CI 内联网
拉取 wayland-protocols/wayland/libdrm/xkbcommon/pixman（Ubuntu 24.04 系统包版本低于
wlroots 0.20.3 要求）；`libdisplay_producer` 需 `libpipewire-0.3-dev`；wlroots 以
`-Dauto_features=disabled` 关闭 DRM/gles2 等可选特性，如选项语义变化可能需调整；
尚未在 GitHub 上实际跑过。
