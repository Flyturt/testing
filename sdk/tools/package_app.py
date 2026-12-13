"""Package a validated iFruit Store app directory into a `.zip` + SHA-256 index entry.

Usage:
    python sdk/tools/package_app.py sdk/templates/tap_counter dist/tap_counter.zip
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import sys
import zipfile

from validate_app import RESERVED, validate_app_dir

SKIP_NAMES = {"config.json", ".env", "__pycache__", ".git", ".venv", "logs", "store.txt", "sources.txt", "credentials.json", "secrets", ".aws", ".ssh"}
SKIP_SUFFIXES = {".pyc", ".log", ".token", ".key", ".pem", ".dll", ".asi", ".pdb", ".dmp", ".local.json", ".pfx", ".p12", ".zip", ".bak", ".mdmp"}


def package_app(app_dir: pathlib.Path, out_zip: pathlib.Path, package_url: str | None = None) -> dict:
    errors = validate_app_dir(app_dir)
    if errors:
        raise ValueError("Invalid app directory: " + "; ".join(errors))

    manifest = json.loads((app_dir / "manifest.json").read_text(encoding="utf-8"))
    if manifest["slug"] in RESERVED:
        raise ValueError("Choose a slug that is not reserved by the host")
    if out_zip.resolve().is_relative_to(app_dir.resolve()):
        raise ValueError("Choose an output path outside the app directory")
    if package_url is not None and not package_url.startswith("https://"):
        raise ValueError("The package URL must use HTTPS")
    out_zip.parent.mkdir(parents=True, exist_ok=True)

    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        for path in sorted(app_dir.rglob("*")):
            if not path.is_file():
                continue
            if path.is_symlink() or not path.resolve().is_relative_to(app_dir.resolve()):
                continue
            if any(part.lower() in SKIP_NAMES or part.lower().startswith((".env.", "secrets."))
                   for part in path.relative_to(app_dir).parts):
                continue
            if path.name.lower().endswith(tuple(SKIP_SUFFIXES)):
                continue
            arcname = path.relative_to(app_dir).as_posix()
            zf.write(path, arcname=arcname)

    digest = hashlib.sha256(out_zip.read_bytes()).hexdigest()
    entry = {
        "slug": manifest["slug"],
        "name": manifest["name"],
        "version": manifest["version"],
        "author": manifest.get("author", ""),
        "description": manifest.get("description", ""),
        "package_url": package_url or f"https://example.com/releases/{out_zip.name}",
        "sha256": digest,
        "runtime": manifest["runtime"],
        "permissions": manifest.get("permissions", []),
    }
    return entry


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description="Package an iFruit Store app into a zip archive.")
    parser.add_argument("app_dir", type=pathlib.Path)
    parser.add_argument("out_zip", type=pathlib.Path)
    parser.add_argument("--url", default=None, help="HTTPS release URL for index.json")
    args = parser.parse_args(argv[1:])

    try:
        entry = package_app(args.app_dir, args.out_zip, args.url)
    except ValueError as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print(json.dumps(entry, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))

