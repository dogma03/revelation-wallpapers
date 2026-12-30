"""Import numbered ANSI colours and render custom palettes in pywal format."""
import fcntl
import json
import os
from pathlib import Path
import re
import sys
import tempfile

catalog = Path(os.getenv("XDG_CONFIG_HOME") or Path.home() / ".config") / "kiroshi-palettes.json"
builtin = {"purple-white palette": (
    "#381b66 #B9A3DB #C1AEDF #C7B6E2 #D7CCEA #E3DAF0 #F7F5FA #cdc6d8 "
    "#7f768e #B9A3DB #C1AEDF #C7B6E2 #D7CCEA #E3DAF0 #F7F5FA #cdc6d8"
).split()}


def label(ru, en):
    return en if os.environ.get("KIROSHI_LANGUAGE") == "en" else ru


def saved():
    try:
        return json.loads(catalog.read_text())
    except FileNotFoundError:
        return {}


def parse(text):
    rows = [line.strip() for line in text.splitlines() if line.strip()]
    if not rows:
        raise ValueError(label("Вставьте название и 16 строк цветов", "Paste a name and 16 color lines"))
    name = rows.pop(0)
    if len(name) > 80:
        raise ValueError(label("Название должно быть короче 81 символа", "Use at most 80 characters for the name"))
    colors = {}
    for line in rows:
        match = re.fullmatch(r"color(1[0-5]|[0-9])\s+(#[a-fA-F0-9]{6})(?:\s+(\d+,\s*\d+,\s*\d+))?", line)
        if not match:
            raise ValueError(label(f"Проверьте строку «{line[:48]}»", f"Check the line “{line[:48]}”"))
        index, value, rgb = match.groups()
        if index in colors:
            raise ValueError(label(f"color{index} указан дважды", f"color{index} appears twice"))
        if rgb and tuple(map(int, rgb.split(","))) != tuple(bytes.fromhex(value[1:])):
            raise ValueError(label(f"У color{index} значения HEX и RGB различаются", f"HEX and RGB values for color{index} differ"))
        colors[index] = value
    if len(colors) != 16:
        raise ValueError(label("Нужны все цвета от color0 до color15", "Include every color from color0 to color15"))
    return name, [colors[str(i)] for i in range(16)]


def add(text):
    name, colors = parse(text)
    catalog.parent.mkdir(parents=True, exist_ok=True)
    with catalog.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        data = saved()
        if any(key.casefold() == name.casefold() for key in (*builtin, *data)):
            raise ValueError(label("Палитра с таким названием уже есть", "A palette with that name already exists"))
        data[name] = colors
        with tempfile.NamedTemporaryFile(dir=catalog.parent, mode="w", delete=False) as f:
            tmp = Path(f.name)
            try:
                json.dump(data, f, ensure_ascii=False)
                f.flush()
                tmp.replace(catalog)
            finally:
                tmp.unlink(missing_ok=True)


def mix(a, b, amount):
    channels = zip(bytes.fromhex(a[1:]), bytes.fromhex(b[1:]))
    return "#" + bytes(round(x + (y - x) * amount) for x, y in channels).hex()


def luminance(color):
    channels = (v / 255 for v in bytes.fromhex(color[1:]))
    return sum(w * (v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
               for w, v in zip((0.2126, 0.7152, 0.0722), channels))


def scheme(colors, wall):
    background = mix(min(colors, key=luminance), "#000000", 0.60)
    foreground = max(colors, key=luminance)
    # Keep even very dark imported palettes legible on the slightly raised panels.
    def readable(value, ratio):
        while (luminance(value) + 0.05) / (luminance(background) + 0.05) < ratio:
            value = mix(value, "#ffffff", 0.12)
        return value
    foreground = readable(foreground, 8)
    accent = readable(colors[4], 5.5)
    return {"wallpaper": wall, "special": dict(background=background, foreground=foreground, cursor=accent),
            "ui": {"accent": accent}, "colors": {f"color{i}": value for i, value in enumerate(colors)}}


if __name__ == "__main__":
    try:
        cmd, *args = sys.argv[1:]
        if cmd == "add":
            add(args[0])
        elif cmd == "list":
            print(json.dumps({"custom:" + name: scheme(colors, "") for name, colors in (builtin | saved()).items()}))
        elif cmd == "get":
            name, wall = args
            print(json.dumps(scheme((builtin | saved())[name], wall)))
    except (KeyError, ValueError, OSError) as exc:
        sys.exit(str(exc))
