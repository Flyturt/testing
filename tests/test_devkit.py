"""Exercise the standalone guide, generator and TCP client without a game."""
import hashlib
import json
from pathlib import Path
import re
import socket
import subprocess
import sys
import tempfile
import unittest
import textwrap
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "sdk/tools"
TEMPLATE = ROOT / "sdk/templates/tap_counter"


class TestDevkit(unittest.TestCase):
    def tool(self, *args, ok=True):
        result = subprocess.run(
            [sys.executable, *args], capture_output=True, text=True, timeout=15
        )
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        return result.stdout

    def test_guide_matches_runnable_template(self):
        guide = (ROOT / "docs/DEVKIT.md").read_text(encoding="utf-8")
        for lang, name in (("json", "manifest.json"), ("python", "main.py")):
            block = re.search(r"```" + lang + r"\n(.*?)\n```", guide, re.S)
            self.assertIsNotNone(block)
            self.assertEqual(block[1], (TEMPLATE / name).read_text(encoding="utf-8").rstrip())
        self.tool(TEMPLATE / "main.py", "--self-test")
        self.tool(TOOLS / "validate_app.py", TEMPLATE)

    def test_layout_examples_and_invalid_packages(self):
        guide = (ROOT / "docs/DEVKIT.md").read_text(encoding="utf-8")
        preview = (ROOT / "sdk/preview.html").read_text(encoding="utf-8")
        demo = json.loads((ROOT / "sdk/templates/home_panel/layout.json").read_text(encoding="utf-8"))
        self.assertEqual(json.loads(re.search(r'<script id="sample".*?>(.*?)</script>', preview)[1]), demo)
        examples = [json.loads(block) for block in re.findall(r"~~~json\n(.*?)\n~~~", guide, re.S)]
        self.assertTrue(any(layout["rows"] == ["heading", "metric", "trio", "stepper", "button"]
                            and len(layout["pages"]) == 3 for layout in examples))
        snippet = re.search(r"~~~python\n(.*?)\n~~~", guide, re.S)[1]
        compile("def run():\n" + textwrap.indent(snippet, "    "), "guide", "exec")
        with tempfile.TemporaryDirectory() as work:
            app = Path(work) / "panel_test"
            self.tool(TOOLS / "create_app.py", app.name, "Panel", "--output", work)
            path = app / "layout.json"
            for layout in (*examples, demo):
                path.write_text(json.dumps(layout), encoding="utf-8")
                self.tool(TOOLS / "validate_app.py", app)
            for theme in [
                None, {"background": "#123456"}, {"radius": 49}, {"gap": True},
                {"buttons": {"6": {}}}, {"buttons": {"0": {"header": "blue"}}},
                {"buttons": {"01": {"radius": 0}}}, {"unknown": "red"},
            ]:
                path.write_text(json.dumps(dict(demo, theme=theme)), encoding="utf-8")
                self.tool(TOOLS / "validate_app.py", app, ok=False)
            for rows, fields in [
                (["toggle"], ["Lamp", "invalid"]),
                (["slider"], ["Level", "101"]),
                (["button"], ["IFRUIT_ROW_0"]),
                (["stepper"], []),
                (["trio", "trio", "button"], ["a"] * 7),
                (["text"], ["No action"]),
            ]:
                path.write_text(json.dumps(dict(version=1, rows=rows, pages=[fields])), encoding="utf-8")
                self.tool(TOOLS / "validate_app.py", app, ok=False)

    def test_extended_controls_and_validation(self):
        app = ROOT / "sdk/templates/control_lab"
        preview = (ROOT / "sdk/preview.html").read_text(encoding="utf-8")
        layout = json.loads((app / "layout.json").read_text(encoding="utf-8"))
        self.assertEqual(json.loads(re.search(r'<script id="controlSample".*?>(.*?)</script>', preview)[1]), layout)
        self.tool(app / "main.py", "--self-test")
        self.tool(TOOLS / "validate_app.py", app)
        with tempfile.TemporaryDirectory() as work:
            path = Path(work) / app.name
            path.mkdir()
            for name in ("main.py", "manifest.json"):
                (path / name).write_bytes((app / name).read_bytes())
            for rows, page, ok in [
                (["quad"] * 3 + ["text"] * 4, ["A"] * 16, True),
                (["quad"] * 3 + ["text"] * 5, ["A"] * 17, False),
                (["quad"] * 3 + ["button"], ["A"] * 13, False),
                (["range"], ["Volume", "101"], False),
                (["switch"], ["Lamp", "Maybe"], False),
            ]:
                data = dict(version=2, rows=rows, pages=[page])
                (path / "layout.json").write_text(json.dumps(data), encoding="utf-8")
                self.tool(TOOLS / "validate_app.py", path, ok=ok)
            for kind, values in [("switch", ["Lamp", "On"]), ("range", ["Volume", "50"]), ("quad", ["A"]*4)]:
                data = dict(version=1, rows=[kind], pages=[values])
                (path / "layout.json").write_text(json.dumps(data), encoding="utf-8")
                self.tool(TOOLS / "validate_app.py", path, ok=False)

    def test_tile_caption_and_reserved_icon(self):
        with tempfile.TemporaryDirectory() as work:
            app = Path(work) / "room_control"
            self.tool(TOOLS / "create_app.py", app.name, "Room Control", "--output", work)
            output = self.tool(TOOLS / "validate_app.py", app)
            self.assertIn('"Room Control" (host-assigned icon)', output)
            self.assertNotIn("Warning:", output)
            path = app / "manifest.json"
            data = json.loads(path.read_text(encoding="utf-8"))
            data.update(name="Room Controller Pro", icon="icon.png")
            path.write_text(json.dumps(data), encoding="utf-8")
            output = self.tool(TOOLS / "validate_app.py", app)
            self.assertIn('"Room Controlle"', output)
            self.assertIn("first 14 characters", output)
            self.assertIn("ignores manifest.icon", output)

    def test_create_validate_package(self):
        with tempfile.TemporaryDirectory() as work:
            app = Path(work) / "coffee_break"
            create = [TOOLS / "create_app.py", app.name, "Coffee Break", "--output", work]
            self.tool(*create)
            self.tool(*create, ok=False)
            self.tool(TOOLS / "create_app.py", "now_playing", "Reserved", "--output", work, ok=False)
            self.tool(app / "main.py", "--self-test")
            self.tool(TOOLS / "validate_app.py", app)
            for name in ("config.json", ".env.local", "debug.log", "secrets.txt", "credentials.json", "old.zip", "test.pfx"):
                (app / name).write_text("private", encoding="utf-8")
            output = Path(work) / "coffee_break.zip"
            meta = json.loads(self.tool(TOOLS / "package_app.py", app, output))
            self.assertEqual(meta["sha256"], hashlib.sha256(output.read_bytes()).hexdigest())
            with zipfile.ZipFile(output) as package:
                self.assertEqual(set(package.namelist()), {"manifest.json", "main.py"})
                self.assertEqual(json.loads(package.read("manifest.json"))["slug"], app.name)
            manifest = app / "manifest.json"
            bad = dict(json.loads(manifest.read_text(encoding="utf-8")),
                       slug="wrong_folder", version="", permissions=["network", "network"])
            manifest.write_text(json.dumps(bad), encoding="utf-8")
            self.tool(TOOLS / "validate_app.py", app, ok=False)

    def test_client_reconnects_republishes_and_exits_on_token_loss(self):
        with socket.socket() as server:
            server.bind(("127.0.0.1", 0))
            server.listen()
            server.settimeout(8)
            command = f"import main; main.run({server.getsockname()!r})"
            with subprocess.Popen([sys.executable, "-B", "-c", command], cwd=TEMPLATE) as proc:
                try:
                    for attempt in range(2):
                        conn, _ = server.accept()
                        with conn, conn.makefile("rb") as reader:
                            conn.settimeout(5)
                            token = f"session-{attempt}"

                            def exchange(kind, reply):
                                msg = json.loads(reader.readline())
                                self.assertEqual(msg["type"], kind)
                                self.assertEqual(msg["slug"], "tap_counter")
                                if kind != "register":
                                    self.assertEqual(msg["token"], token)
                                conn.sendall((json.dumps(dict(v=1, **reply)) + "\n").encode())
                                return msg

                            ack = {"type": "ack"}
                            exchange("register", dict(ack, token=token))
                            for slot in (0, 1):
                                line = exchange("set_text", ack)
                                self.assertEqual(line["slot"], slot)
                                if slot == 0:
                                    self.assertEqual(line["value"], f"Taps: {attempt}")
                            kind = f"client_act_{attempt}"
                            events = [{"kind": "focus"}, {"kind": kind}]
                            exchange("poll_events", {"type": "events", "events": events})
                            self.assertEqual(exchange("set_text", ack)["value"], f"Taps: {1-attempt}")
                            if attempt:
                                exchange("poll_events", {"type": "error", "code": "unauthorized"})
                    self.assertEqual(proc.wait(timeout=5), 0)
                finally:
                    if proc.poll() is None:
                        proc.kill()
