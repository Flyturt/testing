"""Game-free end-to-end test for the Hello World IPC client protocol."""

from __future__ import annotations

import importlib.util
import json
import pathlib
import socketserver
import threading
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
HELLO_MAIN = ROOT / "examples" / "hello" / "main.py"


def load_hello_module():
    spec = importlib.util.spec_from_file_location("hello_main", HELLO_MAIN)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class MockHostHandler(socketserver.StreamRequestHandler):
    def handle(self) -> None:
        while True:
            raw = self.rfile.readline()
            if not raw:
                break
            msg = json.loads(raw.decode("utf-8"))
            self.server.received.append(msg)  # type: ignore[attr-defined]
            mtype = msg.get("type")
            if mtype == "register":
                resp = {"v": 1, "type": "ack", "token": "tok_test", "caps": 1, "shown": False}
            elif mtype == "ping":
                resp = {"v": 1, "type": "ack", "token": msg.get("token"), "caps": 1, "shown": False}
            elif mtype == "bye":
                resp = {"v": 1, "type": "ack", "removed": True}
            else:
                resp = {"v": 1, "type": "ack", "ok": True}
            self.wfile.write((json.dumps(resp) + "\n").encode("utf-8"))


class MockHostServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True

    def __init__(self, addr):
        self.received: list[dict] = []
        super().__init__(addr, MockHostHandler)


class TestHelloIpc(unittest.TestCase):
    def test_hello_client_lifecycle(self) -> None:
        hello = load_hello_module()
        with MockHostServer(("127.0.0.1", 0)) as srv:
            port = srv.server_address[1]
            thread = threading.Thread(target=srv.serve_forever, daemon=True)
            thread.start()
            try:
                client = hello.HelloAppClient("127.0.0.1", port)
                client.connect()
                try:
                    ack = client.register()
                    self.assertEqual(ack["type"], "ack")
                    self.assertEqual(client.token, "tok_test")

                    self.assertTrue(client.set_int(0, 7)["ok"])
                    self.assertTrue(client.set_text(1, "Tapped 7 times")["ok"])
                    self.assertEqual(client.ping()["type"], "ack")
                    self.assertTrue(client.bye()["removed"])
                finally:
                    client.close()

                types = [m["type"] for m in srv.received]
                self.assertEqual(types, ["register", "set_int", "set_text", "ping", "bye"])
            finally:
                srv.shutdown()


if __name__ == "__main__":
    unittest.main()

