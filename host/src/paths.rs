//! Portable data directory resolution (`mods\ifruit\` or `IFRUIT_DATA_DIR`).

use std::path::{Path, PathBuf};

/// Resolves the iFruit Store data directory.
///
/// Order:
/// 1. `IFRUIT_DATA_DIR` environment variable if set and non-empty.
/// 2. `<dll_dir>\ifruit` beside the loaded host DLL.
pub fn resolve_data_dir(env_override: Option<&str>, dll_dir: Option<&Path>) -> PathBuf {
    if let Some(val) = env_override.map(str::trim).filter(|s| !s.is_empty()) {
        return PathBuf::from(val);
    }
    if let Some(dir) = dll_dir {
        return dir.join("ifruit");
    }
    PathBuf::from("ifruit")
}

/// Seed the user-facing files once. Never truncate an existing config or guide.
pub(crate) fn seed(path: &Path, content: &str) -> std::io::Result<()> {
    use std::io::Write;
    match std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
    {
        Ok(mut f) => f.write_all(content.as_bytes()),
        Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => Ok(()),
        Err(e) => Err(e),
    }
}

pub fn ensure_layout(data_dir: &Path) -> std::io::Result<()> {
    for sub in ["logs", "apps", "settings"] {
        std::fs::create_dir_all(data_dir.join(sub))?;
    }
    seed(
        &data_dir.join("README.txt"),
        r#"iFruit Store

The Store and music controls are built in. All you need is ifruit_store.dll.

Add an app
1. Unzip the app. Copy its entire folder into apps.
   For example, apps\hello should contain manifest.json and main.py.
2. Open iFruit Store on your phone. Reopen the Store if it was already open.
3. Select Install and press A. The app will appear on your home screen.
   Only install apps you trust. Apps run as programs on your PC.

Manage apps
The home screen has room for three extra apps. Choose Disable in the Store
to hide an app and stop it. Choose Enable to bring it back. Your files stay intact.
You can also close the game and edit the last line in settings\<app name>.txt.
Use on to enable the app, off to disable it, or available to show it only in the Store.

Missing an app?
Check that manifest.json is inside the app folder, not another folder inside it.
Keep the original folder name. It must match the slug in manifest.json.
The Store lists Python and Node.js requirements. Check each Windows app's
release notes for any additional runtime requirements. See logs\host.log for startup errors.
"#,
    )?;
    seed(&data_dir.join("store.txt"),
         "# Reserved for HTTPS sources. This build installs local apps only.\n# Use one HTTPS address per line. Lines starting with # are comments.\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_file_install_and_update_preserve_user_data() {
        let root = std::env::temp_dir().join(format!(
            "ifruit-install-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir(&root).unwrap();
        let mods = root.join("mods");
        std::fs::create_dir(&mods).unwrap();
        let dll = mods.join("ifruit_store.dll");
        std::fs::write(&dll, b"first").unwrap();
        let data = resolve_data_dir(None, dll.parent());
        ensure_layout(&data).unwrap();
        assert_eq!(data, mods.join("ifruit"));
        for dir in ["apps", "logs", "settings"] {
            assert!(data.join(dir).is_dir());
        }
        for file in ["store.txt", "README.txt"] {
            assert!(data.join(file).is_file());
        }
        std::fs::create_dir(data.join("apps/timer")).unwrap();
        let files = ["store.txt", "README.txt", "apps/timer/config.json", "settings/timer.txt"];
        for file in files {
            std::fs::write(data.join(file), b"keep").unwrap();
        }
        std::fs::write(dll, b"update").unwrap();
        ensure_layout(&data).unwrap();
        for file in files {
            assert_eq!(std::fs::read(data.join(file)).unwrap(), b"keep");
        }
        std::fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn env_override_takes_priority() {
        let p = resolve_data_dir(
            Some("D:\\Custom\\iFruit"),
            Some(Path::new("C:\\Game\\mods")),
        );
        assert_eq!(p, PathBuf::from("D:\\Custom\\iFruit"));
    }

    #[test]
    fn blank_env_falls_back_to_dll_dir() {
        let p = resolve_data_dir(Some("   "), Some(Path::new("C:\\Game\\mods")));
        assert_eq!(p, PathBuf::from("C:\\Game\\mods").join("ifruit"));
    }

    #[test]
    fn none_env_uses_dll_dir() {
        let p = resolve_data_dir(None, Some(Path::new("C:\\VODKA\\mods")));
        assert_eq!(p, PathBuf::from("C:\\VODKA\\mods").join("ifruit"));
    }
}
