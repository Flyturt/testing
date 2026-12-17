"""Tests for sdk/tools/package_app.py."""

from __future__ import annotations

import hashlib
import importlib.util
import pathlib
import sys
import tempfile
import unittest
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS_DIR = ROOT / "sdk" / "tools"
sys.path.insert(0, str(TOOLS_DIR))


def load_module(name: str, path: pathlib.Path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestPackage(unittest.TestCase):
    def test_player_archive_preserves_an_existing_install(self) -> None:
        packager = load_module("package_devkit", ROOT / "scripts/package_devkit.py")
        with tempfile.TemporaryDirectory() as tmp:
            folder = pathlib.Path(tmp)
            dll = folder / "ifruit_store.dll"
            dll.write_bytes(b"test host")
            (folder / "config.json").write_text("private")
            output = folder / "player.zip"
            packager.package_player(dll, output)
            install = folder / "launcher"
            with zipfile.ZipFile(output) as archive:
                self.assertEqual(archive.namelist(), ["mods/ifruit_store.dll"])
                archive.extractall(install)
                self.assertEqual((install / "mods/ifruit_store.dll").read_bytes(), dll.read_bytes())
                settings = install / "mods/ifruit/config.json"
                settings.parent.mkdir()
                settings.write_text("keep")
                archive.extractall(install)
                self.assertEqual(settings.read_text(), "keep")

    def test_reserved_names_rejected(self) -> None:
        validator = load_module("validate_app", TOOLS_DIR / "validate_app.py")
        for slug in ("now_playing", "ifruit_store"):
            with tempfile.TemporaryDirectory() as tmp:
                folder = pathlib.Path(tmp) / slug
                folder.mkdir()
                (folder / "main.py").touch()
                (folder / "manifest.json").write_text(
                    (ROOT / "examples/hello/manifest.json").read_text().replace('"hello"', f'"{slug}"')
                )
                self.assertIn("This slug belongs to a built-in app.", validator.validate_app_dir(folder))

    def test_package_app_creates_zip_and_sha256_and_skips_secrets(self) -> None:
        packager = load_module("package_app", TOOLS_DIR / "package_app.py")
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = pathlib.Path(tmp)
            app_dir = tmp_path / "demo"
            app_dir.mkdir()
            (app_dir / "manifest.json").write_text(
                '{"schema_version":1,"slug":"demo","name":"Demo","version":"0.1.0","runtime":"python","entrypoint":"main.py"}',
                encoding="utf-8",
            )
            (app_dir / "main.py").write_text("print('ok')\n", encoding="utf-8")
            (app_dir / "config.json").write_text('{"secret":"nope"}', encoding="utf-8")
            (app_dir / "debug.log").write_text("log", encoding="utf-8")

            out_zip = tmp_path / "dist" / "demo.zip"
            entry = packager.package_app(app_dir, out_zip, "https://example.com/demo.zip")

            self.assertTrue(out_zip.is_file())
            expected_sha = hashlib.sha256(out_zip.read_bytes()).hexdigest()
            self.assertEqual(entry["sha256"], expected_sha)
            self.assertEqual(entry["package_url"], "https://example.com/demo.zip")

            with zipfile.ZipFile(out_zip) as zf:
                names = set(zf.namelist())
                self.assertIn("manifest.json", names)
                self.assertIn("main.py", names)
                self.assertNotIn("config.json", names)
                self.assertNotIn("debug.log", names)


if __name__ == "__main__":
    unittest.main()

