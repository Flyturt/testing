"""Minimal out-of-process iFruit Store example app (`hello`).

Connects to the host IPC server on 127.0.0.1:9121 using newline-delimited JSON
(standard library only — zero external dependencies).
"""

from __future__ import annotations

import json
import socket
import time

HOST = "127.0.0.1"
PORT = 9121
SLUG = "hello"
NAME = "Hello World"
VERSION = "0.01"


class HelloAppClient:
    def __init__(self, host: str = HOST, port: int = PORT) -> None:
        self.host = host
        self.port = port
        self.sock: socket.socket | None = None
        self.rfile = None
        self.token: str | None = None
        self.taps = 0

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
        raw = json.dumps(payload, separators=(",", ":")) + "\n"
        self.sock.sendall(raw.encode("utf-8"))
        line = self.rfile.readline()
        if not line:
            raise ConnectionError("Host closed IPC connection")
        return json.loads(line)

    def register(self) -> dict:
        resp = self.send_recv(
            {
                "v": 1,
                "type": "register",
                "slug": SLUG,
                "name": NAME,
                "version": VERSION,
            }
        )
        if resp.get("type") == "ack":
            self.token = resp["token"]
        return resp

    def set_int(self, slot: int, value: int) -> dict:
        return self.send_recv(
            {
                "v": 1,
                "type": "set_int",
                "slug": SLUG,
                "token": self.token,
                "slot": slot,
                "value": value,
            }
        )

    def set_text(self, slot: int, value: str) -> dict:
        return self.send_recv(
            {
                "v": 1,
                "type": "set_text",
                "slug": SLUG,
                "token": self.token,
                "slot": slot,
                "value": value,
            }
        )

    def ping(self) -> dict:
        return self.send_recv(
            {"v": 1, "type": "ping", "slug": SLUG, "token": self.token}
        )

    def bye(self) -> dict:
        return self.send_recv(
            {"v": 1, "type": "bye", "slug": SLUG, "token": self.token}
        )

    def poll_events(self) -> list[dict]:
        resp = self.send_recv(
            {"v": 1, "type": "poll_events", "slug": SLUG, "token": self.token}
        )
        if resp.get("code") == "unauthorized":
            raise SystemExit(0)
        events = resp.get("events", [])
        return events if isinstance(events, list) else []


def main() -> None:
    client = HelloAppClient()
    print(f"Connecting to iFruit Store host at {HOST}:{PORT}...")
    while True:
        try:
            client.connect()
            ack = client.register()
            print(f"Registered: {ack}")
            client.set_text(1, "Taps: 0  |  Select 'Run action'")
            started = time.monotonic()
            last_uptime = -1
            while True:
                for ev in client.poll_events():
                    kind = ev.get("kind", "")
                    if kind == "client_act_0":
                        client.taps += 1
                        client.set_int(0, client.taps)
                        client.set_text(1, f"Taps: {client.taps}")
                    elif kind == "client_act_1":
                        client.taps = 0
                        client.set_int(0, 0)
                        client.set_text(1, "Counter reset")
                uptime = int(time.monotonic() - started)
                if uptime != last_uptime:
                    last_uptime = uptime
                    p = client.set_text(0, f"Hello World active ({uptime}s)")
                    if p.get("code") == "unauthorized":
                        return
                    client.ping()
                time.sleep(0.2)
        except KeyboardInterrupt:
            if client.token:
                try:
                    client.bye()
                except OSError:
                    pass
            break
        except OSError as exc:
            print(f"Host unavailable ({exc}); retrying in 2s...")
            client.close()
            time.sleep(2.0)
        finally:
            client.close()


if __name__ == "__main__":
    main()

