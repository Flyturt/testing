//! App `manifest.json` parser and validator (matches `sdk/manifest_schema.json`).

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Runtime {
    Exe,
    Python,
    Node,
}

impl Runtime {
    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "exe" => Some(Self::Exe),
            "python" => Some(Self::Python),
            "node" => Some(Self::Node),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AppManifest {
    pub schema_version: i64,
    pub slug: String,
    pub name: String,
    pub version: String,
    pub runtime: Runtime,
    pub entrypoint: String,
    pub autostart: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ManifestError {
    MissingField(&'static str),
    UnsupportedSchema(i64),
    InvalidSlug(String),
    InvalidName,
    InvalidRuntime(String),
    UnsafeEntrypoint(String),
}

pub fn is_valid_slug(s: &str) -> bool {
    (2..=23).contains(&s.len())
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

pub fn is_safe_relative_path(path: &str) -> bool {
    if path.is_empty() || path.starts_with('/') || path.starts_with('\\') || path.contains(':') {
        return false;
    }
    !path.split(['/', '\\']).any(|seg| seg == "..")
}

impl AppManifest {
    /// Parses and validates a `manifest.json` string using minimal std-only JSON extraction.
    pub fn parse_json(raw: &str) -> Result<Self, ManifestError> {
        let schema_version =
            json_i64(raw, "schema_version").ok_or(ManifestError::MissingField("schema_version"))?;
        if schema_version != 1 {
            return Err(ManifestError::UnsupportedSchema(schema_version));
        }

        let slug = json_str(raw, "slug").ok_or(ManifestError::MissingField("slug"))?;
        if !is_valid_slug(&slug) {
            return Err(ManifestError::InvalidSlug(slug));
        }

        let name = json_str(raw, "name").ok_or(ManifestError::MissingField("name"))?;
        if name.is_empty() || name.chars().count() > 47 {
            return Err(ManifestError::InvalidName);
        }

        let version = json_str(raw, "version").ok_or(ManifestError::MissingField("version"))?;

        let runtime_str = json_str(raw, "runtime").ok_or(ManifestError::MissingField("runtime"))?;
        let runtime =
            Runtime::parse(&runtime_str).ok_or(ManifestError::InvalidRuntime(runtime_str))?;

        let entrypoint =
            json_str(raw, "entrypoint").ok_or(ManifestError::MissingField("entrypoint"))?;
        if !is_safe_relative_path(&entrypoint) {
            return Err(ManifestError::UnsafeEntrypoint(entrypoint));
        }

        let autostart = json_bool(raw, "autostart").unwrap_or(false);

        Ok(Self {
            schema_version,
            slug,
            name,
            version,
            runtime,
            entrypoint,
            autostart,
        })
    }
}

pub(crate) fn json_str(json: &str, key: &str) -> Option<String> {
    let needle = format!("\"{key}\"");
    let start = json.find(&needle)? + needle.len();
    let rest = json[start..].trim_start().strip_prefix(':')?.trim_start();
    let rest = rest.strip_prefix('"')?;
    let mut out = String::new();
    let mut chars = rest.chars();
    while let Some(c) = chars.next() {
        match c {
            '"' => return Some(out),
            '\\' => match chars.next()? {
                '"' => out.push('"'),
                '\\' => out.push('\\'),
                'n' => out.push('\n'),
                'r' => out.push('\r'),
                't' => out.push('\t'),
                other => out.push(other),
            },
            other => out.push(other),
        }
    }
    None
}

pub(crate) fn json_i64(json: &str, key: &str) -> Option<i64> {
    let needle = format!("\"{key}\"");
    let start = json.find(&needle)? + needle.len();
    let rest = json[start..].trim_start().strip_prefix(':')?.trim_start();
    let end = rest
        .find(|c: char| !(c.is_ascii_digit() || c == '-'))
        .unwrap_or(rest.len());
    rest[..end].parse::<i64>().ok()
}

pub(crate) fn json_bool(json: &str, key: &str) -> Option<bool> {
    let needle = format!("\"{key}\"");
    let start = json.find(&needle)? + needle.len();
    let rest = json[start..].trim_start().strip_prefix(':')?.trim_start();
    if rest.starts_with("true") {
        Some(true)
    } else if rest.starts_with("false") {
        Some(false)
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_valid_manifest() {
        let raw = r#"{
            "schema_version": 1,
            "slug": "now_playing",
            "name": "Now Playing",
            "version": "0.1.0",
            "runtime": "python",
            "entrypoint": "main.py",
            "autostart": true
        }"#;
        let m = AppManifest::parse_json(raw).expect("valid manifest");
        assert_eq!(m.slug, "now_playing");
        assert_eq!(m.runtime, Runtime::Python);
        assert!(m.autostart);
    }

    #[test]
    fn rejects_path_traversal_entrypoint() {
        let raw = r#"{
            "schema_version": 1,
            "slug": "evil",
            "name": "Evil",
            "version": "0.1",
            "runtime": "exe",
            "entrypoint": "../steal.exe"
        }"#;
        assert_eq!(
            AppManifest::parse_json(raw),
            Err(ManifestError::UnsafeEntrypoint("../steal.exe".into()))
        );
    }

    #[test]
    fn rejects_dll_runtime() {
        let raw = r#"{
            "schema_version": 1,
            "slug": "bad",
            "name": "Bad",
            "version": "0.1",
            "runtime": "dll",
            "entrypoint": "inject.dll"
        }"#;
        assert_eq!(
            AppManifest::parse_json(raw),
            Err(ManifestError::InvalidRuntime("dll".into()))
        );
    }
}

