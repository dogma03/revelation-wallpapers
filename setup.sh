#!/bin/sh
# Optional pywal environment for computers without wal.
set -eu
mkdir -p "$HOME/Wallpapers"
if command -v wal >/dev/null 2>&1 && python3 -c 'from pywal import colors' 2>/dev/null; then
    exit 0
fi
app="${XDG_DATA_HOME:-$HOME/.local/share}/revelation-wallpapers/venv"
python3 -m venv --system-site-packages "$app"
"$app/bin/python3" -m pip install 'pywal16==3.8.15'
