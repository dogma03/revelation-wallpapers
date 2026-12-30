"""Render a wallpaper using only coloured glyphs on an opaque black canvas."""
import argparse
from functools import lru_cache
from math import sin, sqrt
from random import Random
from struct import iter_unpack
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps


# Each digit is one row of a 3x5 bitmap. Each pair is one row at 5x7.
# The extra column and row in a cell are spacing, even on a fontless machine.
FONT = {
    " ": ("00000", "00000000000000"),
    ".": ("00002", "00000000000404"),
    ",": ("00021", "00000000040408"),
    ":": ("02020", "00040000000400"),
    ";": ("02021", "00040000040408"),
    "-": ("00700", "0000001f000000"),
    "~": ("00360", "00000916000000"),
    "+": ("02720", "0004041f040400"),
    "=": ("07070", "00001f001f0000"),
    "!": ("22202", "04040404040004"),
    "i": ("20223", "04000c0404040e"),
    "x": ("00525", "0000110a040a11"),
    "*": ("05250", "000a041f040a00"),
    "o": ("00252", "00000e1111110e"),
    "X": ("55255", "11110a040a1111"),
    "O": ("25552", "0e11111111110e"),
    "%": ("54125", "18190204081303"),
    "8": ("25252", "0e11110e11110e"),
    "M": ("57755", "111b1515111111"),
    "#": ("57575", "0a0a1f0a1f0a0a"),
    "@": ("75747", "0e11171717100e"),
    "/": ("11244", "01010204081010"),
    "\\": ("44211", "10100804020101"),
    "|": ("22222", "04040404040404"),
    "_": ("00007", "0000000000001f"),
    "^": ("25000", "040a1100000000"),
    "[": ("64446", "0e08080808080e"),
    "]": ("31113", "0e02020202020e"),
    "<": ("12421", "01020408040201"),
    ">": ("42124", "10080402040810"),
    "L": ("44447", "1010101010101f"),
    "J": ("11152", "0101010101110e"),
    "T": ("72222", "1f040404040404"),
    "7": ("71122", "1f010204080808"),
    "F": ("74644", "1f10101e101010"),
    "Y": ("55222", "11110a04040404"),
}

# Additional strokes never participate in classic silhouette matching. Keep
# both sizes explicit so even the smallest strokes land on whole pixels.
GLYPHS = FONT | {
    "'": ("22000", "04040800000000"),
    "l": ("62227", "0c04040404040e"),
    "I": ("72227", "0e04040404040e"),
    "?": ("71202", "0e110102040004"),
    "t": ("27221", "00081e08080906"),
    "f": ("32722", "0609081c080808"),
    "j": ("20115", "0200060202120c"),
    "r": ("00644", "00001619101010"),
    "c": ("00343", "00000e1010100e"),
    "v": ("00552", "00001111110a04"),
    "u": ("00557", "0000111111130d"),
    "n": ("00655", "00001619111111"),
    "z": ("00727", "00001f0204081f"),
    "U": ("55552", "1111111111110e"),
    "q": ("03531", "00000d13110f01"),
    "p": ("06564", "00001619111e10"),
    "W": ("55575", "1111111515150a"),
    "&": ("24256", "0c12140815120d"),
    "{": ("32423", "02040408040402"),
    "}": ("62126", "08040402040408"),
    "0": ("25752", "0e11131519110e"),
    "1": ("26227", "040c040404040e"),
    "2": ("71247", "0e11010204081f"),
    "3": ("71217", "1f02040601110e"),
    "4": ("55711", "02060a121f0202"),
    "5": ("74617", "1f101e0101110e"),
    "6": ("24757", "0608101e11110e"),
    "9": ("75712", "0e11110f01020c"),
    "A": ("25755", "0e11111f111111"),
    "B": ("65656", "1e11111e11111e"),
    "C": ("34443", "0e11101010110e"),
    "D": ("65556", "1e11111111111e"),
    "E": ("74647", "1f10101e10101f"),
    "·": ("00200", "00000004000000"),
    "•": ("02220", "00000e0e0e0000"),
    "✦": ("22722", "04040e1f0e0404"),
    "✧": ("22522", "04040a110a0404"),
    "⊙": ("25752", "000e1115110e00"),
    "≈": ("03636", "00091600091600"),
    "≋": ("36363", "09160009160916"),
}

