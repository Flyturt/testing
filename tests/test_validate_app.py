"""Tests for sdk/tools/validate_app.py."""

from __future__ import annotations

import importlib.util
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOOL = ROOT / "sdk" / "tools" / "validate_app.py"


def load_validator():
    spec = importlib.util.spec_from_file_location("validate_app", TOOL)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestValidateApp(unittest.TestCase):
    def test_hello_example_is_valid(self) -> None:
        mod = load_validator()
        errors = mod.validate_app_dir(ROOT / "examples" / "hello")
        self.assertEqual(errors, [])

    def test_missing_dir_reports_error(self) -> None:
        mod = load_validator()
        errors = mod.validate_app_dir(ROOT / "examples" / "does_not_exist")
        self.assertGreaterEqual(len(errors), 1)


if __name__ == "__main__":
    unittest.main()

