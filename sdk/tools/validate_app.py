"""Validate an iFruit Store app folder against sdk/manifest_schema.json.

Usage:
    python sdk/tools/validate_app.py examples/hello
"""

from __future__ import annotations

import json
import pathlib
import re
import sys

SDK = pathlib.Path(__file__).resolve().parents[1]
SCHEMA_PATH = SDK / "manifest_schema.json"
RESERVED = {"ifruit_store", "now_playing"}
SLUG_RE = re.compile(r"^[a-z0-9_]{2,23}$")


COLORS = set("night charcoal paper silver white black ink slate mist blue purple red green amber accent secondary".split())


def validate_style(style, actions=None):
    if not isinstance(style, dict):
        raise ValueError("Expected a style object")
    allowed = {"fill", "text"} if actions is None else {
        "background", "surface", "header", "title", "text", "muted", "accent", "onAccent"
    }
    for key, value in style.items():
        if key == "buttons" and actions is not None:
            if not isinstance(value, dict) or not set(value) <= set(map(str, range(actions))):
                raise ValueError("Invalid button index")
            for button in value.values():
                validate_style(button)
        elif key == "radius" or (key == "gap" and actions is not None):
            if type(value) is not int or not 0 <= value <= (48 if key == "radius" else 32):
                raise ValueError(f"Invalid {key}")
        elif key not in allowed or not isinstance(value, str) or value not in COLORS:
            raise ValueError(f"Invalid style property or color for {key}")


def validate_layout(path: pathlib.Path) -> list[str]:
    if not path.exists():
        return []
    try:
        with path.open("rb") as stream:
            raw = stream.read(65537)
        if len(raw) > 65536:
            return ["layout.json exceeds 64 KiB"]
        data = json.loads(raw.decode("utf-8"))
        if (not isinstance(data, dict) or set(data) - {"theme"} != {"version", "rows", "pages"}
                or type(data["version"]) is not int or data["version"] not in (1, 2)):
            return ["layout.json requires version 1 or 2, rows and pages"]
        rows, pages = data["rows"], data["pages"]
        widths = {"heading": 1, "text": 1, "metric": 2, "action": 2, "primary": 1, "button": 1,
                  "slider": 2, "meter": 2, "toggle": 2, "stepper": 1, "pair": 2, "trio": 3}
        advanced = data["version"] == 2
        if advanced:
            widths.update(switch=2, range=2, quad=4)
        if not isinstance(rows, list) or any(not isinstance(r, str) or r not in widths for r in rows):
            return ["Unknown layout row"]
        actions = {"action": 1, "button": 1, "primary": 1, "slider": 2, "toggle": 1, "stepper": 2, "pair": 2, "trio": 3}
        if advanced:
            actions.update(switch=1, range=2, quad=4)
        count = sum(widths[r] for r in rows)
        max_fields, max_actions = (16, 12) if advanced else (10, 6)
        if count > max_fields or not 1 <= sum(actions.get(r, 0) for r in rows) <= max_actions:
            return [f"Expected 1-{max_actions} actions and at most {max_fields} fields"]
        validate_style(data.get("theme", {}), sum(actions.get(r, 0) for r in rows))
        if not isinstance(pages, list) or not 1 <= len(pages) <= 16:
            return ["Expected 1-16 pages"]
        for i, page in enumerate(pages):
            if not isinstance(page, list) or len(page) != count:
                return [f"Page {i} requires {count} fields"]
            for value in page:
                if (not isinstance(value, str) or not value.strip() or len(value.encode()) > 511
                        or value.strip().startswith("IFRUIT_") or re.search(r"[\x00-\x1f\x7f-\x9f]", value)):
                    return [f"Invalid text on page {i}"]
            offset = 0
            for row in rows:
                offset += widths[row]
                value = page[offset - 1].strip()
                if row in ("slider", "meter", "range") and (not re.fullmatch("[0-9]+", value) or int(value) > 100):
                    return [f"Expected percentage 0-100 on page {i}"]
                if row in ("toggle", "switch") and value not in ("On", "Off", "Unknown"):
                    return [f"Expected On, Off or Unknown on page {i}"]
    except (OSError, ValueError, RecursionError) as exc:
        return [f"Invalid layout.json: {exc}"]
    return []


