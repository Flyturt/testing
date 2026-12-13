"""Home Assistant — simplified iFruit Store app client (stdlib only).

Reads your local `config.json` (copied from `config.example.json` — never commit
your real token!), fetches entity states over HTTPS, and publishes simplified
lines to the iFruit Store host on 127.0.0.1:9121.
"""

from __future__ import annotations

import json
import pathlib
import socket
import time
import urllib.error
import urllib.request

HOST = "127.0.0.1"
PORT = 9121
SLUG = "home_assistant"
NAME = "Home Assistant"
VERSION = "0.1.0"
APP_DIR = pathlib.Path(__file__).resolve().parent


def load_config(path: pathlib.Path) -> dict:
    if not path.is_file():
        return {}
    return json.loads(path.read_text(encoding="utf-8"))


def fetch_entity_state(base_url: str, token: str, entity_id: str) -> str:
    if not base_url.startswith("https://"):
        return "HTTPS required"
    url = f"{base_url.rstrip('/')}/api/states/{entity_id}"
    req = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=5.0) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            state = data.get("state", "unknown")
            friendly = data.get("attributes", {}).get("friendly_name", entity_id)
            return f"{friendly}: {state}"
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        return f"{entity_id}: err ({exc})"


def build_summary(cfg: dict) -> tuple[str, str]:
    base_url = str(cfg.get("base_url", "")).strip()
    token = str(cfg.get("token", "")).strip()
    entities = cfg.get("entities", [])
    if not base_url or not token or token == "REPLACE_WITH_LONG_LIVED_ACCESS_TOKEN":
        return ("Home Assistant", "Copy config.example.json to config.json")
    if not entities:
        return ("Home Assistant", "No entities configured")
    first = fetch_entity_state(base_url, token, str(entities[0]))
    second = (
        fetch_entity_state(base_url, token, str(entities[1]))
        if len(entities) > 1
        else f"{len(entities)} entity configured"
    )
    return (first, second)


class IpcClient:
    def __init__(self, host: str = HOST, port: int = PORT) -> None:
        self.host = host
        self.port = port
        self.sock: socket.socket | None = None
        self.rfile = None
        self.token: str | None = None

    def connect(self) -> None:
        self.sock = socket.create_connection((self.host, self.port), timeout=5.0)
        self.rfile = self.sock.makefile("r", encoding="utf-8", newline="\n")

    def close(self) -> None:
        if self.rfile is not None:
            self.rfile.close()
            self.rfile = None
        if self.sock is not None:
            self.sock.close()
            self.sock = None

    def send_recv(self, payload: dict) -> dict:
        assert self.sock is not None and self.rfile is not None
        self.sock.sendall((json.dumps(payload, separators=(",", ":")) + "\n").encode("utf-8"))
        line = self.rfile.readline()
        if not line:
            raise ConnectionError("Host closed IPC connection")
        return json.loads(line)

    def register(self) -> dict:
        resp = self.send_recv(
            {"v": 1, "type": "register", "slug": SLUG, "name": NAME, "version": VERSION}
        )
        if resp.get("type") == "ack":
            self.token = resp["token"]
        return resp

    def set_text(self, slot: int, value: str) -> dict:
        safe = value.encode("utf-8")[:511].decode("utf-8", errors="ignore")
        return self.send_recv(
            {"v": 1, "type": "set_text", "slug": SLUG, "token": self.token, "slot": slot, "value": safe}
        )

    def ping(self) -> dict:
        return self.send_recv({"v": 1, "type": "ping", "slug": SLUG, "token": self.token})

    def bye(self) -> dict:
        return self.send_recv({"v": 1, "type": "bye", "slug": SLUG, "token": self.token})


def main() -> None:
    cfg = load_config(APP_DIR / "config.json")
    poll_s = max(2, int(cfg.get("poll_seconds", 5)))
    client = IpcClient()
    while True:
        try:
            client.connect()
            client.register()
            while True:
                line1, line2 = build_summary(cfg)
                client.set_text(0, line1)
                client.set_text(1, line2)
                client.ping()
                time.sleep(poll_s)
        except KeyboardInterrupt:
            if client.token:
                try:
                    client.bye()
                except OSError:
                    pass
            break
        except OSError:
            client.close()
            time.sleep(2.0)
        finally:
            client.close()


if __name__ == "__main__":
    main()

