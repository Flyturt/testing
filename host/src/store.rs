//! Local app scanner and `store.txt` HTTPS repository parser.
//!
//! Security rules (from `AGENTS.md`):
//! - Remote repository URLs and package URLs MUST use `https://`.
//! - Every remote package entry requires a valid 64-character hex SHA-256 digest.

use std::collections::HashSet;
use std::path::{Path, PathBuf};

use crate::manifest::AppManifest;

/// A discovered local app in `mods\ifruit\apps\<slug>\`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LocalApp {
    pub dir: PathBuf,
    pub manifest: AppManifest,
    pub enabled: bool,
    pub installed: bool,
}

pub fn built_in(slug: &str) -> bool {
    matches!(slug, "ifruit_store" | "now_playing")
}

fn setting(dir: &Path, slug: &str) -> PathBuf {
    dir.join("settings").join(format!("{slug}.txt"))
}

fn setting_text(slug: &str, value: &str) -> String {
    format!("# {slug} - Close the game before editing this file.\n# on = install and enable, off = disable, available = show in the Store only\n# Only enable apps you trust. Change the last line and save.\n{value}\n")
}

fn state(dir: &Path, slug: &str) -> (bool, bool) {
    let Ok(text) = std::fs::read_to_string(setting(dir, slug)) else {
        return (false, false);
    };
    let mut values = text
        .trim_start_matches('\u{feff}')
        .lines()
        .map(str::trim)
        .filter(|l| !l.is_empty() && !l.starts_with('#'));
    match (values.next(), values.next()) {
        (Some(v), None) if v.eq_ignore_ascii_case("on") => (true, true),
        (Some(v), None) if v.eq_ignore_ascii_case("off") => (true, false),
        _ => (false, false),
    }
}

/// Settings live outside the supplied app package. A manifest cannot grant itself access.
pub fn set_app_enabled(data_dir: &Path, slug: &str, on: bool) -> std::io::Result<bool> {
    if !crate::manifest::is_valid_slug(slug) || built_in(slug) {
        return Ok(false);
    }
    if !scan_local_apps(data_dir)
        .iter()
        .any(|a| a.manifest.slug == slug)
    {
        return Ok(false);
    }
    let path = setting(data_dir, slug);
    let value = if on { "on" } else { "off" };
    std::fs::write(path, setting_text(slug, value))?;
    Ok(true)
}

/// Scans `data_dir/apps/*` for valid `manifest.json` entries.
pub fn scan_local_apps(data_dir: &Path) -> Vec<LocalApp> {
    let apps_dir = data_dir.join("apps");
    let Ok(entries) = std::fs::read_dir(apps_dir) else {
        return Vec::new();
    };
    let mut found = Vec::new();
    let _ = std::fs::create_dir_all(data_dir.join("settings"));
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_dir() {
            continue;
        }
        let manifest_path = path.join("manifest.json");
        let Ok(raw) = std::fs::read_to_string(&manifest_path) else {
            continue;
        };
        if let Ok(manifest) = AppManifest::parse_json(&raw) {
            let slug = &manifest.slug;
            if built_in(slug) || entry.file_name() != slug.as_str() {
                continue;
            }
            let config = setting(data_dir, slug);
            if !config.exists() {
                let _ = crate::paths::seed(&config, &setting_text(slug, "available"));
            }
            let (installed, enabled) = state(data_dir, slug);
            found.push(LocalApp {
                dir: path,
                manifest,
                enabled,
                installed,
            });
        }
    }
    found.sort_by(|a, b| a.manifest.slug.cmp(&b.manifest.slug));
    found
}

/// Parses `store.txt`, returning deduplicated `https://` repository URLs.
/// Lines that are blank, start with `#`, or do not use `https://` are skipped.
pub fn parse_store_txt(contents: &str) -> Vec<String> {
    let mut seen = HashSet::new();
    let mut urls = Vec::new();
    for line in contents.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        if !trimmed.starts_with("https://") {
            continue;
        }
        if seen.insert(trimmed.to_string()) {
            urls.push(trimmed.to_string());
        }
    }
    urls
}

/// Checks whether a string is a valid 64-character lowercase/uppercase hex SHA-256 digest.
pub fn is_valid_sha256(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit())
}

/// A validated remote app entry from a repository's `index.json`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RepoAppEntry {
    pub slug: String,
    pub name: String,
    pub version: String,
    pub package_url: String,
    pub sha256: String,
}

