#!/usr/bin/env bash
# Apply colors without touching the compositor's wallpaper or re-rendering its filter.
set -euo pipefail
venv="${XDG_DATA_HOME:-$HOME/.local/share}/revelation-wallpapers/venv"
if [[ -x "$venv/bin/wal" && -x "$venv/bin/python3" ]]; then
    export PATH="$venv/bin:$PATH" KIROSHI_PYWAL_PYTHON="$venv/bin/python3"
fi
state="${XDG_STATE_HOME:-$HOME/.local/state}/kiroshi"
cache="${PYWAL_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/wal}"
mkdir -p "$state"
exec 9>"$state/wallpaper.lock"
flock 9
work=$(mktemp -d "$state/palette.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
display=""
source_wall=""
if [[ -s "$state/wallpaper" ]]; then
    source_wall=$(cat "$state/wallpaper")
    display="$source_wall"
    if [[ -s "$state/wallpaper-filter" ]]; then
        read -r effect strength slot ascii < "$state/wallpaper-filter"
        if [[ $ascii == ascii || ( $effect != none && $strength != 0 ) ]]; then display="$state/filtered-$slot.png"; fi
    fi
elif [[ -s "$cache/wal" ]]; then
    display=$(cat "$cache/wal")
    source_wall="$display"
fi
"$(dirname "$0")/../kiroshi-palette" "$source_wall" "$1" > "$work/theme.json"
image_args=()
if [[ -n $display ]]; then image_args=(-i "$display"); fi
if [[ $1 != custom:* ]]; then
    wal -q -n "${image_args[@]}" --theme "$work/theme.json"
fi
python3 "$(dirname "$0")/mango-borders.py" "$work/theme.json" "$1" || echo "Revelation: не удалось обновить рамку MangoWM" >&2
if [[ $1 == custom:* ]]; then mv -f -- "$work/theme.json" "$state/interface-colors.json"; fi
printf '%s\n' "$1" > "$work/preset"
mv -f -- "$work/preset" "$state/wallpaper-preset"
