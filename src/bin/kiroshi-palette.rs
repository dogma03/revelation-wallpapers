// pywal owns extraction; all presets use the same sixteen source swatches.
use revelation_wallpapers::quote_json;
use std::{env, process::Command};

const EXTRACT: &str = r#"
import os, sys
cache = os.environ.get('XDG_CACHE_HOME') or os.path.expanduser('~/.cache')
os.environ['PYWAL_CACHE_DIR'] = os.path.join(cache, 'kiroshi', 'palette-preview')
from pywal import colors
p = colors.get(sys.argv[1], sat=None)
print(' '.join(p['colors']['color%d' % i] for i in range(16)), *[p['special'][k] for k in ('background','foreground','cursor')])
"#;

type Rgb = [f64; 3];
const STYLES: [&str; 11] = [
    "Auto",
    "Soft",
    "Vibrant",
    "Undertone",
    "Shadows",
    "Complement",
    "Negative",
    "Duotone",
    "Split",
    "Glacier",
    "Amber",
];

// ANSI slots 4 and 8 also supply Revelation's accent and Mango's border.
const FIXED: [(&str, [&str; 16]); 4] = [
    (
        "Arasaka",
        [
            "141619", "e85c62", "99b59c", "e0b68a", "ff4555", "bb8298", "9bb8c5", "d5dadf",
            "58616b", "ff787e", "b9d3bd", "f4d1a9", "ff8792", "dfadc2", "c1dfe9", "f0f4f8",
        ],
    ),
    (
        "Afterlife",
        [
            "111027", "ff779d", "78d7b0", "eeb882", "b48aff", "e191e4", "62e2d5", "d8d3ec",
            "388e96", "ff9dbc", "a2ebcc", "ffdab0", "ccb0ff", "f7b8f3", "99fff1", "f0eaff",
        ],
    ),
    (
        "Amber Terminal",
        [
            "151008", "cc763f", "bbb069", "ecc064", "ffb547", "d68f5d", "c7a77e", "e5c797",
            "84653c", "ff9760", "dfcf86", "ffe297", "ffd081", "f8af78", "efd0a5", "fff0c9",
        ],
    ),
    (
        "Icebreaker",
        [
            "131e2b", "f39db7", "8ad2c1", "e2cba8", "86cfff", "f0add1", "9de5f0", "ccdde8",
            "55738a", "ffc4d7", "b0ead7", "f7e2c0", "b7e4ff", "ffcee7", "c5f5fa", "eff8ff",
        ],
    ),
];

fn fixed_scheme(colors: &[&str; 16], wall: &str) -> String {
    let entries = colors
        .iter()
        .enumerate()
        .map(|(i, c)| format!("\"color{i}\":\"#{c}\""))
        .collect::<Vec<_>>()
        .join(",");
    format!("{{\"wallpaper\":{},\"special\":{{\"background\":\"#{}\",\"foreground\":\"#{}\",\"cursor\":\"#{}\"}},\"colors\":{{{entries}}}}}",
        quote_json(wall),colors[0],colors[15],colors[4])
}

fn mix(a: Rgb, b: Rgb, t: f64) -> Rgb {
    std::array::from_fn(|i| a[i] * (1.0 - t) + b[i] * t)
}
fn light([r, g, b]: Rgb) -> f64 {
    0.2126 * r + 0.7152 * g + 0.0722 * b
}
fn chroma(c: Rgb) -> f64 {
    c.into_iter().fold(0., f64::max) - c.into_iter().fold(255., f64::min)
}
fn hex(c: Rgb) -> String {
    let [r, g, b] = c.map(|x| x.round().clamp(0., 255.) as u8);
    format!("\"#{r:02x}{g:02x}{b:02x}\"")
}

