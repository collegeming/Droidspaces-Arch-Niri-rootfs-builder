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

`step_umbriel` 在 `umbriel` 可执行且非 `PREFERENCES_ROOT` 模式的构建环境里会运行 `umbriel config validate -c /usr/local/share/droidspaces/umbriel-p1.toml` 校验最终组合配置；校验失败时回滚受管片段并记警告，以可选 include 缺失的方式保住 P1 的安全默认。`PREFERENCES_VERSION` 已升到 `2026.12.30`，避免旧 manifest 跳过新步骤。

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
| 默认半屏平铺 | `[layout.scrolling] default_extent_fraction = 0.5`、`center_underfull_strip = true`、`center_focused = "never"` | 与设备 niri 版本一致；新终端默认占一半宽度。 |
| 拖动平铺窗口边缘调整 | `[input] tiled_edge_resize = true` | 设备上已启用；用户可在自己的 TOML 覆盖。 |

## 从 niri 同步到 Umbriel 的其他偏好

以下项目已从设备 `Arch-Niri` 容器同步到 `Arch-Umbriel`，并固化进 builder 资产：

- Noctalia `settings.toml`：顶栏 `network_tx`/`network_rx`；`source=wallpaper`、`wallpaper_scheme=m3-content`、`sync_color_scheme=true`；默认壁纸与 `anland-0`、`WL-1`、`ANLAND-1` 输出壁纸；三个输出的锁屏登录框控件。深/浅色由 hook 按壁纸平均亮度设置 `theme-mode-set dark/light`；Noctalia 内置 `mode="auto"` 只按日出日落，不读取壁纸明暗。六个外壳面板（`launcher`、`clipboard`、`control_center`、`wallpaper`、`session`、`polkit`）的 `*_placement` 均为 `attached`，`floating_offset=0`、`transparency_mode="glass"`；Mali GPU 内存管理插件 `budget_placement="attached"`。这组值同时写入 `config.toml` 的 `[shell.panel]` 与 `settings.toml` 的 `[shell.panel]`、`[plugin_settings."collegeming/mali-gpu"]`，Niri 与 Umbriel 共用；`settings_window_translucent=false`。
- Noctalia 官方 Umbriel Companion 插件：`noctalia/umbriel-companion` v1.4.1（MIT，plugin API 54），完整目录固化在 `assets/noctalia/plugins/umbriel-companion/`，构建时离线安装到 `~/.local/share/noctalia/plugins/umbriel-companion/`；`settings.toml` 启用插件，`bar.default.end` 在 `wallpaper` 后加入 `bar`，`[widget.bar]` 指定 `type="noctalia/umbriel-companion:bar"`。顶栏显示当前工作区布局或子映射，点击打开吸附面板，滚轮切换布局；非 Umbriel 会话自动隐藏。上游：<https://github.com/noctalia-dev/official-plugins/tree/main/umbriel-companion>。
- `noctalia/theme-dynamic.toml`：启用 Nyxuri 模板；`nyxuri/templates/` 提供 GTK3、GTK4、niri 焦点环和 palette 四个模板。
- 本地壁纸包：`assets/wallpapers/` 包含 48 张筛选后的壁纸，与独立壁纸仓库 [collegeming/wallpapers](https://github.com/collegeming/wallpapers)（按风格/内容分类）同步；构建时全部安装到 `~/图片/Wallpapers/`；默认壁纸为 `fuji_evening.webp`（3840×2160，502,324 字节，SHA-256 `4a96d02b0e80284894bf17510c55b1454130242cedc389fc3e486042331035bf`）。长边超过 3840 的壁纸统一缩到 3840，避免 Noctalia 在 MaliBridge/Zink 下申请纹理显存失败而显示黑屏。粉灰/柔光粉紫风格仅保留 `temple_dusk` 一张代表；`tiderift_shore` 作为偏好的高饱和青绿奇幻海岸保留。本轮新增 10 张高饱和暮色自然/奇幻冒险壁纸（`cottages_river`、`blue_meadow`、`twilight_cliff`、`forest_rider`、`fern_boardwalk`、`emerald_valley`、`glow_forest`、`treehouse_haven`、`turquoise_cabin`、`fantasy_town`）；后续按候选补充 `mountains`、`river` 两张（上游仅 1920×1080；`glow_forest` 即候选 `landscape2`）。
- kitty：`themes/noctalia.conf` 由 Noctalia 动态渲染，`kitty.conf` 末尾 include；Frappé 仅保留作回退。
- GTK4：去掉 `gtk-application-prefer-dark-theme=true`，改由 Noctalia 的 `color-scheme` 驱动；`gtk-4.0/gtk.css` 提供首启样式。
- 资产中的 `/home/colle` 路径在安装时替换为实际 `$USER_HOME`；`noctalia-location-sync` 继续按公网 IP 更新位置，不把个人城市写入默认值。
- Noctalia 核心 5.8 只读取本地壁纸目录，没有内置在线订阅；官方插件 `noctalia/wallhaven` 可浏览并下载 Wallhaven 壁纸到本地目录，社区插件 `daily-wallpaper` 可拉取 Bing/NASA 每日图。builder 默认离线壁纸包，不默认启用在线插件。

## 未迁移（明确不等价）

| 原 niri 偏好 | 现状与原因 |
| --- | --- |
| `niri_inject_binds` 的额外快捷键与 niri 内置键位（原 138 条） | **未迁移**。Umbriel `keybinds` 是另一套 action 模型，且定义 `[keybinds]` 会整体替换内置键位表；不把 KDL 行自动翻译，继续使用 Umbriel 内置键位。需要时人工按 Umbriel action 逐条重写。 |
| 输出 `scale 2`（`OUTPUT_SCALE=2`） | P1 嵌套场景：`umbriel-p1.toml` 写入 `[output."WL-1"] scale = 2.0`，外层 niri `anland-0` 由 `configure_umbriel_outer_config` 固定为 `scale 1`，使 WL-1 以 1704x1136 逻辑尺寸 2x 渲染。原生 `zc3` 由 `prepare-dmabuf-profile.sh` 生成 `desktop.toml`，`[output."ANLAND-1"] scale = 2.0`，已在设备上通过 31 分 52 秒运行和两次重连验证；受管 TOML 片段不写输出规则。 |
| `background-color "transparent"` | 未映射；Umbriel 无对应键。 |
| `window-rule draw-border-with-background false` | 未映射；Umbriel 无对应键。 |
| shadow `spread 6`、`draw-behind-window false`、活动/非活动双色（`#b6c7e795` / `#00000045`） | 未映射；Umbriel 只有 `enabled/softness/offset_x/offset_y` 与单一 `colors.shadow`。 |
| 焦点环的完整语义（仅活动显示、宽度 2 等） | 仅近似为 `border_width` + `colors.border`；不等价。 |
| `layer-rule noctalia-wallpaper place-within-backdrop true` | 未映射；Umbriel 无此键。 |
| `debug honor-xdg-activation-with-invalid-serial` | 未映射；Umbriel 的激活规则不同，不改写其默认。 |
| `spawn-at-startup fcitx5-dbus` 写入 niri KDL | Umbriel 下跳过 KDL 改写；P1 `autostart` 仍只有 `umbriel-nested-shell`，fcitx5 由 `step_fcitx5` 安装的用户服务提供，真实会话中是否可用仍待真机验证。 |
| `xwayland-satellite` 包装与 niri 输出规则 | 不迁移；Umbriel 自带 `general.xwayland=true` 的 Xwayland。 |
| `install-material-you-theme.sh` 的 niri 配色 include 与 `niri msg action load-config-file` | 已由 Noctalia `theme-dynamic.toml` + `nyxuri/templates/niri-glow-material-you.kdl` 接管；模板同时服务 niri 与 Umbriel 的动态取色。 |

## 验证状态

- 本地：`bash -n`、`sh -n` 通过；三个 TOML 文件经 Python `tomllib` 解析通过；受管片段 25 个键全部在 v1.1.0 文档键白名单内；按文档语义模拟 include 合并，验证了 P1 的 `autostart` 与 `[environment]` CPU fallback 不被用户层覆盖；mock root 下 `step_umbriel` 的 dry-run、真实写入、重跑保留用户覆盖、niri 跳过均有日志（见 `DroidSpaces/.references/evidence/20261227-umbriel-impl/prefs-toml-verify/`）。
- 设备：P1 组合已通过设备 `umbriel config validate`；原生 `zc3` 的 `desktop.toml` 通过 `umbriel config validate --json`，并在真机验收中验证半屏 836×1080、2x 缩放与 DMA-BUF。新增的 Noctalia/kitty/GTK4 资产来自设备 `Arch-Niri` → `Arch-Umbriel` 的实际同步文件，默认壁纸 SHA-256 已核对。
- 本地合并模拟与键白名单不是 Umbriel 校验器；以 `umbriel config validate` 为准。