/// Parses and validates a repository `index.json` payload.
/// Rejects entries that do not use `https://` or lack a valid 64-hex SHA-256 digest.
pub fn parse_repo_index(raw: &str) -> Vec<RepoAppEntry> {
    let mut entries = Vec::new();
    let Some(apps_pos) = raw.find("\"apps\"") else {
        return entries;
    };
    let rest = &raw[apps_pos..];
    let Some(arr_start) = rest.find('[') else {
        return entries;
    };
    let body = &rest[arr_start + 1..];

    let mut depth = 0usize;
    let mut obj_start: Option<usize> = None;
    for (i, ch) in body.char_indices() {
        match ch {
            '{' => {
                if depth == 0 {
                    obj_start = Some(i);
                }
                depth += 1;
            }
            '}' => {
                depth = depth.saturating_sub(1);
                if depth == 0 {
                    if let Some(start) = obj_start.take() {
                        let slice = &body[start..=i];
                        if let Some(entry) = parse_repo_entry(slice) {
                            entries.push(entry);
                        }
                    }
                }
            }
            ']' if depth == 0 => break,
            _ => {}
        }
    }
    entries
}

fn parse_repo_entry(obj: &str) -> Option<RepoAppEntry> {
    let slug = crate::manifest::json_str(obj, "slug")?;
    if !crate::manifest::is_valid_slug(&slug) {
        return None;
    }
    let name = crate::manifest::json_str(obj, "name")?;
    let version = crate::manifest::json_str(obj, "version")?;
    let package_url = crate::manifest::json_str(obj, "package_url")?;
    if !package_url.starts_with("https://") {
        return None;
    }
    let sha256 = crate::manifest::json_str(obj, "sha256")?;
    if !is_valid_sha256(&sha256) {
        return None;
    }
    Some(RepoAppEntry {
        slug,
        name,
        version,
        package_url,
        sha256,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_store_txt_filters_non_https_comments_and_dupes() {
        let txt = r#"
            # Comment line
            http://insecure.example.com/index.json
            https://example.com/repo/index.json
            https://example.com/repo/index.json

            https://raw.githubusercontent.com/org/repo/main/index.json
            ftp://files.example.com/index.json
        "#;
        assert_eq!(
            parse_store_txt(txt),
            vec![
                "https://example.com/repo/index.json".to_string(),
                "https://raw.githubusercontent.com/org/repo/main/index.json".to_string(),
            ]
        );
    }

    #[test]
    fn validates_sha256_digests() {
        assert!(is_valid_sha256(
            "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
        ));
        assert!(!is_valid_sha256("too_short"));
        assert!(!is_valid_sha256(
            "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz"
        ));
    }

    #[test]
    fn enable_disable_local_app() {
        let root = std::env::temp_dir().join(format!(
            "ifruit_store_test_{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let app_dir = root.join("apps").join("demo_app");
        std::fs::create_dir_all(&app_dir).unwrap();
        std::fs::write(
            app_dir.join("manifest.json"),
            r#"{"schema_version":1,"slug":"demo_app","name":"Demo","version":"0.1","author":"Test","description":"d","runtime":"python","entrypoint":"main.py","layout":"layout.json","autostart":false,"permissions":[]}"#,
        )
        .unwrap();

        let store_dir = root.join("apps").join("ifruit_store");
        std::fs::create_dir_all(&store_dir).unwrap();

        assert_eq!(scan_local_apps(&root).len(), 1);
        assert!(!scan_local_apps(&root)[0].enabled);

        assert!(set_app_enabled(&root, "demo_app", false).unwrap());
        assert!(!scan_local_apps(&root)[0].enabled);

        assert!(set_app_enabled(&root, "demo_app", true).unwrap());
        assert!(scan_local_apps(&root)[0].enabled);

        // Reject path traversal and protect built-in store app.
        assert!(!set_app_enabled(&root, "../escape", false).unwrap());
        assert!(store_dir.is_dir());
        assert!(app_dir.is_dir());

        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn parse_repo_index_filters_insecure_and_bad_hashes() {
        let raw = r#"{
            "schema_version": 1,
            "apps": [
                {
                    "slug": "hello",
                    "name": "Hello",
                    "version": "0.1",
                    "package_url": "https://example.com/hello.zip",
                    "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
                },
                {
                    "slug": "insecure",
                    "name": "Insecure",
                    "version": "0.1",
                    "package_url": "http://example.com/bad.zip",
                    "sha256": "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
                },
                {
                    "slug": "bad_hash",
                    "name": "Bad Hash",
                    "version": "0.1",
                    "package_url": "https://example.com/badhash.zip",
                    "sha256": "not-a-hash"
                }
            ]
        }"#;
        let entries = parse_repo_index(raw);
        assert_eq!(entries.len(), 1);
        assert_eq!(entries[0].slug, "hello");
    }
}
