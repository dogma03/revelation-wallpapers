// Watch the wallpaper directory and its immediate subdirectories on Linux.
use std::{
    env,
    ffi::{c_int, CString},
    fs::{self, File},
    hash::{DefaultHasher, Hash, Hasher},
    io::{self, Read, Write},
    os::fd::{AsRawFd, FromRawFd},
    path::{Path, PathBuf},
    process::Command,
    time::SystemTime,
};

#[repr(C)]
struct PollFd {
    fd: c_int,
    events: i16,
    revents: i16,
}
extern "C" {
    fn inotify_init1(flags: c_int) -> c_int;
    fn inotify_add_watch(fd: c_int, path: *const std::ffi::c_char, mask: u32) -> c_int;
    fn poll(fds: *mut PollFd, count: usize, timeout: c_int) -> c_int;
}
fn watch(fd: &File, path: &Path) -> io::Result<()> {
    let name = CString::new(path.as_os_str().as_encoded_bytes())?;
    // Attribute change, completed write, move, create, delete, move/delete self.
    let mask = 0x04 | 0x08 | 0x40 | 0x80 | 0x100 | 0x200 | 0x400 | 0x800;
    if unsafe { inotify_add_watch(fd.as_raw_fd(), name.as_ptr(), mask) } < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

fn collect(
    dir: &Path,
    fd: Option<&File>,
    nested: bool,
    files: &mut Vec<(SystemTime, PathBuf)>,
) -> io::Result<()> {
    if let Some(fd) = fd {
        watch(fd, dir)?;
    }
    for entry in fs::read_dir(dir)?.flatten() {
        let path = entry.path();
        let Ok(kind) = entry.file_type() else {
            continue;
        };
        if kind.is_dir() && !nested {
            // A subdirectory may be moved or removed while scanning it.
            let _ = collect(&path, fd, true, files);
            continue;
        }
        if !path.extension().and_then(|e| e.to_str()).is_some_and(|e| {
            ["jpg", "jpeg", "png", "webp"]
                .iter()
                .any(|ext| e.eq_ignore_ascii_case(ext))
        }) {
            continue;
        }
        if let Ok(meta) = fs::metadata(&path) {
            if meta.is_file() {
                let path = if kind.is_symlink() {
                    path.canonicalize().unwrap_or(path)
                } else {
                    path
                };
                files.push((meta.modified().unwrap_or(SystemTime::UNIX_EPOCH), path));
            }
        }
    }
    Ok(())
}

// The filename includes the source revision so Qt can safely reuse decoded images.
fn thumbnail_path(cache: &Path, path: &Path, modified: SystemTime) -> PathBuf {
    let mut hash = DefaultHasher::new();
    (path, modified).hash(&mut hash);
    cache.join(format!("{:016x}.jpg", hash.finish()))
}

fn make_thumbnail(source: &Path, target: &Path) -> bool {
    let tmp = target.with_extension(format!("{}.jpg", std::process::id()));
    let ok = Command::new("magick")
        .args(["-limit", "thread", "1", "-define", "jpeg:size=640x360"])
        .arg(format!("{}[0]", source.display()))
        .args([
            "-auto-orient",
            "-thumbnail",
            "320x180^",
            "-gravity",
            "center",
            "-extent",
            "320x180",
            "-strip",
            "-quality",
            "82",
        ])
        .arg(&tmp)
        .status()
        .is_ok_and(|s| s.success())
        && fs::rename(&tmp, target).is_ok();
    if !ok {
        let _ = fs::remove_file(tmp);
    }
    ok
}

fn main() -> io::Result<()> {
    let dir = env::args_os()
        .nth(1)
        .map(PathBuf::from)
        .ok_or_else(|| io::Error::other("expected wallpaper directory"))?;
    let mode = env::args_os().nth(2);
    let mode = mode.as_ref().and_then(|v| v.to_str());
    let eager = mode == Some("--thumbnails");
    let thumbnails = matches!(
        mode,
        Some("--thumbnails" | "--cached-thumbnails" | "--thumbnail")
    );
    let cache = env::var_os("XDG_CACHE_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .or_else(|| env::var_os("HOME").map(|p| PathBuf::from(p).join(".cache")))
        .map(|p| p.join("kiroshi/thumbnails-v1"))
        .filter(|p| thumbnails && fs::create_dir_all(p).is_ok());
    if mode == Some("--thumbnail") {
        let cache = cache.ok_or_else(|| io::Error::other("thumbnail cache unavailable"))?;
        let target = thumbnail_path(&cache, &dir, fs::metadata(&dir)?.modified()?);
        if !target.is_file() && !make_thumbnail(&dir, &target) {
            return Err(io::Error::other("thumbnail generation failed"));
        }
        println!("{}", revelation_wallpapers::quote_json(&target.to_string_lossy()));
        return Ok(());
    }
    let mut output = io::stdout().lock();
    let mut previous = None;
    loop {
        // Install watches before enumeration so changes during a scan are queued.
        let fd = if mode == Some("--once") {
            None
        } else {
            let raw = unsafe { inotify_init1(0) };
            if raw < 0 {
                return Err(io::Error::last_os_error());
            }
            Some(unsafe { File::from_raw_fd(raw) })
        };
        let mut files = Vec::new();
        // wallpaper-set.sh records readlink -f. Use the same names in the
        // gallery so opening it selects the current image even via a symlink.
        let root = dir.canonicalize().unwrap_or_else(|_| dir.clone());
        if let Err(e) = collect(&root, fd.as_ref(), false, &mut files) {
            if let (Some(fd), Some(parent)) = (&fd, dir.parent()) {
                watch(fd, parent)?;
                // Cover creation between the failed scan and adding the parent watch.
                if e.kind() == io::ErrorKind::NotFound && dir.is_dir() {
                    continue;
                }
            }
        }
        files.sort_by(|(at, ap), (bt, bp)| bt.cmp(at).then_with(|| ap.cmp(bp)));
        files.dedup();
        if previous.as_ref() != Some(&files) {
            let encoded = files
                .iter()
                .filter_map(|(_, path)| path.to_str())
                .map(revelation_wallpapers::quote_json)
                .collect::<Vec<_>>()
                .join(",");
            if let Some(cache) = &cache {
                let mut ready = Vec::new();
                let mut pending = Vec::new();
                for (modified, path) in &files {
                    let mut target = thumbnail_path(cache, path, *modified);
                    // Preserve warm thumbnails keyed by the old linked path.
                    if root != dir && !target.is_file() {
                        if let Ok(relative) = path.strip_prefix(&root) {
                            let old = thumbnail_path(cache, &dir.join(relative), *modified);
                            if old.is_file() {
                                target = old;
                            }
                        }
                    }
                    let key = revelation_wallpapers::quote_json(&path.to_string_lossy());
                    if target.is_file() {
                        ready.push(format!(
                            "{key}:{}",
                            revelation_wallpapers::quote_json(&target.to_string_lossy())
                        ));
                    } else if eager {
                        pending.push((key, path, target));
                    }
                }
                writeln!(
                    output,
                    "{{\"files\":[{encoded}],\"previews\":{{{}}}}}",
                    ready.join(",")
                )?;
                output.flush()?;
                for (key, path, target) in pending {
                    let preview = if make_thumbnail(path, &target) {
                        &target
                    } else {
                        path
                    };
                    writeln!(
                        output,
                        "{{\"key\":{key},\"preview\":{}}}",
                        revelation_wallpapers::quote_json(&preview.to_string_lossy())
                    )?;
                    output.flush()?;
                }
            } else {
                writeln!(output, "[{encoded}]")?;
                output.flush()?;
            }
            previous = Some(files);
        }
        let Some(fd) = fd else { return Ok(()) };
        let mut fds = [
            PollFd {
                fd: fd.as_raw_fd(),
                events: 1,
                revents: 0,
            },
            PollFd {
                fd: 0,
                events: 1,
                revents: 0,
            },
        ];
        loop {
            if unsafe { poll(fds.as_mut_ptr(), fds.len(), -1) } >= 0 {
                break;
            }
            let err = io::Error::last_os_error();
            if err.kind() != io::ErrorKind::Interrupted {
                return Err(err);
            }
        }
        if fds[1].revents != 0 && io::stdin().read(&mut [0; 128])? == 0 {
            return Ok(());
        }
        // Rebuild the descriptor after either event, replacing stale subdirectory watches.
    }
}
