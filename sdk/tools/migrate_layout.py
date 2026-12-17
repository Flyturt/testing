"""Convert an existing v1/v2 app layout to the preview layout v3 shape.

Usage:
    python sdk/tools/migrate_layout.py <app_dir>
    python sdk/tools/migrate_layout.py <app_dir> --write

Without --write the converted JSON is printed and layout.json is untouched.
With --write the file is replaced atomically after validation. The conversion
keeps the rows, labels, theme and action numbering of every page: all screens
share the old rows, auto is false, and old button overrides move to each screen.
Layout v3 requires 2-16 pages; single-page layouts stay on v1/v2. A fixed-screen
app without layout.json needs no conversion.
"""

from __future__ import annotations

import argparse
import copy
import json
import os
import pathlib
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import validate_app


def migrate_layout(data: dict) -> dict:
    """Return equivalent layout v3 data, or raise ValueError when not applicable."""
    if not isinstance(data, dict):
        raise ValueError("layout.json must contain an object")
    if data.get("version") == 3:
        return copy.deepcopy(data)
    if data.get("version") not in (1, 2):
        raise ValueError("only layout version 1, 2 or 3 is supported")
    pages = data.get("pages")
    if not isinstance(pages, list) or not 2 <= len(pages) <= 16:
        raise ValueError("layout v3 requires 2-16 pages; single-page layouts stay on v1/v2")
    rows = data.get("rows")
    if not isinstance(rows, list):
        raise ValueError("layout needs a rows list")
    theme = copy.deepcopy(data.get("theme", {}))
    if not isinstance(theme, dict):
        raise ValueError("theme must be an object")
    buttons = theme.pop("buttons", {})
    if not isinstance(buttons, dict):
        raise ValueError("theme.buttons must be an object")
    return {
        "version": 3,
        "rows": copy.deepcopy(rows),
        "pages": copy.deepcopy(pages),
        "theme": theme,
        "screens": [
            {"rows": copy.deepcopy(rows), "buttons": copy.deepcopy(buttons), "auto": False}
            for _ in pages
        ],
    }


def _validate_data(data: dict) -> list[str]:
    with tempfile.TemporaryDirectory() as work:
        path = pathlib.Path(work) / "layout.json"
        path.write_text(json.dumps(data), encoding="utf-8")
        return validate_app.validate_layout(path)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("app_dir", type=pathlib.Path, help="app folder containing layout.json")
    parser.add_argument("--write", action="store_true", help="replace layout.json after validation")
    args = parser.parse_args(argv)
    path = args.app_dir / "layout.json"
    if not args.app_dir.is_dir():
        print(f"ERROR: not a folder: {args.app_dir}", file=sys.stderr)
        return 1
    if not path.is_file():
        print("No layout.json: this fixed-screen app needs no conversion.", file=sys.stderr)
        return 1
    errors = validate_app.validate_layout(path)
    if errors:
        print("ERROR: existing layout is not valid:", file=sys.stderr)
        for error in errors:
            print(f"  {error}", file=sys.stderr)
        return 1
    try:
        original = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        print(f"ERROR: cannot read layout.json: {exc}", file=sys.stderr)
        return 1
    if original.get("version") == 3:
        print("Layout is already version 3; no changes made.")
        return 0
    try:
        converted = migrate_layout(original)
    except ValueError as exc:
        print(f"ERROR: cannot migrate: {exc}", file=sys.stderr)
        return 1
    errors = _validate_data(converted)
    if errors:
        print("ERROR: converted layout did not validate; layout.json was not changed:", file=sys.stderr)
        for error in errors:
            print(f"  {error}", file=sys.stderr)
        return 1
    payload = json.dumps(converted, indent=2, ensure_ascii=False) + "\n"
    note = (f"Migrated layout v{original['version']} -> v3 ({len(converted['pages'])} screens; "
            "auto=false; action numbers unchanged).")
    if args.write:
        temporary = path.with_name("layout.json.tmp")
        temporary.write_bytes(payload.encode("utf-8"))
        os.replace(temporary, path)
        print(note)
    else:
        sys.stdout.write(payload)
        print(note + " Pass --write to update layout.json.", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
