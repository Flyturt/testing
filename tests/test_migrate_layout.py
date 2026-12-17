"""Tests for layout v3 validation and the v1/v2 app layout migration tool."""

from __future__ import annotations

import importlib.util
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOLS = ROOT / "sdk" / "tools"


def load_tool(name):
    spec = importlib.util.spec_from_file_location(name, TOOLS / (name + ".py"))
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


validate_app = load_tool("validate_app")
migrate_layout = load_tool("migrate_layout")


class TestLayoutV3(unittest.TestCase):
    def validate_data(self, data):
        with tempfile.TemporaryDirectory() as work:
            path = pathlib.Path(work) / "layout.json"
            path.write_text(json.dumps(data), encoding="utf-8")
            return validate_app.validate_layout(path)

    def test_migration_preserves_existing_template_behavior(self):
        for name in ("home_panel", "control_lab"):
            with self.subTest(template=name):
                old = json.loads((ROOT / "sdk/templates" / name / "layout.json").read_text(encoding="utf-8"))
                new = migrate_layout.migrate_layout(old)
                self.assertEqual(new["version"], 3)
                self.assertEqual(new["rows"], old["rows"])
                self.assertEqual(new["pages"], old["pages"])
                self.assertNotIn("buttons", new["theme"])
                self.assertEqual(new["theme"], {k: v for k, v in old.get("theme", {}).items() if k != "buttons"})
                expected_buttons = old.get("theme", {}).get("buttons", {})
                self.assertEqual(len(new["screens"]), len(old["pages"]))
                for screen in new["screens"]:
                    self.assertEqual(screen["rows"], old["rows"])
                    self.assertEqual(screen["buttons"], expected_buttons)
                    self.assertFalse(screen["auto"])
                self.assertEqual(self.validate_data(new), [])

    def test_single_page_layout_is_not_forced_to_v3(self):
        data = {"version": 2, "rows": ["button"], "pages": [["Go"]]}
        with self.assertRaisesRegex(ValueError, "2-16 pages"):
            migrate_layout.migrate_layout(data)

    def test_v3_rejects_mismatched_screen_shapes(self):
        good = migrate_layout.migrate_layout(json.loads(
            (ROOT / "sdk/templates/control_lab/layout.json").read_text(encoding="utf-8")))
        bad_cases = []
        data = json.loads(json.dumps(good)); data["theme"]["buttons"] = {}; bad_cases.append(data)
        data = json.loads(json.dumps(good)); data["screens"][1]["auto"] = 1; bad_cases.append(data)
        data = json.loads(json.dumps(good)); data["screens"][0]["rows"] = ["button"]; bad_cases.append(data)
        data = json.loads(json.dumps(good)); data["screens"][0]["buttons"] = {"12": {"fill": "blue"}}; bad_cases.append(data)
        data = json.loads(json.dumps(good)); data["pages"][1] = data["pages"][1][:-1]; bad_cases.append(data)
        for data in bad_cases:
            self.assertTrue(self.validate_data(data))

    def test_v3_allows_page_specific_rows_and_auto_navigation(self):
        data = {
            "version": 3, "rows": ["switch"], "theme": {},
            "pages": [["Lamp", "Off"], ["Level", "50"]],
            "screens": [
                {"rows": ["switch"], "buttons": {}, "auto": False},
                {"rows": ["range"], "buttons": {"0": {"fill": "blue"}}, "auto": True},
            ],
        }
        self.assertEqual(self.validate_data(data), [])

    def test_cli_is_dry_run_by_default_then_writes_valid_v3(self):
        with tempfile.TemporaryDirectory() as work:
            app = pathlib.Path(work) / "control_lab"
            shutil.copytree(ROOT / "sdk/templates/control_lab", app)
            path = app / "layout.json"
            before = path.read_bytes()
            dry = subprocess.run([sys.executable, str(TOOLS / "migrate_layout.py"), str(app)],
                                 capture_output=True, text=True)
            self.assertEqual(dry.returncode, 0, dry.stderr)
            self.assertEqual(json.loads(dry.stdout)["version"], 3)
            self.assertEqual(path.read_bytes(), before)
            written = subprocess.run([sys.executable, str(TOOLS / "migrate_layout.py"), str(app), "--write"],
                                     capture_output=True, text=True)
            self.assertEqual(written.returncode, 0, written.stderr)
            self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["version"], 3)
            self.assertEqual(validate_app.validate_layout(path), [])


if __name__ == "__main__":
    unittest.main()
