"""Game-free validation tests for repository layout, manifests, store format, and hygiene."""

from __future__ import annotations

import json
import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent

FORBIDDEN_EXTS = {
    ".zip",
    ".rpf",
    ".dll",
    ".asi",
    ".exe",
    ".pdb",
    ".dmp",
    ".mdmp",
    ".gpr",
    ".gzf",
    ".log",
    ".token",
    ".pem",
    ".key",
}
FORBIDDEN_NAMES = {"config.json", "store.txt", "sources.txt", ".env"}
SLUG_RE = re.compile(r"^[a-z0-9_]{2,23}$")
SHA256_RE = re.compile(r"^[0-9a-f]{64}$")
VERSION_RE = re.compile(r"^\d+\.\d+(?:\.\d+)?$")


class TestScaffold(unittest.TestCase):
    def test_required_files_exist(self) -> None:
        required = [
            "AGENTS.md",
            "CHANGELOG.md",
            "README.md",
            "VERSION",
            ".gitignore",
            "docs/ARCHITECTURE.md",
            "docs/DEVKIT.md",
            "docs/PROTOCOL.md",
            "docs/RELEASING.md",
            "docs/REVERSE_ENGINEERING.md",
            "docs/ROADMAP.md",
            "sdk/manifest_schema.json",
            "store/index.example.json",
            "store/store.example.txt",
            "examples/hello/manifest.json",
        ]
        for rel in required:
            self.assertTrue((ROOT / rel).is_file(), f"Missing required file: {rel}")

    def test_version_format_and_changelog(self) -> None:
        version = (ROOT / "VERSION").read_text(encoding="utf-8").strip()
        self.assertRegex(version, VERSION_RE)
        changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
        self.assertIn(f"v{version}", changelog)

    def test_manifest_schema_is_valid_json(self) -> None:
        schema = json.loads((ROOT / "sdk/manifest_schema.json").read_text(encoding="utf-8"))
        self.assertEqual(schema["properties"]["schema_version"]["const"], 1)
        self.assertIn("slug", schema["required"])
        self.assertIn("entrypoint", schema["required"])

    def test_example_manifest_matches_rules(self) -> None:
        schema = json.loads((ROOT / "sdk/manifest_schema.json").read_text(encoding="utf-8"))
        manifest = json.loads((ROOT / "examples/hello/manifest.json").read_text(encoding="utf-8"))
        allowed_keys = set(schema["properties"].keys())
        allowed_runtimes = set(schema["properties"]["runtime"]["enum"])
        allowed_perms = set(schema["properties"]["permissions"]["items"]["enum"])

        for key in schema["required"]:
            self.assertIn(key, manifest)
        self.assertTrue(set(manifest.keys()).issubset(allowed_keys))
        self.assertEqual(manifest["schema_version"], 1)
        self.assertRegex(manifest["slug"], SLUG_RE)
        self.assertIn(manifest["runtime"], allowed_runtimes)
        self.assertLessEqual(len(manifest["name"]), 47)
        self.assertTrue(set(manifest.get("permissions", [])).issubset(allowed_perms))
        self.assertFalse(manifest["entrypoint"].startswith(("/", "\\")))
        self.assertNotIn("..", manifest["entrypoint"])

    def test_store_index_example(self) -> None:
        index = json.loads((ROOT / "store/index.example.json").read_text(encoding="utf-8"))
        self.assertEqual(index["schema_version"], 1)
        self.assertTrue(index["url"].startswith("https://"))
        self.assertGreaterEqual(len(index["apps"]), 1)
        for app in index["apps"]:
            self.assertRegex(app["slug"], SLUG_RE)
            self.assertTrue(app["package_url"].startswith("https://"), "Store packages must use HTTPS")
            self.assertRegex(app["sha256"], SHA256_RE)

    def test_repo_hygiene(self) -> None:
        ignored_dirs = {".git", "dist", "target", "__pycache__", ".venv", "venv"}
        for path in ROOT.rglob("*"):
            if any(part in ignored_dirs for part in path.parts):
                continue
            if path.is_file():
                self.assertNotIn(
                    path.suffix.lower(),
                    FORBIDDEN_EXTS,
                    f"Forbidden file type in repo: {path.relative_to(ROOT)}",
                )
                self.assertNotIn(
                    path.name.lower(),
                    FORBIDDEN_NAMES,
                    f"Forbidden file name in repo: {path.relative_to(ROOT)}",
                )


if __name__ == "__main__":
    unittest.main()

