"""Create a standalone, dependency-free Python app from the bundled example."""
import argparse
import json
import shutil
import os
from pathlib import Path

from validate_app import SLUG_RE, RESERVED, validate_app_dir

TEMPLATE = Path(__file__).resolve().parents[1] / "templates" / "tap_counter"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("slug")
    parser.add_argument("name")
    parser.add_argument("--output", type=Path, default=Path("local_apps"))
    args = parser.parse_args()
    if not SLUG_RE.fullmatch(args.slug) or args.slug in RESERVED or getattr(os.path, "isreserved", lambda name: Path(name).is_reserved())(args.slug):
        parser.error("Choose an unused folder name with 2-23 lowercase letters, digits or underscores.")
    if not 1 <= len(args.name.strip()) <= 47 or not args.name.isprintable():
        parser.error("Choose a printable name of 1-47 characters.")
    dest = args.output / args.slug
    if dest.exists():
        parser.error(f"Refusing to overwrite {dest}")
    manifest = json.loads((TEMPLATE / "manifest.json").read_text(encoding="utf-8"))
    manifest.update(slug=args.slug, name=args.name.strip())
    dest.mkdir(parents=True)
    (dest / "manifest.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    shutil.copyfile(TEMPLATE / "main.py", dest / "main.py")
    errors = validate_app_dir(dest)
    if errors:
        parser.error("; ".join(errors))
    print(f"Created {dest}. Run python \"{dest / 'main.py'}\" --self-test")


if __name__ == "__main__":
    main()
