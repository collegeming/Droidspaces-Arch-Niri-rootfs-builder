# Umbriel 候选 rootfs 与原 niri 偏好的对应关系

审计对象：`scripts/preferences/apply-preferences.sh`（`PREFERENCES_VERSION=2026.11.10`）与 `build-umbriel-rootfs.yml`。结论：**此前没有应用。** 首次接入 Umbriel 时 workflow 固定 `APPLY_PREFERENCES: "false"`，因此新构的 Umbriel 归档没有跑偏好脚本；设备上早期 `Arch-Umbriel` 是从 r108 基础镜像展开的，看到的 GTK/kitty/Noctalia 配置是 r108 的遗留，不能代表新归档已经应用。提交 `9c141c2` 起重开，并保护 Umbriel 不走 niri KDL 改写。

## 已可应用的通用步骤

在 `build-umbriel-rootfs.yml` 中 `apply_preferences` 输入默认 `true`，`APPLY_PREFERENCES` 传入构建。`desktop_present()` 已把任何非 `none` 的 `DESKTOP` 视为存在，以下步骤对 Umbriel 正常执行：`pacman_mirrors`、`archlinuxcn`、`packages`、`maple_font`、`rime_ice`、`locale`、`environment`、`fontconfig`、`gtk_settings`、`nvim`、`kitty`、`fish`、`fcitx5`、`nemo`、`noctalia`、`user_dirs`、`skel`、`services`。其中 `step_noctalia` 写入 `~/.config/noctalia/config.toml`、`~/.local/state/noctalia/settings.toml` 并安装 Mali GPU 监控插件；`step_fcitx5` 仍负责中文输入法配置、`fcitx5-dbus` 包装器与用户服务。`step_environment` 的 GTK/fcitx 环境变量与 `TMPDIR=/tmp` 同样适用。

## 不自动适用、需要 Umbriel TOML 改写的专属项

`apply-preferences.sh` 的 `step_niri_ime_autostart` 与 `step_niri_extra` 都写 `~/.config/niri/config.kdl`（以及 `/etc/skel` 与 niri 默认配置）。在 Umbriel 候选里这是外层 Anland 传输的配置。若不跳过，它们会重新给外层加 Noctalia 自启动、追加 niri 键位/窗规，破坏 P1 全屏 nested 的结构。因此 `desktop_is_umbriel` 为真时这两步明确 `skip`，不再触碰。

尚未等价的 niri 专属偏好（Umbriel 1.1.0 是另一套 TOML 动作模型，不能把 KDL 行直接翻译）：

| niri 原偏好 | Umbriel 现状 |
| --- | --- |
| `niri_extra` 的透明背景、焦点环、阴影、圆角12、终端模糊、层规则、Noctalia 浮动 | 无自动生成；当前只保留 P1 TOML 的全局 `[appearance.blur] radius=3`。Umbriel 的 window_rule/layer_rule 需专门 TOML 模板，未完成等价映射。 |
| `niri_inject_binds` 的额外快捷键与 niri 内置键位 | 未迁移。Umbriel 默认键盘表不同；`Mod`→`Alt`(nested) 与 niri 的 Super 语义不能照搬。原 138 条键位需人工筛选到 Umbriel action 模型。 |
| `niri_ime_autostart` 给 niri 的 `spawn-at-startup fcitx5-dbus` | 不写 niri KDL。P1 的 `umbriel-p1.toml` autostart 当前只有 `umbriel-nested-shell`；`fcitx5-dbus` 主要靠用户 systemd 服务（`step_fcitx5` 已装）。是否由 `umbriel` 的 `[general] autostart` 再覆盖需真机实测。 |
| `xwayland-satellite` 包装与 niri 输出规则 | Umbriel 自带 `[general] xwayland=true` 的 Xwayland，无需 satellite。 |
| `install-material-you-theme.sh` 的 niri 配色 include 与 post-hook `niri msg action load-config-file` | 建镜像时仍会装模板池，但 niri 写法不适用；Umbriel 主题联动未迁移。 |

## 下次候选构建

用新的唯一 `image_version`（如 `umbriel-preferences-20261227-r1`）触发 `build-umbriel-rootfs.yml`。默认 `apply_preferences=true`；若传 `false` 则复现旧的“无通用偏好”状态。构建后看 `/var/lib/droidspaces-preferences/manifest.env` 的 `PREFERENCES_STATUS=applied`（允许 `niri_ime_autostart`、`niri_extra` 记在 skipped，不作为失败），并抽验 `~/.config/gtk-3.0/gtk.css`、`~/.config/kitty/kitty.conf`、`~/.config/fcitx5/config`、`~/.config/noctalia/config.toml`。现有候选 `Arch-Umbriel` 是 r108 展开的，不是从这次新 workflow 归档导入；后续重建归档前不要把“设备现在有偏好文件”当作新归档已应用。
