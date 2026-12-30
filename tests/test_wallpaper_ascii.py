"""Render fixtures and exercise the wallpaper scripts without a desktop session."""
import base64
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from PIL import Image, ImageChops, ImageDraw, ImageStat

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "profile/scripts"
RENDERER = SCRIPTS / "wallpaper-render.sh"
spec = importlib.util.spec_from_file_location("wallpaper_ascii", SCRIPTS / "wallpaper-ascii.py")
ascii_wall = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ascii_wall)
STYLES = ascii_wall.STYLES
SIZES = ("fine", "normal", "large")


def fixture(width=613, height=293):
    # A dark empty centre and high-frequency detail confined to one side.
    image = Image.new("RGB", (width, height))
    draw = ImageDraw.Draw(image)
    for x in range(0, width // 4, 7):
        draw.line((x, 0, x + 27, height), (224, 51 + x % 184, 121), width=4)
    draw.ellipse((24, 19, 98, 77), outline=(53, 201, 218), width=5)
    return image


class Rendering(unittest.TestCase):
    def test_distinct_glyphs_even_without_fonts(self):
        for style, alphabet in ascii_wall.ALPHABETS.items():
            for size in SIZES:
                with self.subTest(style=style, size=size):
                    cell = ascii_wall.cell_size(size, (1920, 1080), style)
                    masks = {ascii_wall.symbol_tile(c, cell).tobytes() for c in alphabet}
                    self.assertEqual(len(masks), len(alphabet))

    def test_codes_use_local_rgb_including_partial_groups(self):
        image = Image.new("RGB", (49, 9), (10, 128, 255))
        image.putpixel((48, 8), (255, 7, 0))
        self.assertEqual(ascii_wall.hex_rows(image, (6, 8)),
                         "#0A80FF #0A80FF #0A80FF #FF0700 ")

    def test_scales_and_directions(self):
        for style in STYLES:
            cells = [ascii_wall.cell_size(size, (1920, 1080), style) for size in SIZES]
            self.assertLess(cells[0][0], cells[1][0])
            self.assertLess(cells[1][0], cells[2][0])
            self.assertEqual(ascii_wall.cell_size("normal", (3840, 2160), style),
                             tuple(2 * n for n in cells[1]))
        # Opposing diagonals have identical average brightness.
        table = ascii_wall.shape_table()
        self.assertEqual(chr(table[0b01011010]), "/")
        self.assertEqual(chr(table[0b10100101]), "\\")

    def test_native_preview_matches_full_grid_in_all_styles(self):
        source = fixture()
        box = ascii_wall.detail_box(source)
        self.assertLess(box[0], source.width // 4)
        results = set()
        for style in STYLES:
            for size in SIZES:
                with self.subTest(style=style, size=size):
                    output = ascii_wall.render(source, style, size)
                    preview = ascii_wall.render(source, style, size, detail=True)
                    self.assertEqual(output.size, source.size)
                    self.assertEqual(preview.size, (192, 88))
                    self.assertEqual(preview.tobytes(), output.crop(box).tobytes())
                    results.add(preview.tobytes())
        self.assertEqual(len(results), len(STYLES) * len(SIZES))

    def test_preview_keeps_global_coordinates_with_partial_cells(self):
        source = Image.new("RGB", (489, 227), (146, 72, 192))
        draw = ImageDraw.Draw(source)
        draw.ellipse((181, 36, 442, 218), fill=(201, 77, 61), outline=(10, 128, 255), width=7)
        for style in STYLES:
            with self.subTest(style=style):
                full = ascii_wall.render(source, style)
                for focus in ((0.59, 0.52), (1, 1)):
                    crop = ascii_wall.render(source, style, detail=True, focus=focus)
                    box = ascii_wall.detail_box(source, focus=focus)
                    self.assertEqual(crop.tobytes(), full.crop(box).tobytes())

    def test_native_strips_have_no_seams(self):
        source = fixture(2011, 1267)
        cell = ascii_wall.cell_size("normal", source.size)
        full = ascii_wall.render_grid(source, cell, "classic").crop((0, 0, *source.size))
        striped = ascii_wall.render(source)
        self.assertIsNone(ImageChops.difference(full, striped).getbbox())

    def test_readable_strokes_keep_the_source_hue(self):
        for style in STYLES:
            for colour in [(18, 15, 9), (140, 70, 35), (255, 0, 0), (0, 0, 255), (255, 255, 255)]:
                with self.subTest(style=style, colour=colour):
                    result = ascii_wall.render(Image.new("RGB", (240, 144), colour), style)
                    mean = ImageStat.Stat(result).mean
                    peak = max(colour)
                    for expected, actual in zip(colour, mean):
                        self.assertAlmostEqual(expected / peak, actual / max(mean), delta=0.05)
                    low, high = result.getextrema()[colour.index(peak)]
                    self.assertEqual(low, 0)
                    self.assertGreaterEqual(high, max(30, 0.7 * peak))

    def test_only_glyph_strokes_are_lit_even_on_white(self):
        for style in STYLES:
            for size in SIZES:
                with self.subTest(style=style, size=size):
                    w, h = cell = ascii_wall.cell_size(size, (1920, 1080), style)
                    source = Image.new("RGB", (w * 8, h * 4), "white")
                    image = ascii_wall.render(source, style, size)
                    tables, _ = ascii_wall.atlas(style, cell)
                    shapes = {bytes(t[key] != 0 for t in tables) for key in range(256)}
                    # Any coloured paper, inverse type or residual image would
                    # light more than the exact footprint of a real glyph.
                    for y in range(0, image.height, h):
                        for x in range(0, image.width, w):
                            tile = image.crop((x, y, x + w, y + h))
                            lit = bytes(rgb != (0, 0, 0) for rgb in tile.get_flattened_data())
                            self.assertIn(0, lit)
                            self.assertIn(lit, shapes)

    def test_small_text_keeps_black_gutters_on_4k_wallpapers(self):
        cell = ascii_wall.cell_size("fine", (3840, 2160))
        w, h = cell
        for char in ascii_wall.FONT:
            with self.subTest(char=char):
                glyph = ascii_wall.bitmap(char, cell)
                self.assertIsNone(glyph.crop((w - 2, 0, w, h)).getbbox())
                self.assertIsNone(glyph.crop((0, h - 2, w, h)).getbbox())

    def test_source_detail_cannot_leak_into_the_background_or_ink(self):
        for style in STYLES:
            with self.subTest(style=style):
                w, h = ascii_wall.cell_size("normal", (1920, 1080), style)
                source = Image.new("RGB", (16 * w, 3 * h), (0, 255, 0))
                # In the left half each cell contains red and blue stripes.
                # Only purple ink on black is allowed there. On the right
                # only green is allowed, even directly beside a purple cell.
                for x in range(0, source.width // 2, w):
                    source.paste((255, 0, 0), (x, 0, x + w // 2, source.height))
                    source.paste((0, 0, 255), (x + w // 2, 0, x + w, source.height))
                result = ascii_wall.render(source, style)
                left = result.crop((0, 0, 8 * w, result.height))
                right = result.crop((8 * w, 0, result.width, result.height))
                red, green, blue = left.split()
                self.assertIsNotNone(red.getbbox())
                self.assertEqual(red.tobytes(), blue.tobytes())
                self.assertIsNone(green.getbbox())
                self.assertIsNone(right.getchannel("R").getbbox())
                self.assertIsNone(right.getchannel("B").getbbox())
                self.assertIsNotNone(right.getchannel("G").getbbox())
                for half in (left, right):
                    self.assertIn((0, 0, 0), half.get_flattened_data())

    def test_orientation_transparency_and_tiny_sources(self):
        source = fixture(103, 159)
        upright = source.transpose(Image.Transpose.ROTATE_270)
        source.getexif()[274] = 6
        self.assertEqual(ascii_wall.render(source).tobytes(), ascii_wall.render(upright).tobytes())
        for dims in ((1, 1), (31, 77), (101, 62)):
            transparent = Image.new("RGBA", dims, (255, 0, 0, 0))
            for detail in (False, True):
                output = ascii_wall.render(transparent, detail=detail)
                self.assertEqual(output.size, dims)
                self.assertIsNone(output.getbbox())


class Scripts(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.path = self.home / "обои #3 [0].png"
        fixture().save(self.path)

    def run_filter(self, kind, effect="none", strength=45, mode="ascii", style="classic", size="normal"):
        args = ["bash", RENDERER, kind, self.path, effect, str(strength), mode, style, size]
        return subprocess.run(args, check=True, capture_output=True, timeout=15).stdout

    def test_inspect_arbitrary_point_including_edges(self):
        args = ["bash", RENDERER, "detail", self.path, "none", "45", "ascii", "classic", "normal"]
        with Image.open(io.BytesIO(self.run_filter("apply"))) as output:
            for focus, left, top in [((0, 0), 0, 0), ((0.2, 0.6), 27, 132), ((1, 1), 421, 205)]:
                url = subprocess.check_output(args + [str(v) for v in focus], timeout=15)
                data = base64.b64decode(url.split(b",", 1)[1], validate=True)
                with Image.open(io.BytesIO(data)) as crop:
                    expected = output.crop((left, top, left + 192, top + 88))
                    self.assertEqual(crop.tobytes(), expected.tobytes())
        for invalid in (["nan", "1"], ["0"], ["-1", "0"], ["0.5", "1.01"]):
            result = subprocess.run(args + invalid, capture_output=True, timeout=15)
            self.assertNotEqual(result.returncode, 0)

    def test_small_ascii_overview_is_lossless(self):
        fixture(240, 133).save(self.path)
        prefix, data = self.run_filter("preview").split(b",", 1)
        self.assertEqual(prefix, b"data:image/png;base64")
        self.assertEqual(base64.b64decode(data, validate=True), self.run_filter("apply"))

    def test_default_and_invalid_options(self):
        legacy = subprocess.check_output(["bash", RENDERER, "apply", self.path, "none", "45", "ascii"])
        self.assertEqual(legacy, self.run_filter("apply"))
        self.assertEqual(legacy, self.run_filter("apply", "dim", 0))
        for kwargs in ({"effect": "bad"}, {"strength": 999}, {"style": "other"}, {"size": "0"}):
            with self.assertRaises(subprocess.CalledProcessError):
                self.run_filter("apply", **kwargs)

    @unittest.skipUnless(shutil.which("magick"), "ImageMagick is not installed")
    def test_filters_and_preview_protocol(self):
        for effect in ("none", "dim", "mono", "cyan", "amber", "violet", "blur", "negative", "sepia"):
            with self.subTest(effect=effect):
                with Image.open(io.BytesIO(self.run_filter("apply", effect))) as output:
                    self.assertEqual(output.format, "PNG")
                    self.assertEqual(output.size, (613, 293))
                    self.assertIsNotNone(output.getbbox())
                prefix, data = self.run_filter("detail", effect).split(b",", 1)
                self.assertEqual(prefix, b"data:image/png;base64")
                with Image.open(io.BytesIO(base64.b64decode(data, validate=True))) as detail:
                    self.assertEqual(detail.size, (192, 88))
        for mode, mime in (("ascii", b"png"), ("plain", b"jpeg")):
            prefix, data = self.run_filter("preview", "mono", 100, mode).split(b",", 1)
            self.assertEqual(prefix, b"data:image/" + mime + b";base64")
            with Image.open(io.BytesIO(base64.b64decode(data, validate=True))) as preview:
                self.assertLessEqual(preview.width, 480)
                self.assertLessEqual(preview.height, 240)

    def test_first_launch_with_linked_wallpaper_directory(self):
        gallery = self.home / "photos"
        gallery.mkdir()
        (self.home / "Wallpapers").symlink_to(gallery)
        (gallery / self.path.name).symlink_to(self.path)
        restore = self.home / "wallpaper-restore.sh"
        shutil.copy2(SCRIPTS / restore.name, restore)
        setter = self.home / "wallpaper-set.sh"
        setter.write_text('#!/bin/bash\nreadlink -f "$1"\n')
        setter.chmod(0o755)
        state = self.home / "state/kiroshi"
        state.mkdir(parents=True)
        for missing in (False, True):
            if missing:
                (state / "wallpaper").write_text(str(self.home / "removed.jpg"))
            output = subprocess.check_output(
                ["bash", restore], text=True, timeout=10,
                env=dict(os.environ, HOME=str(self.home), XDG_STATE_HOME=str(state.parent)))
            self.assertEqual(output.strip(), str(self.path))

    def test_apply_restore_and_disable_use_original_for_palette(self):
        # Only allow the commands below. No live wallpaper, wal or WM process.
        scripts = self.home / "scripts"
        scripts.mkdir()
        for name in ("wallpaper-ascii.py", "wallpaper-set.sh", "wallpaper-restore.sh"):
            shutil.copy2(SCRIPTS / name, scripts)
        shutil.copy2(RENDERER, scripts)
        (scripts / "mango-borders.py").write_text("")
        for command in ("bash", "dirname", "readlink", "flock", "mkdir", "mktemp", "rm", "mv", "cat", "stat", "python3"):
            (self.home / command).symlink_to(shutil.which(command))
        for name, code in {"kiroshi-palette": 'echo "$1" > "$HOME/palette-source"; echo "{}"',
                           "wal": 'echo "$3" > "$HOME/display"'}.items():
            stub = self.home / name
            stub.write_text("#!/bin/bash\n" + code + "\n")
            stub.chmod(0o755)
        env = dict(HOME=str(self.home), PATH=str(self.home), XDG_CURRENT_DESKTOP="mango",
                   XDG_STATE_HOME=str(self.home), XDG_CONFIG_HOME=str(self.home))
        prefs = self.home / "kiroshi-control.json"
        state = self.home / "kiroshi"
        prefs.write_text(json.dumps(dict(asciiWallpaper=True, asciiWallpaperStyle="braille",
                                         asciiWallpaperSize="large", asciiEnabled=False)))
        subprocess.run(["bash", scripts / "wallpaper-set.sh", self.path], env=env,
                       check=True, capture_output=True, timeout=15)
        filtered = state / "filtered-1.png"
        self.assertEqual((self.home / "display").read_text().strip(), str(filtered))
        self.assertEqual(filtered.read_bytes(), self.run_filter("apply", style="braille", size="large"))
        header, frame = (state / "wallpaper-frame").read_text().splitlines()
        self.assertEqual(header.split()[:3], ["ascii", "braille", "large"])
        self.assertEqual(frame, str(filtered))
        for record in (state / "wallpaper", self.home / "palette-source"):
            self.assertEqual(record.read_text().strip(), str(self.path))
        prefs.write_text('{"asciiWallpaper":true,"asciiWallpaperSize":10,"asciiWallpaperStyle":[]}')
        subprocess.run(["bash", scripts / "wallpaper-restore.sh"], env=env,
                       check=True, capture_output=True, timeout=15)
        self.assertEqual((state / "filtered-0.png").read_bytes(), self.run_filter("apply"))
        prefs.write_text('{"asciiWallpaper":false}')
        subprocess.run(["bash", scripts / "wallpaper-restore.sh"], env=env,
                       check=True, capture_output=True, timeout=15)
        self.assertEqual((self.home / "display").read_text().strip(), str(self.path))
        self.assertEqual((state / "wallpaper-filter").read_text().strip(), "none 45 0 plain")
        header, frame = (state / "wallpaper-frame").read_text().splitlines()
        self.assertEqual(header.split()[0], "plain")
        self.assertEqual(frame, str(self.path))

        # A previously used style is available immediately, including across
        # restarts. Replacing either the input or the PNG forces a fresh render.
        prefs.write_text('{"asciiWallpaper":true,"asciiWallpaperStyle":"braille","asciiWallpaperSize":"large"}')
        def restore():
            subprocess.run(["bash", scripts / "wallpaper-restore.sh"], env=env,
                           check=True, capture_output=True, timeout=15)
            return Path((self.home / "display").read_text().strip())

        previous = filtered.stat().st_mtime_ns
        self.assertEqual(restore(), filtered)
        self.assertEqual(filtered.stat().st_mtime_ns, previous)
        self.path.write_bytes(self.path.read_bytes())
        self.assertNotEqual(restore(), filtered)
        output = restore()
        output.write_bytes(b"broken")
        self.assertEqual(restore().read_bytes(), self.run_filter("apply", style="braille", size="large"))

        # Exercise the real settings reader, cache key, CLI and restore path.
        for style in STYLES:
            with self.subTest(style=style):
                prefs.write_text(json.dumps(dict(asciiWallpaper=True, asciiWallpaperStyle=style)))
                with Image.open(restore()) as applied:
                    self.assertEqual(applied.tobytes(), ascii_wall.render(fixture(), style).tobytes())


if __name__ == "__main__":
    unittest.main()