# Half-width katakana from lock/CodeRain.js. The smallest Matrix cell is
# 6x8 so the same alphabet works without a system Japanese font.
KANA = {
    "ｱ": "001f0105060408", "ｲ": "010102041c0404", "ｳ": "041f111101020c",
    "ｴ": "001f040404041f", "ｵ": "021f02060a1206", "ｶ": "081f0909091106",
    "ｷ": "04041f041f0202", "ｸ": "080f091101020c", "ｹ": "081f1202020408",
    "ｺ": "001f010101011f", "ｻ": "0a0a1f0a020408", "ｼ": "0804110901021c",
    "ｽ": "001f0102040a11", "ｾ": "08081f090a0807", "ｿ": "1111090901020c",
    "ﾀ": "080f111509020c", "ﾁ": "020c041f040408", "ﾂ": "0015151501020c",
    "ﾃ": "0e001f04040408", "ﾄ": "08080c0a090808", "ﾅ": "04041f04040810",
    "ﾆ": "000e000000001f", "ﾇ": "001f010a040a10", "ﾈ": "04021f020c1504",
    "ﾉ": "01010202040810", "ﾊ": "00080a0a0a1111", "ﾋ": "1010131c10100f",
    "ﾌ": "001f0101020408", "ﾍ": "00000814020100", "ﾎ": "041f0415151504",
    "ﾏ": "001f01020c0402", "ﾐ": "0e01000e001c03", "ﾑ": "0404080809121d",
    "ﾒ": "01010906040a10", "ﾓ": "0f08081f080807", "ﾔ": "08081f090a0404",
    "ﾕ": "000e020202021f", "ﾖ": "001f010f01011f", "ﾗ": "0e001f0101020c",
    "ﾘ": "11111111010204", "ﾙ": "000a0a0a0a0b12", "ﾚ": "1010101011121c",
    "ﾛ": "001f111111111f", "ﾜ": "001f111101020c", "ﾝ": "0010090101021c",
}

# The lock screen is optional. Keep its ramps available in the standalone
# renderer too (Eye, CodeRain, TypeArt, Patterns and Fluid respectively).
EYE = " .',:;~!^ilI+?=/|tfjrcvxuonzXUO0*qp8WM#%&@"
MATRIX = "0123456789ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ"
DECODE = "01#%+=?[]{}"
HEX = "0123456789ABCDEF"
WATER = " .:;≈≋▒▓█"
ALPHABETS = {
    "matrix": MATRIX, "eye": EYE, "glitch": DECODE + "━┃░▒▓", "hex": "#" + HEX + " ",
    "lines": "─│╱╲╳", "petscii": "◢◣◤◥◇◆○●▣", "flow": WATER, "stars": "·•+✧✦⊙",
}
STYLES = ("classic", "block", "braille", *ALPHABETS, "teletext")

RAMP = " .,:;-~!i+x=o*XO%8M#@"
SIZES = {"fine": (4, 6), "normal": (6, 8), "large": (9, 12)}
MATRIX_SIZES = {"fine": (6, 8), "normal": (8, 10), "large": (12, 16)}
# Ink intensity and the number of lit pixels both drop in shadow. Lift
# mid-tone density to keep the subject readable through the black gaps.
DENSITY = bytes(round(sqrt(i * 255)) for i in range(256))


def cell_size(size, image_size, style="classic"):
    # Scale the *cell* with the source, not the finished text layer.
    scale = min(8, max(1, max(image_size) / 1920))
    sizes = MATRIX_SIZES if style == "matrix" else SIZES
    w, h = (round(n * scale) for n in sizes[size])
    if style in ("braille", "teletext"):
        pitch = round(w / 2)
        return pitch * 2, pitch * (4 if style == "braille" else 3)
    if style == "petscii":
        return h, h
    return w, h


