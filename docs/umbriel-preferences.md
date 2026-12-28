# Umbriel 偏好迁移（niri → Umbriel 1.1.0 TOML）

本文说明 builder 如何把原 niri 偏好落到 Umbriel 1.1.0 的 TOML，以及哪些项明确没有等价迁移。
自动应用由 `scripts/preferences/apply-preferences.sh` 的 `step_umbriel` 完成，只在 `/etc/droidspaces-desktop.conf` 为 `DESKTOP=umbriel` 时运行。

## 生效方式

| 层 | 文件 | 来源与规则 |
| --- | --- | --- |
| 受管片段 | `/usr/local/share/droidspaces/umbriel-preferences.toml` | 来自 `scripts/preferences/assets/umbriel/preferences.toml`；每次应用按模板重写，内容相同不落盘。 |
| 用户覆盖 | `~/.config/umbriel/preferences.toml`（`/etc/skel` 同款） | 仅在文件不存在时生成注释模板；已有内容一律保留，不覆盖用户自定义。 |
| 主配置 | `/usr/local/share/droidspaces/umbriel-p1.toml` | P1 自动会话的 `umbriel -c` 配置；内含 `[include.optional]` 引用上面两份文件。 |

加载链：`umbriel-p0-session` → `umbriel-nested` → `umbriel -c /usr/local/share/droidspaces/umbriel-p1.toml`。
`umbriel-nested.sh` 的 `UMBRIEL_P0_CONFIG` 覆盖机制不变，默认仍是 P1 配置。

`umbriel-p1.toml` 末尾新增：

```toml
[include.optional]
files = [
  "/usr/local/share/droidspaces/umbriel-preferences.toml",
  "~/.config/umbriel/preferences.toml",
]
```

Umbriel 1.1.0 的 include 语义（`docs_user_configuration.md`）：include 先于包含文件应用，包含文件最后应用；required 缺失报错，`[include.optional]` 缺失静默忽略。于是：

- 受管片段先于用户覆盖合并，用户覆盖可改 `corner_radius`、输入等偏好；
- P1 主配置最后应用，`[general] autostart = ["/usr/local/bin/umbriel-nested-shell"]`、`[environment]` 的 llvmpipe 三变量、`[appearance.blur] radius = 3` 不会被用户片段覆盖；
- 偏好片段缺失（例如 `APPLY_PREFERENCES=false` 构建）时 optional include 被忽略，P1 仍按自带默认启动。

`step_umbriel` 在 `umbriel` 可执行且非 `PREFERENCES_ROOT` 模式的构建环境里会运行 `umbriel config validate -c /usr/local/share/droidspaces/umbriel-p1.toml` 校验最终组合配置；校验失败时回滚受管片段并记警告，以可选 include 缺失的方式保住 P1 的安全默认。`PREFERENCES_VERSION` 同步升到 `2026.12.27`，避免旧 manifest 跳过新步骤。

## 已映射

均使用 v1.1.0 文档与 `examples/config.toml` 确认存在的键。

| 原 niri 偏好 | Umbriel TOML（受管片段） | 说明 |
| --- | --- | --- |
| `input.keyboard.xkb.layout "us"` | `[input.keyboard] layout = "us"` | 等价。 |
| `input.keyboard.numlock` | `[input.keyboard] numlock_toggle = true` | 只设置首个键盘的初始 NumLock 状态。 |
| `input.touchpad.tap` | `[input.touchpad] tap = true` | 等价。 |
| `input.touchpad.natural-scroll` | `[input.touchpad] natural_scroll = true` | 等价。 |
| `layout.gaps 8` | `[layout] gap = 8` | 等价（8 也是默认值）。 |
| 全局圆角 12 | `[appearance] corner_radius = 12` | `clip-to-geometry` 无需单独键。 |
| 全局焦点环宽 2、活动色 `#8caaee99`、非活动 `transparent` | `[appearance] border_width = 2`；`[colors.border] focused = "#8caaee99"`、`unfocused = "#00000000"` | 近似：Umbriel 的 border 与原 niri 焦点环不是同一套渲染。 |
| layout shadow `on`、`softness 28`、`offset 0,0` | `[appearance.shadow] enabled = true`、`softness = 28`、`offset_x = 0`、`offset_y = 0` | 仅映射这三项，见未迁移。 |
| kitty 终端模糊 | `[[window_rule]] match.app_id = '^kitty$'`、`blur = true` | 原 `window-rule background-effect blur`。 |
| Noctalia 浮窗 | `[[window_rule]] match.app_id = '^(noctalia|dev[.]noctalia[.]Noctalia)$'`、`default_floating = true` | 同时覆盖简短 app_id 与上游示例的 `dev.noctalia.Noctalia`。 |
| Noctalia 层模糊（bar、notification、dock、panel、attached-panel、osd、desktop-widget） | 两条 `[[layer_rule]]` | 取自上游 `examples/config.toml`：`blur = true`、`blur_ignore_alpha = 0.4`、`blur_popups = true`；面板/通知/停靠/OSD 额外 `blur_optimized = false`。 |
| P1 全局模糊 | `[appearance.blur] radius = 3`、`enabled = true` | 主配置与片段同值，保持 P1 现状。 |

