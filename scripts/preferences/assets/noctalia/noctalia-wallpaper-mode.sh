#!/bin/bash
# Set Noctalia dark/light mode from the current wallpaper's average luminance.
# Noctalia's built-in [theme].mode = "auto" follows the sunrise/sunset schedule,
# not the wallpaper; this hook implements wallpaper-driven mode selection.
set -u
PATH=/usr/local/bin:/usr/bin:/usr/sbin:/bin:/sbin
export PATH

logdir="${XDG_STATE_HOME:-$HOME/.local/state}/noctalia"
mkdir -p "$logdir" 2>/dev/null || true
LOG="$logdir/wallpaper-mode.log"
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$LOG" 2>/dev/null || true; }

PY=$(command -v python3 2>/dev/null || true)
[ -n "$PY" ] || PY=/usr/sbin/python3
if [ ! -x "$PY" ]; then
    log "python3 unavailable; keeping current theme mode"
    exit 0
fi

"$PY" - "$@" <<'PYTHON'
import os
import pathlib
import shutil
import subprocess
import sys
import tomllib

home = pathlib.Path.home()
state_home = pathlib.Path(os.environ.get("XDG_STATE_HOME", home / ".local/state"))
settings_path = state_home / "noctalia" / "settings.toml"
log_path = state_home / "noctalia" / "wallpaper-mode.log"

def log(message):
    try:
        log_path.parent.mkdir(parents=True, exist_ok=True)
        with log_path.open("a", encoding="utf-8") as fh:
            from datetime import datetime
            fh.write(f"{datetime.now():%F %T} {message}\n")
    except OSError:
        pass

def load_settings():
    try:
        with settings_path.open("rb") as fh:
            return tomllib.load(fh)
    except Exception:
        return {}

def current_wallpaper(settings):
    path = os.environ.get("NOCTALIA_WALLPAPER_PATH", "").strip()
    if "--startup" in sys.argv or not path:
        wp = settings.get("wallpaper", {})
        path = (((wp.get("default") or {}).get("path")) or
                ((wp.get("last") or {}).get("path")) or "")
    return path.strip()

def luminance_from_color(value):
    value = value.strip().lower()
    if value.startswith("color:#"):
        value = value.split("#", 1)[1]
    if len(value) == 8:
        value = value[:6]
    if len(value) != 6:
        return None
    try:
        r, g, b = (int(value[i:i+2], 16) for i in (0, 2, 4))
    except ValueError:
        return None
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255.0

def luminance_from_image(path):
    expanded = os.path.expanduser(path)
    p = pathlib.Path(expanded)
    if not p.is_file():
        return None
    ffmpeg = shutil.which("ffmpeg") or "/usr/bin/ffmpeg"
    if not pathlib.Path(ffmpeg).exists():
        log(f"ffmpeg unavailable for {p}")
        return None
    try:
        data = subprocess.check_output(
            [ffmpeg, "-v", "error", "-i", str(p), "-frames:v", "1",
             "-vf", "scale=64:64", "-pix_fmt", "rgb24", "-f", "rawvideo", "-"],
            stderr=subprocess.DEVNULL, timeout=25,
        )
    except Exception as exc:
        log(f"ffmpeg failed for {p}: {exc}")
        return None
    if not data or len(data) % 3:
        return None
    total = 0.0
    count = len(data) // 3
    for i in range(0, len(data), 3):
        total += 0.2126 * data[i] + 0.7152 * data[i+1] + 0.0722 * data[i+2]
    return total / count / 255.0

values = load_settings()
wallpaper = current_wallpaper(values)
if not wallpaper:
    log("no wallpaper path; keeping current theme mode")
    sys.exit(0)

if wallpaper.startswith("color:#"):
    lum = luminance_from_color(wallpaper)
else:
    lum = luminance_from_image(wallpaper)
if lum is None:
    log(f"could not read luminance for {wallpaper}; keeping current theme mode")
    sys.exit(0)

mode = "dark" if lum < 0.50 else "light"
log(f"wallpaper={wallpaper} luminance={lum:.4f} -> mode={mode}")
noctalia = shutil.which("noctalia") or "/usr/bin/noctalia"
if not pathlib.Path(noctalia).exists():
    log("noctalia binary unavailable; cannot apply mode")
    sys.exit(0)
try:
    subprocess.run([noctalia, "msg", "theme-mode-set", mode],
                   timeout=10, check=False,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
except Exception as exc:
    log(f"noctalia msg failed: {exc}")
PYTHON