def bitmap(char, size):
    small = size[0] < 6
    w, h = (4, 6) if small else (6, 8)
    rows = KANA[char] if char in KANA else GLYPHS[char][0 if small else 1]
    step = 1 if small else 2
    data = bytearray(w * h)
    for y in range(h - 1):
        bits = int(rows[y * step:(y + 1) * step], 16)
        for x in range(w - 1):
            if bits & (1 << (w - 2 - x)):
                data[y * w + x] = 255
    glyph = Image.frombytes("L", (w, h), bytes(data))
    if size == glyph.size:
        return glyph
    # Round the gutter to whole black pixels before scaling the strokes.
    # Otherwise shrinking a 4K wallpaper can blend two adjacent letters.
    gap = max(1, round(size[1] / h))
    body = glyph.crop((0, 0, w - 1, h - 1))
    body = body.resize(((w - 1) * 6, (h - 1) * 6), Image.Resampling.NEAREST)
    body = body.resize((size[0] - gap, size[1] - gap), Image.Resampling.BOX)
    return ImageOps.expand(body, border=(0, 0, gap, gap))


@lru_cache(maxsize=1)
def shape_table():
    """Match all 256 possible 2x4 silhouettes to the best fitting text strokes."""
    profiles = {}
    for char in FONT:
        if char == " ":
            continue
        regions = bitmap(char, (6, 8)).reduce((3, 2)).tobytes()
        mean = sum(regions) / 8
        norm = sum((v - mean) ** 2 for v in regions) ** 0.5
        profiles[ord(char)] = [(v - mean) / norm for v in regions]
    table = bytearray(256)
    for pattern in range(1, 255):
        lit = [i for i in range(8) if pattern >> i & 1]
        table[pattern] = max(profiles, key=lambda key: sum(profiles[key][i] for i in lit))
    return bytes(table)