fn scheme(style: &str, base: &[Rgb; 19], wall: &str) -> String {
    let mut out = *base;
    let candidates = &base[1..7];
    let rank = |c: Rgb| {
        if style == "Shadows" {
            light(c)
        } else {
            chroma(c)
        }
    };
    let source = candidates
        .iter()
        .enumerate()
        .filter(|(i, _)| *i != 3)
        .min_by(|(_, a), (_, b)| rank(**a).total_cmp(&rank(**b)))
        .unwrap()
        .0;
    for i in [1, 2, 3, 4, 5, 6, 9, 10, 11, 12, 13, 14] {
        let c = base[i];
        let neutral = [light(c); 3];
        let [r, g, b] = c;
        out[i] = match style {
            "Negative" if light(c) < 36. && chroma(c) < 24. => c,
            "Negative" => c.map(|v| 255. - v),
            "Soft" => mix(mix(neutral, c, 0.52), [255.; 3], 0.16),
            "Vibrant" => mix(neutral, c, 1.65),
            "Undertone" | "Shadows" => {
                let other = base[i - (i - 1) % 8 + ((i - 1) % 8 + source + 3) % 6];
                if style == "Shadows" {
                    mix(other, base[17], 0.18)
                } else {
                    other
                }
            }
            "Complement" => {
                let sum = c.into_iter().fold(0., f64::max) + c.into_iter().fold(255., f64::min);
                c.map(|v| sum - v)
            }
            "Glacier" => mix([57., 103., 148.], [174., 249., 247.], light(c) / 255.),
            "Amber" => mix([143., 72., 29.], [255., 214., 116.], light(c) / 255.),
            "Duotone" => mix(base[2], base[6], light(c) / 255.),
            "Split" => {
                if i % 2 == 0 {
                    [g, b, r]
                } else {
                    [b, r, g]
                }
            }
            _ => c,
        };
    }
    // Derived presets use a quieter version of their own accent for ANSI 8
    // (the unfocused border in the Mango pywal template).
    if style != "Auto" {
        out[8] = mix(out[16], out[4], 0.55);
    }
    let colors = (0..16)
        .map(|i| format!("\"color{i}\":{}", hex(out[i])))
        .collect::<Vec<_>>()
        .join(",");
    format!("{{\"wallpaper\":{},\"special\":{{\"background\":{},\"foreground\":{},\"cursor\":{}}},\"colors\":{{{colors}}}}}",quote_json(wall),hex(out[16]),hex(out[17]),hex(out[18]))
}

fn run() -> Result<(), String> {
    let args: Vec<_> = env::args().skip(1).collect();
    let wall = args.first().ok_or("missing wallpaper")?;
    let custom = args.get(1).and_then(|name| name.strip_prefix("custom:"));
    if wall == "--custom" || custom.is_some() {
        let exe = env::current_exe().map_err(|e| e.to_string())?;
        let script = exe.with_file_name("scripts").join("custom-palettes.py");
        let mut cmd = Command::new("python3");
        cmd.arg(script);
        if let Some(name) = custom {
            cmd.args(["get", name, wall]);
        } else {
            cmd.arg("list");
        }
        return cmd.status().map_err(|e| e.to_string())?.success()
            .then_some(()).ok_or_else(|| "Не удалось прочитать кастомные палитры".into());
    }
    if wall == "--fixed" {
        let entries = FIXED
            .iter()
            .map(|(name, colors)| format!("{}:{}", quote_json(name), fixed_scheme(colors, "")))
            .collect::<Vec<_>>()
            .join(",");
        println!("{{{entries}}}");
        return Ok(());
    }
    if let Some((_, colors)) = FIXED
        .iter()
        .find(|(name, _)| args.get(1).is_some_and(|s| s == name))
    {
        println!("{}", fixed_scheme(colors, wall));
        return Ok(());
    }
    let proc = Command::new(env::var_os("KIROSHI_PYWAL_PYTHON").unwrap_or_else(|| "python3".into()))
        .args(["-c", EXTRACT, wall])
        .output()
        .map_err(|e| e.to_string())?;
    if !proc.status.success() {
        return Err(String::from_utf8_lossy(&proc.stderr).into_owned());
    }
    let parse = |s: &str| -> Option<Rgb> {
        let n = s.strip_prefix('#')?;
        if n.len() != 6 || !n.is_ascii() {
            return None;
        }
        let v = u32::from_str_radix(n, 16).ok()?;
        Some([(v >> 16) as f64, ((v >> 8) & 255) as f64, (v & 255) as f64])
    };
    let text = String::from_utf8_lossy(&proc.stdout);
    let colors: [Rgb; 19] = text
        .split_whitespace()
        .map(parse)
        .collect::<Option<Vec<_>>>()
        .ok_or("invalid pywal color")?
        .try_into()
        .map_err(|_| "incomplete pywal palette")?;
    if let Some(style) = args.get(1) {
        if !STYLES.contains(&style.as_str()) {
            return Err("unknown preset".into());
        }
        println!("{}", scheme(style, &colors, wall));
    } else {
        let entries: Vec<_> = STYLES
            .iter()
            .map(|s| format!("{}:{}", quote_json(s), scheme(s, &colors, wall)))
            .collect();
        println!("{{{}}}", entries.join(","));
    }
    Ok(())
}

fn main() {
    if let Err(err) = run() {
        eprintln!("{err}");
        std::process::exit(1);
    }
}