## 未迁移（明确不等价）

| 原 niri 偏好 | 现状与原因 |
| --- | --- |
| `niri_inject_binds` 的额外快捷键与 niri 内置键位（原 138 条） | **未迁移**。Umbriel `keybinds` 是另一套 action 模型，且定义 `[keybinds]` 会整体替换内置键位表；不把 KDL 行自动翻译，继续使用 Umbriel 内置键位。需要时人工按 Umbriel action 逐条重写。 |
| 输出 `scale 2`（`OUTPUT_SCALE=2`） | P1 嵌套场景：`umbriel-p1.toml` 主配置写入 `[output."WL-1"] scale = 2.0`，外层 niri `anland-0` 由 `configure_umbriel_outer_config` 固定为 `scale 1`，使 WL-1 获得 3408x2272 模式并以 1704x1136 逻辑尺寸 2x 渲染，外层按 1:1 呈现。原生 Anland 配置 `/etc/umbriel-native-desktop.toml` 的 `[output."ANLAND-1"] scale = 2.0` 在设备实测中于重连后触发 zink `EGL_BAD_ALLOC` 与重连循环，当前保持 `scale = 1.0`，待后续定位。其他输出仍按 `umbriel outputs` 实测后配置；受管 TOML 片段不写输出规则。 |
| `background-color "transparent"` | 未映射；Umbriel 无对应键。 |
| `window-rule draw-border-with-background false` | 未映射；Umbriel 无对应键。 |
| shadow `spread 6`、`draw-behind-window false`、活动/非活动双色（`#b6c7e795` / `#00000045`） | 未映射；Umbriel 只有 `enabled/softness/offset_x/offset_y` 与单一 `colors.shadow`。 |
| 焦点环的完整语义（仅活动显示、宽度 2 等） | 仅近似为 `border_width` + `colors.border`；不等价。 |
| `layer-rule noctalia-wallpaper place-within-backdrop true` | 未映射；Umbriel 无此键。 |
| `debug honor-xdg-activation-with-invalid-serial` | 未映射；Umbriel 的激活规则不同，不改写其默认。 |
| `spawn-at-startup fcitx5-dbus` 写入 niri KDL | Umbriel 下跳过 KDL 改写；P1 `autostart` 仍只有 `umbriel-nested-shell`，fcitx5 由 `step_fcitx5` 安装的用户服务提供，真实会话中是否可用仍待真机验证。 |
| `xwayland-satellite` 包装与 niri 输出规则 | 不迁移；Umbriel 自带 `general.xwayland=true` 的 Xwayland。 |
| `install-material-you-theme.sh` 的 niri 配色 include 与 `niri msg action load-config-file` | 未迁移；仍只服务 niri，Umbriel 主题联动另行处理。 |

## 验证状态

- 本地：`bash -n`、`sh -n` 通过；三个 TOML 文件经 Python `tomllib` 解析通过；受管片段 25 个键全部在 v1.1.0 文档键白名单内；按文档语义模拟 include 合并，验证了 P1 的 `autostart` 与 `[environment]` CPU fallback 不被用户层覆盖；mock root 下 `step_umbriel` 的 dry-run、真实写入、重跑保留用户覆盖、niri 跳过均有日志（见 `DroidSpaces/.references/evidence/20261227-umbriel-impl/prefs-toml-verify/`）。
- 设备：本轮按主 agent 指示未再触碰设备。新生成的 TOML 片段与 P1 组合**尚未**经设备 `/usr/bin/umbriel config validate` 实测；修改前对设备现有 P1 配置的只读校验结果为 `valid: true`。上线前应在候选构建或设备 `/tmp` 对候选文件补做一次 `umbriel config validate -c <候选 P1 配置>`。
- 本地合并模拟与键白名单不是 Umbriel 校验器；以 `umbriel config validate` 为准。