def mosaic(pattern, size, style):
    """Block quadrants, 2x4 Braille dots or 2x3 separated Teletext tiles."""
    w, h = size
    pitch = w // 2
    if style == "teletext":
        gap = max(1, round(pitch / 10))
        tile = Image.new("L", size)
        for bit in range(6):
            if pattern >> bit & 1:
                x, y = bit % 2 * pitch, bit // 2 * pitch
                tile.paste(255, (x, y, x + pitch - gap, y + pitch - gap))
        return tile
    data = bytearray(w * h)
    step = max(1, round(w / 6))
    for y in range(h):
        for x in range(w):
            if style == "braille":
                bit = y // pitch * 2 + x // pitch
                if (pattern >> bit) & 1:
                    dx = x % pitch + 1 - pitch / 2
                    dy = y % pitch + 1 - pitch / 2
                    cover = pitch / 2 - (dx * dx + dy * dy) ** 0.5
                    data[y * w + x] = round(255 * max(0, min(1, cover)))
            elif pattern >= 16:
                # ░ ▒ ▓ for nearly flat colours.
                a, b = x // step % 2, y // step % 2
                if (a ^ b) * 2 + b < pattern - 15:
                    data[y * w + x] = 255
            elif pattern >> (y * 2 // h * 2 + x * 2 // w) & 1:
                data[y * w + x] = 255
    return Image.frombytes("L", (w, h), bytes(data))


def symbol_tile(char, size):
    """Draw continuous strokes right up to cell boundaries."""
    if char in GLYPHS or char in KANA:
        return bitmap(char, size)
    if char in "░▒▓":
        return mosaic(16 + "░▒▓".index(char), size, "block")
    if char == "█":
        # Keep a black gutter even where several solid blocks meet.
        block = Image.new("L", size)
        block.paste(255, (0, 0, size[0] - 1, size[1] - 1))
        return block

    w, h = size
    tile = Image.new("L", size)
    draw = ImageDraw.Draw(tile)
    stroke = max(1, round(w / 7))
    if char in "─━│┃╱╲╳":
        if char in "─━":
            draw.line((0, h // 2, w - 1, h // 2), 255, stroke * (2 if char == "━" else 1))
        if char in "│┃":
            draw.line((w // 2, 0, w // 2, h - 1), 255, stroke * (2 if char == "┃" else 1))
        if char in "╱╳":
            draw.line((w - 1, 0, 0, h - 1), 255, stroke)
        if char in "╲╳":
            draw.line((0, 0, w - 1, h - 1), 255, stroke)
    elif char in "◢◣◤◥":
        # Half coverage along the diagonal makes opposing triangles complementary.
        corner = "◢◣◤◥".index(char)
        pixels = bytes(255 if x > y else 128 if x == y else 0 for y in range(h) for x in range(w))
        return Image.frombytes("L", size, pixels).rotate(-90 * (corner + 1))
    elif char in "◇◆":
        mid = (w - 1) // 2
        draw.polygon([(mid, 0), (mid * 2, mid), (mid, 2 * mid), (0, mid)],
                     fill=255 if char == "◆" else None, outline=255, width=stroke)
    elif char in "○●":
        draw.ellipse((0, 0, w - 2, h - 2), fill=255 if char == "●" else None,
                     outline=255, width=stroke)
    elif char == "▣":
        draw.rectangle((0, 0, w - 2, h - 2), outline=255, width=stroke)
        draw.rectangle((stroke * 2, stroke * 2, w - 2 - stroke * 2, h - 2 - stroke * 2), fill=255)
    else:
        raise ValueError(f"Missing tile for {char!r}")
    return tile


@lru_cache(maxsize=1)
def atlas(style, size):
    if style == "classic":
        tiles = {ord(c): bitmap(c, size) for c in FONT}
    elif style in ALPHABETS:
        # A per-style byte index also covers symbols beyond Latin-1.
        tiles = {i: symbol_tile(c, size) for i, c in enumerate(ALPHABETS[style])}
    else:
        count = {"braille": 256, "teletext": 64, "block": 19}[style]
        tiles = {i: mosaic(i, size, style) for i in range(count)}
    # Expand a complete text row with byte translations, avoiding one paste
    # operation per character and any interpolation across cell boundaries.
    tables = [bytearray(256) for _ in range(size[0] * size[1])]
    coverage = [0.0] * 256
    for key, tile in tiles.items():
        pixels = tile.tobytes()
        coverage[key] = sum(pixels) / (255 * len(pixels))
        for table, value in zip(tables, pixels):
            table[key] = value
    return tables, coverage


def choose_glyph(style, values, light, noise):
    if style in ("braille", "teletext"):
        # Ordered thresholds distribute dots over the whole character, while
        # silhouettes still determine which side of the cell is occupied.
        pattern = 0
        thresholds = ((16, 144, 208, 80, 112, 240, 176, 48) if style == "braille"
                      else (21, 149, 192, 64, 106, 235))
        for i, threshold in enumerate(thresholds):
            if values[i] >= threshold:
                pattern |= 1 << i
        return pattern or int(light > 4)
    low, high = min(values), max(values)
    if high - low > 40:
        mid = (low + high) // 2
        if style == "block":
            pattern = ((values[0] + values[2] > mid * 2)
                       | (values[1] + values[3] > mid * 2) << 1
                       | (values[4] + values[6] > mid * 2) << 2
                       | (values[5] + values[7] > mid * 2) << 3)
            if 0 < pattern < 15:
                return pattern
        else:
            a, b, c, d, e, f, g, h = values
            pattern = ((a > mid) | (b > mid) << 1 | (c > mid) << 2 | (d > mid) << 3
                       | (e > mid) << 4 | (f > mid) << 5 | (g > mid) << 6 | (h > mid) << 7)
            return shape_table()[pattern]
    if style == "block":
        return 16 + (light > 77) + (light > 164)
    # Break up uniform bands without introducing random changes on restore.
    return ord(RAMP[max(0, min(len(RAMP) - 1, (light + noise) // 12))])


def edge_symbol(style, values, light, x, y):
    # Estimate the gradient from the left/right and top/bottom halves.
    a, b, c, d, e, f, g, h = values
    dx = (b + d + f + h) - (a + c + e + g)
    dy = (e + f + g + h) - (a + b + c + d)
    if style == "lines":
        if abs(dx) + abs(dy) < 36:
            # Vary the direction of hatching in flat regions, crossing both in highlights.
            return "╱" if light < 75 else "╲" if light < 158 else "╳"
        if abs(dx) > abs(dy) * 2:
            return "│"
        if abs(dy) > abs(dx) * 2:
            return "─"
        return "╱" if dx * dy > 0 else "╲"
    if abs(dx) + abs(dy) >= 60:
        return ("◢" if dx >= 0 else "◣") if dy >= 0 else ("◥" if dx >= 0 else "◤")
    if (x + y) % 2:
        return "◇○◆●▣"[light * 5 // 256]
    return "◢◣◤◥"[(x + y * 2) % 4]


def screen_symbol(style, light, seed, x, y):
    """A still frame, anchored to the full grid even in a cropped preview."""
    if style == "eye":
        # Use the whole Eye ramp with a little fixed grain between adjacent tones.
        tone = max(0, min(255, light + (seed >> 4) - 7))
        return EYE[(tone * (len(EYE) - 1) + 127) // 255]
    if style == "glitch":
        # Broken bars form short runs, as in TypeArt's barcode and decode scenes.
        band = (x + y * 3) // 6
        fault = (band * 11 + y * 29 + band * y * 7 + band * band) % 37
        if fault < 5:
            return "━" if fault < 3 else "┃"
        if fault < 10:
            return "░▒▓"[light * 3 // 256]
        return DECODE[seed * len(DECODE) // 256]
    if style == "flow":
        # Offset smooth wave fronts across the image, as in Fluid.waves.
        wave = sin(1.2 * y + 1.4 * sin(0.32 * x + 0.55 * sin(0.21 * y)))
        return WATER[int(light / 64 + (1 + wave) * 2.5)]
    if style == "stars":
        if seed > 248:
            return "⊙" if seed % 2 else "✦"
        # A few bright glints remain even in shadow.
        return "···•+✧✦"[(light + 2 * seed) * 7 // 768]
    raise ValueError(style)


def stream_strength(x, y):
    # Stagger the heads of the rain columns and fade their tails.
    length = 9 + x * 13 % 11
    age = (x * 31 + x * x * 7 - y) % length
    return (1.0, 0.9, 0.77, 0.6, 0.4)[age * 5 // length]


def hex_rows(image, cell):
    """One #RRGGBB and a space per eight cells, encoding that area's real colour."""
    samples = image.reduce((cell[0] * 8, cell[1]))
    colours = samples.tobytes()
    return "".join("#" + colours[k:k + 3].hex().upper() + " " for k in range(0, len(colours), 3))


@lru_cache(maxsize=8192)
def ink_gain(peak, coverage):
    """Lift the colour of sparse strokes without clipping individual channels."""
    if not peak or not coverage:
        return 0
    # Aim for the weight of a dense text character (~38% ink). Blend with
    # a smooth tone curve so sparse strokes still separate bright shades.
    balance = max(1, min(2.75, 0.38 / coverage))
    level = min(peak * 2.75, 0.7 * min(255, peak * balance) + 0.3 * sqrt(peak * 255))
    return round(level * 256 / peak)


def render_grid(image, size, style, origin=(0, 0)):
    w, h = size
    grid = image.reduce(size)
    cols, rows = grid.size
    width, height = cols * w, rows * h
    alphabet = ALPHABETS.get(style)
    if style == "hex":
        codes = hex_rows(image, size)
        code_stride = (cols + 7) // 8 * 8
    sample_rows = 3 if style == "teletext" else 4
    need_shape = not alphabet or style in ("lines", "petscii")
    # Repeat edge pixels instead of introducing a dark strip on odd sizes.
    if need_shape and image.size != (width, height):
        right, bottom = image.size
        image = ImageOps.expand(image, (0, 0, width - right, height - bottom))
        if right < width:
            edge = image.crop((right - 1, 0, right, bottom))
            image.paste(edge.resize((width - right, bottom)), (right, 0))
        if bottom < height:
            edge = image.crop((0, bottom - 1, width, bottom))
            image.paste(edge.resize((width, height - bottom)), (0, bottom))
    if need_shape:
        # These sub-cell samples select a glyph only. Include chroma peaks
        # so a saturated blue edge is not mistaken for black.
        micro = image.resize((cols * 2, rows * sample_rows), Image.Resampling.BOX)
        red, green, blue = micro.split()
        peaks = ImageChops.lighter(ImageChops.lighter(red, green), blue)
        samples = Image.blend(micro.convert("L"), peaks, 2 / 7).tobytes()
        if style in ("braille", "teletext"):
            samples = samples.translate(DENSITY)
    colours = grid.tobytes()
    tables, coverage = atlas(style, size)
    if style == "matrix":
        # Bias the random katakana toward denser strokes in bright areas.
        rain = sorted(range(len(MATRIX)), key=coverage.__getitem__)
    ink = bytearray(len(colours))
    mask = bytearray(width * height)
    stride = cols * 2
    use_density = style in ("classic", "eye", "stars")
    # Take complete RNG words so the last few positions agree with a full row.
    count = (cols + origin[0] + 3) // 4 * 4
    for y in range(rows):
        row = bytearray(cols)
        noise = Random(y + origin[1]).randbytes(count)[origin[0]:]
        if need_shape:
            # Transpose one band of the 2×3 or 2×4 sample image at a time.
            # zip assembles each silhouette without per-cell byte slices.
            base = y * sample_rows * stride
            shapes = list(zip(*(samples[i + side:i + stride:2]
                                for i in range(base, base + sample_rows * stride, stride)
                                for side in (0, 1))))
        start = y * cols * 3
        for x, (r, g, b) in enumerate(iter_unpack("3B", colours[start:start + cols * 3])):
            k = start + x * 3
            peak = max(r, g, b)
            if not peak:
                continue
            light = (r * 3 + g * 6 + b + 4 * peak) // 14
            if use_density:
                light = DENSITY[light]
            if need_shape:
                bits = shapes[x]
            if not alphabet:
                glyph = choose_glyph(style, bits, light, (noise[x] >> 3) - 10)
            elif style == "matrix":
                glyph = rain[(light * 3 + noise[x] * 2) * len(rain) // (256 * 5)]
            elif style == "hex":
                glyph = alphabet.index(codes[y * code_stride + x])
            elif need_shape:
                glyph = alphabet.index(edge_symbol(style, bits, light, x + origin[0], y + origin[1]))
            else:
                glyph = alphabet.index(screen_symbol(style, light, noise[x], x + origin[0], y + origin[1]))
            row[x] = glyph
            gain = ink_gain(peak, coverage[glyph])
            if style == "matrix":
                gain = round(gain * stream_strength(x + origin[0], y + origin[1]))
            ink[k] = (r * gain + 128) >> 8
            ink[k + 1] = (g * gain + 128) >> 8
            ink[k + 2] = (b * gain + 128) >> 8
        for n, table in enumerate(tables):
            dy, dx = divmod(n, w)
            start = (y * h + dy) * width
            mask[start + dx:start + width:w] = row.translate(table)

    # Exactly one foreground colour per character. Only the glyph mask
    # decides which pixels can be lit, even at sharp edges and on white.
    canvas = Image.new("RGB", (width, height), "black")
    strokes = Image.frombuffer("L", canvas.size, mask, "raw", "L", 0, 1)
    foreground = Image.frombytes("RGB", grid.size, bytes(ink))
    canvas.paste(foreground.resize(canvas.size, Image.Resampling.NEAREST), mask=strokes)
    return canvas


def auto_focus(image, tw, th):
    """Find a useful fragment even if the subject is away from the centre."""
    step = max(4, max(image.size) // 320)
    grid = image.reduce(step).convert("L")
    contrast = ImageChops.difference(grid, grid.filter(ImageFilter.GaussianBlur(1.5)))
    score = contrast.filter(ImageFilter.BoxBlur((tw / (2 * step), th / (2 * step))))
    # Prefer useful detail near the centre, without assuming the subject is there.
    score.thumbnail((64, 64), Image.Resampling.BOX)
    weights = score.tobytes()

    def priority(index):
        x = (index % score.width + 0.5) / score.width - 0.5
        y = (index // score.width + 0.5) / score.height - 0.5
        return (weights[index] + 1) * (1 - 1.5 * (x * x + y * y))

    best = max(range(len(weights)), key=priority)
    cx = round((best % score.width + 0.5) * image.width / score.width)
    cy = round((best // score.width + 0.5) * image.height / score.height)
    return cx, cy


def detail_box(image, target=(192, 88), focus=None):
    """Keep the same native pixels when comparing glyphs or changing scale."""
    tw, th = min(target[0], image.width), min(target[1], image.height)
    if focus is None:
        cx, cy = auto_focus(image, tw, th)
    else:
        cx, cy = round(focus[0] * image.width), round(focus[1] * image.height)
    left = min(image.width - tw, max(0, cx - tw // 2))
    top = min(image.height - th, max(0, cy - th // 2))
    return left, top, left + tw, top + th


def render_region(image, cell, style, box):
    # Align to the original grid so a 1:1 preview uses exactly the same cells.
    left, top, right, bottom = box
    w, h = cell
    x, y = left // w, top // h
    end = (right + w - 1) // w
    if style == "hex":
        # Include complete colour codes, even when the crop cuts through one.
        x, end = x // 8 * 8, (end + 7) // 8 * 8
    region = image.crop((x * w, y * h, min(image.width, end * w),
                         min(image.height, ((bottom + h - 1) // h) * h)))
    result = render_grid(region, cell, style, (x, y))
    return result.crop((left - x * w, top - y * h, right - x * w, bottom - y * h))


def render(source, style="classic", size="normal", detail=False, focus=None):
    source.load()
    image = ImageOps.exif_transpose(source) if source.getexif().get(274, 1) != 1 else source
    if image.mode.startswith("I;16"):
        image = image.convert("I").point(lambda v: v * (1 / 257)).convert("RGB")
    elif "A" in image.getbands() or "transparency" in image.info:
        rgba = image if image.mode == "RGBA" else image.convert("RGBA")
        image = Image.new("RGB", rgba.size)
        image.paste(rgba, mask=rgba)
        del rgba
    elif image.mode != "RGB":
        image = image.convert("RGB")
    cell = cell_size(size, image.size, style)
    if detail:
        return render_region(image, cell, style, detail_box(image, focus=focus))
    if image.width * image.height <= 2_500_000:
        result = render_grid(image, cell, style)
        return result if result.size == image.size else result.crop((0, 0, *image.size))

    # Bound the temporary masks and colours on 4K/8K sources.
    result = Image.new("RGB", image.size)
    height = max(cell[1], 1_000_000 // image.width // cell[1] * cell[1])
    for y in range(0, image.height, height):
        box = (0, y, image.width, min(image.height, y + height))
        result.paste(render_region(image, cell, style, box), (0, y))
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("path")
    parser.add_argument("--style", choices=STYLES, default="classic")
    parser.add_argument("--size", choices=SIZES, default="normal")
    parser.add_argument("--output", choices=["apply", "preview", "detail"], default="apply")
    parser.add_argument("--focus", type=float, nargs=2, metavar=("X", "Y"))
    args = parser.parse_args()
    if args.focus and (args.output != "detail" or not all(0 <= v <= 1 for v in args.focus)):
        parser.error("--focus expects two fractions between 0 and 1 for a detail preview")
    with Image.open(args.path) as source:
        result = render(source, args.style, args.size, args.output == "detail", args.focus)
    if args.output == "preview":
        result.thumbnail((480, 240), Image.Resampling.LANCZOS)
    # JPEG introduces coloured noise in the black gaps, even without scaling.
    result.save(sys.stdout.buffer, format="PNG", compress_level=1)
