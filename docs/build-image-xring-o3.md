# 构建 XRING-O3 三种系统镜像

默认分支 `xring-o3-mali` 支持三种设备镜像：Arch + Umbriel/Noctalia、Arch + niri/Noctalia、Fedora 45 + KDE。统一入口是 `.github/workflows/build-xring-o3-release.yml`。

## 统一构建（推荐）

```bash
gh workflow run build-xring-o3-release.yml \
  -R collegeming/Droidspaces-Arch-Noctalia-rootfs-builder \
  --ref xring-o3-mali \
  -f build_scope=all \
  -f image_version=xring-o3-20261230 \
  -f custom_username=colle \
  -f publish_release=true \
  -f mark_latest=true
```

`all` 构建三套 rootfs 和 Umbriel 原生 stage/ICD，并发布为一个 Release。也可以把 `build_scope` 设为 `arch-umbriel`、`arch-niri` 或 `fedora-kde` 单独构建。`image_version` 同时是 Release 标签，已存在同名 Release 时会失败，必须换新值。

固定参数：

| 输入/参数 | 值 |
| --- | --- |
| 设备档案 | `xring-o3` |
| 显示后端 | `anland-wayland` |
| 桌面用户 | `colle`（UID 1000） |
| Mali 栈 | `2026.11.12-v1`（URL 与 SHA-256 固定在工作流） |
| 偏好 | `apply_preferences=true` |
| 桌面自启 | `desktop_autostart=true` |
| 输出缩放/模式 | `2` / `native` |

主要产物：

- `Arch-Umbriel-Droidspaces-rootfs-aarch64-<version>.tar.xz`
- `Arch-Niri-Droidspaces-rootfs-aarch64-<version>.tar.xz`
- `Fedora-KDE-Droidspaces-rootfs-aarch64-<version>.tar.xz`
- `umbriel-native-stage-<run_id>.tar.gz`、`umbriel-linear-icd.tar.gz`
- `install-umbriel-native-release.sh`、`SHA256SUMS`、`xring-o3-deploy.md`

## 单系统构建

- `build-rootfs-releases.yml`：`desktop` 选择 `Niri` / `Umbriel` / `KDE`，并填写 `device_profile=xring-o3` 与 Mali 栈 URL/SHA；Arch+niri、Arch+umbriel、Fedora-45+kde 三种组合受支持。
- `build-umbriel-rootfs.yml`：只构建 Arch + Umbriel 的 P1 嵌套 rootfs。
- `umbriel-native-anland-build.yml`：只构建 Umbriel 原生 Anland 桌面 stage 与 MaliBridge 客户端 ICD。
- `build-anland-kde-packages.yml`：构建并发布 Fedora 45 的 Anland patched KWin RPM（当前标签 `anland-kde-packages-20261230`）。

## 产物验收

1. `sha256sum -c SHA256SUMS` 与 `xz -t` 校验归档。
2. Arch+niri rootfs 内检查 `niri-default-config.kdl` 的 `anland-0` 输出块、`desktop-session.service`、`zc-launch` 与 Noctalia 配置。
3. Arch+Umbriel rootfs 内检查 `scripts/verify-umbriel-rootfs.py` 的最终 tar 校验、`umbriel-p1.toml` 的 `WL-1` scale 2、共享键位和偏好模板。
4. Fedora KDE rootfs 内检查 `rpm -q kwin` 带 `.anland`、`kde-session-env.sh`、`kwinoutputconfig.json` 与 `excludepkgs=kwin*`。
5. 原生 stage/ICD 以安装脚本在临时 root 做离线安装回归，再按 `docs/xring-o3-deploy.md` 在设备上验收 `ANLAND-1` 输出与 DMA-BUF。

完整部署见 [`xring-o3-deploy.md`](xring-o3-deploy.md)，偏好说明见 [`umbriel-preferences.md`](umbriel-preferences.md)。
