English | [中文](README.md)

# Droidspaces Arch + Noctalia / Fedora + KDE RootFS Builder (XRING-O3)

This repository was formerly `Droidspaces-Arch-Niri-rootfs-builder`; it is now **`Droidspaces-Arch-Noctalia-rootfs-builder`**. Old GitHub URLs redirect. The default branch remains `xring-o3-mali`.

It builds ARM64 Droidspaces rootfs archives for the **Xiaomi Pad 9 Pro Max (M367FC / XRING-O3 / Android 17 / Mali-G2-Ultra-NX)**:

| System | Desktop | Default session |
| --- | --- | --- |
| Arch Linux | Umbriel + Noctalia | Pure native Anland zero-copy (no niri); release also carries reusable stage/ICD assets |
| Arch Linux | niri + Noctalia | `niri-anland` |
| Fedora 45 | KDE Plasma 6.8 | Anland-patched KWin |

All three use the same XRING-O3 Mali stack, device profile, `desktop-session` orchestration and preference pipeline.

## Common device prerequisites

1. Obtain temporary root with **CVE-2026-98260** and install **KernelSU + lkm4ctr 4.0.5**. Root is lost on reboot. Verify `droidspaces check --json` reports `"requirements_met":1`.
2. Install **Droidspaces 7.6.0** (verified on the current device; CLI is `/data/local/Droidspaces/bin/droidspaces`).
3. Install upstream **Anland 5.24** (`Anland-v5.24.apk` and `anland-daemon.zip`). This repository does not modify Anland itself and does not publish a custom Anland APK.
4. Install the host MaliBridge bundle `xring-o3-mali-host-2026.11.08-2` or its KSU zip from [`collegeming/xring-o3-droidspaces-package`](https://github.com/collegeming/xring-o3-droidspaces-package/releases/tag/xring-o3-mali-host-2026.11.08-2). Run `start-bridge.sh`, `anland-link.sh` and `verify-host.sh`; update `host.env` for the container name.
5. Use Mali stack `2026.11.12-v1` (pinned in the build workflows). Container config: `enable_anland=1`, `enable_gpu_mode=1`, `bind_mounts=/dev/dma_heap:/dev/dma_heap`. Open the Anland consumer window with `SecondaryActivity --es socket_path <container-socket> --es window_name <name>`.

See [`docs/xring-o3-deploy.md`](docs/xring-o3-deploy.md) for the full per-system deployment guide and rollback commands.

## Workflows and releases

- **`.github/workflows/build-xring-o3-release.yml`** — choose `all`, `arch-umbriel`, `arch-niri` or `fedora-kde`; builds the selected rootfs images and, for Umbriel, the native Anland stage and zero-copy ICD; publishes one GitHub Release containing all selected systems, `SHA256SUMS`, `install-umbriel-native-release.sh` and the deployment guide. `image_version` is also the immutable Release tag.
- `build-rootfs-releases.yml` / `-en.yml` — generic single-system builds; `desktop` now includes `Umbriel`. With `device_profile=xring-o3`, only Arch+niri, Arch+umbriel and Fedora-45+kde are accepted.
- `build-umbriel-rootfs.yml` — legacy P1 nested Arch+Umbriel fallback/debug only; not part of the three-system Release.
- `umbriel-native-anland-build.yml` — builds the native Anland wlroots/Umbriel stage and the MaliBridge zero-copy client ICD; also called by the three-system workflow.
- `build-anland-kde-packages.yml` — builds Anland-patched KWin RPMs for Fedora 45 into the versioned `anland-kde-packages-20261230` Release.

Pinned upstreams: wlroots `0.20.3`, Umbriel `v1.1.0`, Anland `5.24`, xring kit `c3a4ea4a…`.

## Arch + Umbriel: pure native zero-copy rootfs

The three-system workflow builds the native Anland stage/ICD first, embeds them into the Arch+Umbriel rootfs, generates the `zc3` profile, removes the P1 `desktop-session.service` autostart and enables `umbriel-native-session.service` by default. **The image does not install niri-anland/niri**; Umbriel's native Anland backend drives `ANLAND-1` directly. The Release also contains:

- `umbriel-native-stage-*.tar.gz` — wlroots 0.20.3 with the in-tree Anland output backend, Umbriel patches, `libdisplay_producer.so`;
- `umbriel-linear-icd.tar.gz` — MaliBridge zero-copy clients (`desktop`, `hook-fixed`, etc.);
- `install-umbriel-native-release.sh` — verifies checksums, installs the stage/session, creates an isolated `zc3` DMA-BUF profile, and leaves the running session untouched.

These assets are for manual upgrades/repairs or adding the native profile to another rootfs. Run the installer inside the container as root if needed; it leaves the running session untouched.

## Preferences

Assets live under `scripts/preferences/assets/` and are applied by `scripts/preferences/apply-preferences.sh` during rootfs build.

- **Umbriel TOML layers**: managed `/usr/local/share/droidspaces/umbriel-preferences.toml` (rebuilt from `assets/umbriel/preferences.toml`) and optional user `~/.config/umbriel/preferences.toml` (template only when missing; existing user content is preserved). The managed fragment defaults to half-screen scrolling tiling (`default_extent_fraction = 0.5`) and edge resizing (`tiled_edge_resize = true`); users can override keys in their own file.
- **Synced niri → Umbriel preferences**: Noctalia dynamic theming (`theme-dynamic.toml`), Nyxuri templates (`~/.config/nyxuri/templates/`), kitty `themes/noctalia.conf` and its include, GTK4 without forced dark mode, Noctalia bar network widgets, Fuji evening default wallpaper, and lockscreen widgets for `anland-0`, `WL-1` and `ANLAND-1`.
- **Wallpaper-driven dark/light mode**: Noctalia's built-in `mode="auto"` follows the sunrise/sunset schedule, not wallpaper brightness. The default is `mode="dark"`, and `noctalia-wallpaper-mode` hooks on `started` and `wallpaper_changed` sample the current wallpaper's average luminance with ffmpeg (dark below 0.50, light otherwise).
- **Noctalia panels attached to the bar**: all six shell panels (`launcher`, `clipboard`, `control_center`, `wallpaper`, `session`, `polkit`) use `*_placement="attached"` with `floating_offset=0` and `transparency_mode="glass"`; the Mali GPU memory plugin uses `budget_placement="attached"`. The same values live in both the base `config.toml` and the override `settings.toml`, shared by Niri and Umbriel. The settings window is a normal application window, not a layer panel, so it cannot attach to the bar (`settings_window_translucent=false`).
- **Umbriel Companion plugin**: the complete Noctalia official `noctalia/umbriel-companion` v1.4.1 directory (MIT, plugin API 54) is vendored under `scripts/preferences/assets/noctalia/plugins/umbriel-companion/` and installed offline by `apply-preferences.sh` to `~/.local/share/noctalia/plugins/umbriel-companion/` (local plugin directory, taking precedence over the official source). `settings.toml` enables it in `[plugins].enabled`, adds `bar` after `wallpaper` in `bar.default.end`, and sets `[widget.bar] type = "noctalia/umbriel-companion:bar"`: the bar shows the focused layout or submap icon/name, clicking opens the attached layout/window panel, and scrolling cycles layouts; the plugin hides itself outside an Umbriel session. Upstream: <https://github.com/noctalia-dev/official-plugins/tree/main/umbriel-companion>.
- **Capture shortcuts**: F1 region capture and F3 clipboard pin use `mark-shot`. `scripts/configure-mark-shot.sh` installs `mark-shot-bin` for both Arch-Niri and Arch-Umbriel, and `scripts/umbriel/umbriel-keybinds.toml` binds `F1 -> spawn /usr/bin/mark-shot` and `F3 -> spawn /usr/bin/mark-shot --pin-clipboard`. Gold's Anland profile maps the keyboard top row to F1–F12 for the container desktop, while Fn-layer system keys use the `android_mapping` channel (`Xiaomi Keyboard SysKeys`) back to Android; the two paths must not be merged.
- **Native Umbriel session services**: `scripts/umbriel/native/umbriel-native-desktop` runs `fix-magpie-user-desktop --ensure` before starting the compositor; after the socket appears it imports `WAYLAND_DISPLAY=wayland-0` and `XDG_CURRENT_DESKTOP` into the systemd user environment, restarts `xdg-desktop-portal-gtk`, and starts `noctalia-location-sync`. This matches the niri/P1 `start-desktop-session.sh` behavior; an existing live session needs a native Umbriel restart to load the new wrapper.
- Paths written as `/home/colle` in assets are replaced with the real user home during installation, so custom usernames work. The builder keeps no copy of the wallpapers: `scripts/preferences/install-wallpapers.sh` fetches the categorized collection at https://github.com/collegeming/wallpapers at build time (default `main`; `WALLPAPERS_REF` can pin a tag or commit), checks the `manifest.json` count and default wallpaper, stages it in `/usr/local/share/droidspaces/wallpapers/`, and installs it to `~/图片/Wallpapers/`. The collection currently has 39 images (night city, Japanese, nature, anime fantasy, cozy life, sci-fi, cosmic abstract); the default is `fuji_evening.webp`. Wallpapers wider or taller than 3840 pixels were downscaled to a 3840-pixel long edge to stay within the MaliBridge/Zink texture memory limit. The installed `/usr/local/share/droidspaces/install-wallpapers.sh` can refresh the set at runtime; `ember_city_night` (anime-fantasy, 3840x2160 smoothed) was restored after user confirmation, and `mountains`/`river` were AI-upscaled from 1080p to 3840x2160 and synced. Noctalia 5.8 has no built-in online wallpaper subscription; the official `noctalia/wallhaven` plugin can browse/download Wallhaven images into the local wallpaper directory, and the community `daily-wallpaper` plugin fetches Bing/NASA images. Neither plugin is enabled by default.
- Noctalia location is not hard-coded: `noctalia-location-sync` updates it from the public IP.
- Fedora KDE uses `scripts/configure-fedora-kde.sh` instead of the Arch preference script.

## GPU / zero-copy boundaries

- Do not create `renderD128`, overwrite system Mesa, or run global `ldconfig`. Chromium/Electron/Xwayland use distribution Mesa + adapted ICD; WebKit uses `libdrmfake`; containers have no user namespaces.
- Native Umbriel `zc3` was verified on the device: 3408×2272@120, 2x scale, Noctalia/kitty sharing 6/3 DMA-BUF inodes with the compositor, a new terminal with 3 DMA-BUFs and 0 SHM pools, 31m52s uptime without restart or budget refusal. The legacy P1 nested workflow uses llvmpipe and is not a zero-copy path.
- Application-to-compositor DMA-BUF is evidenced; direct scanout is not claimed. Startup still logs one `Failed to pick primary buffer format` before normal output.

## Related projects

- [collegeming/xring-o3-droidspaces-package](https://github.com/collegeming/xring-o3-droidspaces-package) — host scripts, KSU modules, Mali stack bundle and niri packages.
- [Goldzxcbug/Droidspaces-rootfs-Desktop-builder](https://github.com/Goldzxcbug/Droidspaces-rootfs-Desktop-builder) — upstream template.
- [ravindu644/Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) — Droidspaces runtime.
- [ASEbrahim/MaliBridge](https://github.com/ASEbrahim/MaliBridge) — MaliBridge upstream.
- [SuperTurtleDev/anland](https://github.com/SuperTurtleDev/anland) — Anland upstream (not modified by this repository).
- [noctalia-dev/umbriel](https://github.com/noctalia-dev/umbriel) / [YaLTeR/niri](https://github.com/YaLTeR/niri) — compositors.
- [noctalia-dev/noctalia](https://github.com/noctalia-dev/noctalia) — desktop shell.
