"""Validation tests for Home Assistant and iFruit Store example apps."""

from __future__ import annotations

import importlib.util
import pathlib
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS_DIR = ROOT / "sdk" / "tools"
sys.path.insert(0, str(TOOLS_DIR))


def load_module(name: str, path: pathlib.Path):
    spec = importlib.util.spec_from_file_location(name, path)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestExamples(unittest.TestCase):
    def test_all_example_apps_validate(self) -> None:
        validator = load_module("validate_app", TOOLS_DIR / "validate_app.py")
        for slug in ("hello", "home_assistant"):
            errors = validator.validate_app_dir(ROOT / "examples" / slug)
            self.assertEqual(errors, [], f"{slug} failed validation: {errors}")

    def test_home_assistant_handles_unconfigured_state(self) -> None:
        ha = load_module("ha_main", ROOT / "examples" / "home_assistant" / "main.py")
        line1, line2 = ha.build_summary({})
        self.assertEqual(line1, "Home Assistant")
        self.assertIn("config.json", line2)

    def test_ifruit_store_filters_https_sources(self) -> None:
        store = load_module("store_main", ROOT / "store" / "reference.py")
        with tempfile.TemporaryDirectory() as tmp:
            p = pathlib.Path(tmp) / "store.txt"
            p.write_text(
                "# comment\nhttp://bad.example/index.json\nhttps://good.example/index.json\n",
                encoding="utf-8",
            )
            self.assertEqual(store.parse_store_urls(p), ["https://good.example/index.json"])

    def test_ifruit_store_summarize_apps(self) -> None:
        store = load_module("store_main", ROOT / "store" / "reference.py")
        apps = [
            {"slug": "a", "enabled": True},
            {"slug": "b", "enabled": False},
            {"slug": "c"},
        ]
        self.assertEqual(store.summarize_apps(apps), (3, 2))
        self.assertEqual(store.summarize_apps([]), (0, 0))

    def test_ifruit_store_repo_index_and_verified_zip(self) -> None:
        import hashlib
        import io
        import json
        import zipfile

        store = load_module("store_main", ROOT / "store" / "reference.py")
        good_sha = "a" * 64
        raw = json.dumps(
            {
                "schema_version": 1,
                "apps": [
                    {"slug": "demo", "name": "Demo", "version": "0.1", "package_url": "https://x.test/demo.zip", "sha256": good_sha},
                    {"slug": "bad_http", "name": "Bad", "version": "0.1", "package_url": "http://x.test/bad.zip", "sha256": good_sha},
                    {"slug": "bad_sha", "name": "Bad", "version": "0.1", "package_url": "https://x.test/bad.zip", "sha256": "nope"},
                ],
            }
        )
        entries = store.parse_repo_index(raw)
        self.assertEqual([e["slug"] for e in entries], ["demo"])

        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as zf:
            zf.writestr("manifest.json", '{"slug":"demo"}')
            zf.writestr("main.py", "print('ok')\n")
            zf.writestr("config.json", '{"token":"default"}')
        payload = buf.getvalue()
        digest = hashlib.sha256(payload).hexdigest()

        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            app_dir = root / "apps" / "demo"
            app_dir.mkdir(parents=True)
            (app_dir / "config.json").write_text('{"token":"user"}', encoding="utf-8")

            with self.assertRaises(ValueError):
                store.install_verified_zip(root, "demo", payload, "0" * 64)

            installed = store.install_verified_zip(root, "demo", payload, digest)
            self.assertTrue((installed / "main.py").is_file())
            self.assertEqual((installed / "config.json").read_text(encoding="utf-8"), '{"token":"user"}')

        evil_buf = io.BytesIO()
        with zipfile.ZipFile(evil_buf, "w") as zf:
            zf.writestr("manifest.json", '{"slug":"demo"}')
            zf.writestr("../escape.txt", "nope")
        evil_payload = evil_buf.getvalue()
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError):
                store.install_verified_zip(
                    pathlib.Path(tmp), "demo", evil_payload, hashlib.sha256(evil_payload).hexdigest()
                )


if __name__ == "__main__":
    unittest.main()

