use std::{
    fs,
    os::unix::fs::symlink,
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

#[test]
fn linked_gallery_matches_the_saved_wallpaper() {
    let home = std::env::temp_dir().join(format!("kiroshi-test-gallery-{}", std::process::id()));
    fs::create_dir(&home).unwrap();
    let real = home.join("photos");
    let linked = home.join("Wallpapers");
    fs::create_dir(&real).unwrap();
    symlink(&real, &linked).unwrap();
    let original = real.join("sky.png");
    fs::write(&original, b"").unwrap();
    symlink(&original, real.join("alias.png")).unwrap();
    let output = Command::new(env!("CARGO_BIN_EXE_kiroshi-wallpaper-list"))
        .arg(&linked)
        .arg("--cached-thumbnails")
        .env("XDG_CACHE_HOME", &home)
        .output()
        .unwrap();
    let expected = revelation_wallpapers::quote_json(&original.canonicalize().unwrap().to_string_lossy());
    fs::remove_dir_all(home).unwrap();

    assert!(output.status.success());
    assert_eq!(
        String::from_utf8(output.stdout).unwrap().trim(),
        format!(r#"{{"files":[{expected}],"previews":{{}}}}"#)
    );
}

#[test]
fn one_shot_gallery_exits_with_stdin_open() {
    let home = std::env::temp_dir().join(format!("kiroshi-test-once-{}", std::process::id()));
    fs::create_dir(&home).unwrap();
    let nested = home.join("subdir");
    fs::create_dir(&nested).unwrap();
    let image = nested.join("night.webp");
    fs::write(&image, b"").unwrap();
    fs::write(home.join("ignore.txt"), b"").unwrap();
    let mut child = Command::new(env!("CARGO_BIN_EXE_kiroshi-wallpaper-list"))
        .arg(&home)
        .arg("--once")
        .env("XDG_CACHE_HOME", &home)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(3);
    while child.try_wait().unwrap().is_none() {
        if Instant::now() >= deadline {
            let _ = child.kill();
            break;
        }
        thread::sleep(Duration::from_millis(10));
    }
    let output = child.wait_with_output().unwrap();
    let expected = revelation_wallpapers::quote_json(&image.canonicalize().unwrap().to_string_lossy());
    let created_cache = home.join("kiroshi").exists();
    fs::remove_dir_all(home).unwrap();
    assert!(output.status.success());
    assert!(!created_cache);
    assert_eq!(
        String::from_utf8(output.stdout).unwrap().trim(),
        format!("[{expected}]")
    );
}
