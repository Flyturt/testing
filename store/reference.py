"""Offline index and package checks. The host only installs local apps."""
from __future__ import annotations

import hashlib
import io
import json
import pathlib
import re
import zipfile

def parse_store_urls(store_txt: pathlib.Path) -> list[str]:
    if not store_txt.is_file():
        return []
    seen: set[str] = set()
    urls: list[str] = []
    for line in store_txt.read_text(encoding="utf-8").splitlines():
        item = line.strip()
        if not item or item.startswith("#") or not item.startswith("https://"):
            continue
        if item not in seen:
            seen.add(item)
            urls.append(item)
    return urls


def summarize_apps(apps: list[dict]) -> tuple[int, int]:
    total = len(apps)
    enabled = sum(1 for a in apps if a.get("enabled", True))
    return total, enabled


_SLUG_RE = re.compile(r"^[a-z0-9_]{2,23}$")
_SHA256_RE = re.compile(r"^[0-9a-fA-F]{64}$")


def parse_repo_index(raw: str) -> list[dict]:
    """Parses a repository index.json, keeping only HTTPS + valid SHA-256 entries."""
    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        return []
    entries = data.get("apps", [])
    if not isinstance(entries, list):
        return []
    valid: list[dict] = []
    for item in entries:
        if not isinstance(item, dict):
            continue
        slug = str(item.get("slug", ""))
        url = str(item.get("package_url", ""))
        sha = str(item.get("sha256", ""))
        if _SLUG_RE.match(slug) and url.startswith("https://") and _SHA256_RE.match(sha):
            valid.append(item)
    return valid


def install_verified_zip(data_dir: pathlib.Path, slug: str, payload: bytes, expected_sha256: str) -> pathlib.Path:
    """Verifies SHA-256 and extracts an app .zip into apps/<slug>/ safely.

    Prevents path traversal (zip-slip), rejects non-manifest packages, and
    preserves any existing user `config.json`.
    """
    if not _SLUG_RE.match(slug):
        raise ValueError(f"Invalid app slug: {slug!r}")
    if not _SHA256_RE.match(expected_sha256):
        raise ValueError("Invalid SHA-256 digest")
    actual = hashlib.sha256(payload).hexdigest()
    if actual.lower() != expected_sha256.lower():
        raise ValueError(f"SHA-256 mismatch: expected {expected_sha256}, got {actual}")

    dest = (data_dir / "apps" / slug).resolve()
    apps_root = (data_dir / "apps").resolve()
    if apps_root not in dest.parents:
        raise ValueError("Target directory escapes apps/")

    with zipfile.ZipFile(io.BytesIO(payload), "r") as zf:
        names = [info.filename for info in zf.infolist() if not info.is_dir()]
        if "manifest.json" not in names:
            raise ValueError("Package is missing manifest.json")
        for name in names:
            target = (dest / name).resolve()
            if dest not in target.parents and target != dest:
                raise ValueError(f"Unsafe path in package: {name!r}")

        dest.mkdir(parents=True, exist_ok=True)
        for info in zf.infolist():
            if info.is_dir():
                continue
            rel = pathlib.PurePosixPath(info.filename)
            if rel.name == "config.json" and (dest / rel).exists():
                continue
            target = (dest / rel).resolve()
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(zf.read(info.filename))

    return dest
