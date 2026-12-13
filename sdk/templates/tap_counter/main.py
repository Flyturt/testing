"""iFruit Store v0.1 client. Python 3.10+, standard library only."""
import json
import socket
import sys
import time
from pathlib import Path

APP = json.loads(Path(__file__).with_name("manifest.json").read_text(encoding="utf-8"))
ADDRESS = ("127.0.0.1", 9121)


def apply(state, kind):
    if kind == "client_act_0":
        return state + 1
    if kind == "client_act_1":
        return 0
    return state


def render(state):
    return f"Taps: {state}", "Run action adds one. Reset clears the count."


def text(value):
    clean = " ".join(str(value).replace("\x00", "").split())
    return clean.encode("utf-8")[:511].decode("utf-8", errors="ignore") or "-"


def run(address=ADDRESS):
    state = 0
    delay = 0.25
    while True:
        try:
            with socket.create_connection(address, timeout=3) as sock, sock.makefile("rb") as reader:
                token = None

                def request(kind, **fields):
                    msg = {"v": 1, "type": kind, "slug": APP["slug"], **fields}
                    if token:
                        msg["token"] = token
                    raw = json.dumps(msg, ensure_ascii=False, separators=(",", ":"))
                    sock.sendall((raw + "\n").encode("utf-8"))
                    line = reader.readline()
                    if not line:
                        raise ConnectionError("Host disconnected")
                    reply = json.loads(line)
                    if reply.get("type") == "error":
                        if reply.get("code") == "unauthorized":
                            raise SystemExit(0)
                        raise RuntimeError(reply.get("code", "host error"))
                    return reply

                token = request("register", name=APP["name"], version=APP["version"])["token"]
                delay = 0.25
                previous = {}
                try:
                    while True:
                        for slot, value in enumerate(render(state)):
                            value = text(value)
                            if previous.get(slot) != value:
                                request("set_text", slot=slot, value=value)
                                previous[slot] = value
                        for event in request("poll_events")["events"]:
                            state = apply(state, event["kind"])
                        time.sleep(0.2)
                except KeyboardInterrupt:
                    request("bye")
                    return
        except OSError:
            time.sleep(delay)
            delay = min(delay * 2, 5)


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        assert apply(2, "client_act_0") == 3
        assert apply(2, "client_act_1") == 0
        assert apply(2, "focus") == 2
        assert len(render(0)) == 2
        assert len(text("é" * 300).encode("utf-8")) <= 511
        print("Self-test passed")
    else:
        run()