def validate_app_dir(app_dir: pathlib.Path) -> list[str]:
    errors: list[str] = []
    manifest_path = app_dir / "manifest.json"
    if not manifest_path.is_file():
        return [f"Missing manifest.json in {app_dir}"]

    try:
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return [f"Failed to read JSON: {exc}"]

    if not isinstance(manifest, dict):
        return ["manifest.json root must be an object"]

    allowed_keys = set(schema["properties"].keys())
    for key in schema["required"]:
        if key not in manifest:
            errors.append(f"Missing required field: {key}")
    extra = sorted(set(manifest.keys()) - allowed_keys)
    if extra:
        errors.append(f"Unexpected fields: {', '.join(extra)}")

    if type(manifest.get("schema_version")) is not int or manifest["schema_version"] != 1:
        errors.append("schema_version must be 1")
    slug = manifest.get("slug", "")
    if not isinstance(slug, str) or not SLUG_RE.fullmatch(slug):
        errors.append(f"Invalid slug: {slug!r}")
    elif app_dir.resolve().name != slug:
        errors.append("The app folder must match the slug exactly.")
    elif slug in RESERVED:
        errors.append("This slug belongs to a built-in app.")
    for key in ("version", "author", "description", "homepage", "icon"):
        if key not in manifest:
            continue
        spec = schema["properties"][key]
        value = manifest[key]
        if (not isinstance(value, str) or len(value) < spec.get("minLength", 0)
                or len(value) > spec.get("maxLength", float("inf"))
                or not re.match(spec.get("pattern", ""), value)):
            errors.append(f"Invalid {key}")
    if not isinstance(manifest.get("autostart", False), bool):
        errors.append("autostart must be a boolean")
    args = manifest.get("args", [])
    if not isinstance(args, list) or not all(isinstance(arg, str) for arg in args):
        errors.append("args must be an array of strings")
    permissions = manifest.get("permissions", [])
    choices = schema["properties"]["permissions"]["items"]["enum"]
    if (not isinstance(permissions, list) or any(v not in choices for v in permissions)
            or len(permissions) != len(set(permissions))):
        errors.append("permissions must contain unique supported values")
    name = manifest.get("name", "")
    if not isinstance(name, str) or not (1 <= len(name) <= 47):
        errors.append("name must be 1..47 characters")
    runtime = manifest.get("runtime", "")
    if runtime not in schema["properties"]["runtime"]["enum"]:
        errors.append(f"Unsupported runtime: {runtime!r}")
    entry = manifest.get("entrypoint", "")
    if not isinstance(entry, str) or not entry or entry.startswith(("/", "\\")) or ".." in entry or ":" in entry:
        errors.append(f"Unsafe entrypoint: {entry!r}")
    elif not (app_dir / entry).resolve().is_relative_to(app_dir.resolve()):
        errors.append("Entrypoint must stay inside the app directory")
    elif not (app_dir / entry).is_file():
        errors.append(f"Entrypoint file not found: {entry}")

    return errors + validate_layout(app_dir / 'layout.json')


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("Usage: python sdk/tools/validate_app.py <app_dir>", file=sys.stderr)
        return 2
    app_dir = pathlib.Path(argv[1])
    errors = validate_app_dir(app_dir)
    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1
    manifest = json.loads((app_dir / "manifest.json").read_text(encoding="utf-8"))
    name = manifest["name"]
    caption = name[:14]
    print(f"Home screen tile: {json.dumps(caption)} (host-assigned icon)")
    if name != caption:
        print("Warning: the tile shows only the first 14 characters of the name.")
    if "icon" in manifest:
        print("Warning: the host ignores manifest.icon. Omit it from new packages.")
    print(f"OK: {app_dir} is a valid iFruit Store app package.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))

