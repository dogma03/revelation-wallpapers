#!/usr/bin/env bash
# Применить обои и палитру pywal в Mango или Hyprland.
# usage: wallpaper-set.sh <файл>
set -euo pipefail
venv="${XDG_DATA_HOME:-$HOME/.local/share}/revelation-wallpapers/venv"
if [[ -x "$venv/bin/wal" && -x "$venv/bin/python3" ]]; then
    export PATH="$venv/bin:$PATH" KIROSHI_PYWAL_PYTHON="$venv/bin/python3"
fi

wall="${1:-}"
if [ -z "$wall" ] || [ ! -f "$wall" ]; then
    echo "usage: wallpaper-set.sh <файл>" >&2
    exit 1
fi
wall="$(readlink -f "$wall")"

STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/kiroshi"
mkdir -p "$STATE_DIR"
# Serialize menu selections and startup restore, including across shell instances.
exec 9>"$STATE_DIR/wallpaper.lock"
flock 9
command -v wal >/dev/null || { echo "Revelation: требуется pywal (wal)" >&2; exit 1; }

preset="${2:-}"
if [[ -z $preset && -s "$STATE_DIR/wallpaper-preset" ]]; then
    IFS= read -r preset < "$STATE_DIR/wallpaper-preset"
fi
preset="${preset:-Auto}"
work=$(mktemp -d "$STATE_DIR/palette.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
scripts="$(dirname "$(readlink -f "$0")")"
helper="$scripts/../kiroshi-palette"
"$helper" "$wall" "$preset" > "$work/theme.json"
# Keep the original as the source for the palette and the wallpaper browser.
effect=none strength=45 slot=0
if [[ -s "$STATE_DIR/wallpaper-filter" ]]; then
    read -r effect strength slot _ < "$STATE_DIR/wallpaper-filter"
fi
effect="${3:-$effect}"
strength="${4:-$strength}"
# Read the switch, glyph set and size from a single settings revision.
read -r ascii style size < <(python3 - "${XDG_CONFIG_HOME:-$HOME/.config}/kiroshi-control.json" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding="utf-8") as file:
        prefs = json.load(file)
except (OSError, ValueError):
    prefs = {}
if not isinstance(prefs, dict):
    prefs = {}
styles = ("classic", "block", "braille", "matrix", "eye", "glitch", "hex",
          "lines", "petscii", "flow", "stars", "teletext")
style = prefs.get("asciiWallpaperStyle")
size = prefs.get("asciiWallpaperSize")
print("ascii" if prefs.get("asciiWallpaper") is True else "plain",
      style if style in styles else "classic",
      size if size in ("fine", "large") else "normal")
PY
)
# Reuse the two existing slots on restore or when switching ASCII back on.
# A change to the source, renderer or rendered file invalidates the entry.
revision() {
    LC_ALL=C TZ=UTC stat -Lc '%d:%i:%s:%y:%z' -- "$@"
}
display="$wall"
cached=false
if [[ $ascii == ascii ]]; then
    key="$effect $strength $style $size $(revision "$wall" "$scripts/wallpaper-render.sh" "$scripts/wallpaper-ascii.py")"
    for candidate in 0 1; do
        png="$STATE_DIR/filtered-$candidate.png"
        if [[ -s $png && -f $png.key && $(<"$png.key") == "$key $(revision "$png")" ]]; then
            slot=$candidate display=$png cached=true
            break
        fi
    done
fi
if [[ $cached == false && ( $ascii == ascii || ( $effect != none && $strength != 0 ) ) ]]; then
    if [[ $slot == 1 ]]; then slot=0; else slot=1; fi
    display="$STATE_DIR/filtered-$slot.png"
    bash "$scripts/wallpaper-render.sh" apply "$wall" "$effect" "$strength" "$ascii" "$style" "$size" > "$work/image.png"
    mv -f -- "$work/image.png" "$display"
    if [[ $ascii == ascii ]]; then
        printf '%s %s\n' "$key" "$(revision "$display")" > "$work/key"
        mv -f -- "$work/key" "$display.key"
    else
        rm -f -- "$display.key"
    fi
fi
desktop="${XDG_CURRENT_DESKTOP:-}"
mango=false
if [[ -n ${MANGO_INSTANCE_SIGNATURE:-} || :${desktop,,}: == *:mango:* ]]; then mango=true; fi
applied=false
if "$mango"; then
    if command -v swaybg >/dev/null && ! command -v swww >/dev/null && ! command -v awww >/dev/null; then
        cache="${PYWAL_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/wal}"
        previous=""
        if [[ -s "$cache/wal" ]]; then previous=$(cat "$cache/wal"); fi
        python3 "$scripts/swaybg-handoff.py" "$display" "$previous"

    elif [[ $preset == custom:* ]]; then
        "${KIROSHI_PYWAL_PYTHON:-python3}" -c 'from pywal import wallpaper; import sys; wallpaper.change(sys.argv[1])' "$display"
    else
        wal -q -i "$display" --theme "$work/theme.json"
        applied=true
    fi
else

    # демон обоев
    if ! pgrep -x hyprpaper >/dev/null 2>&1; then
        setsid hyprpaper 9>&- >/dev/null 2>&1 &
        # ждём, пока демон поднимется и начнёт отвечать на IPC
        for _ in 1 2 3 4 5 6 7 8 9 10; do
            if pgrep -x hyprpaper >/dev/null 2>&1 \
                && hyprctl hyprpaper listactive >/dev/null 2>&1; then
                break
            fi
            sleep 0.2
        done
    fi

    # список мониторов
    if command -v jq >/dev/null 2>&1; then
        mapfile -t monitors < <(hyprctl monitors -j 2>/dev/null | jq -r '.[].name')
    else
        mapfile -t monitors < <(hyprctl monitors 2>/dev/null | awk '/^Monitor/{print $2}')
    fi

    ((${#monitors[@]})) || { echo "Revelation: Hyprland не сообщил мониторы" >&2; exit 1; }
    for monitor in "${monitors[@]}"; do
        hyprctl hyprpaper wallpaper "$monitor,$display" >/dev/null
    done
fi
if [[ $preset != custom:* && $applied == false ]]; then
    wal -q -n -i "$display" --theme "$work/theme.json"
fi

python3 "$scripts/mango-borders.py" "$work/theme.json" "$preset" || echo "Revelation: не удалось обновить рамку MangoWM" >&2
if [[ $preset == custom:* ]]; then mv -f -- "$work/theme.json" "$STATE_DIR/interface-colors.json"; fi
printf '%s\n' "$preset" > "$work/preset"
mv -f -- "$work/preset" "$STATE_DIR/wallpaper-preset"
printf '%s %s %s %s\n' "$effect" "$strength" "$slot" "$ascii" > "$work/filter"
mv -f -- "$work/filter" "$STATE_DIR/wallpaper-filter"
# Publish the path actually put on screen, including the selected cache slot.
# A single rename keeps the lock and pointer effects on the same render.
printf '%s %s %s %s\n%s\n' "$ascii" "$style" "$size" "${work##*/}" "$display" > "$work/frame"
mv -f -- "$work/frame" "$STATE_DIR/wallpaper-frame"
tmp="$work/wallpaper"
printf '%s\n' "$wall" > "$tmp"
mv -f -- "$tmp" "$STATE_DIR/wallpaper"
printf '%s\n' "$wall"
