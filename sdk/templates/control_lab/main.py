"""Offline control lab for layout v2. No device or player is connected."""
import json
import socket
import sys
import time
from pathlib import Path

ROOT = Path(__file__).parent
APP = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
DEFAULTS = json.loads((ROOT / "layout.json").read_text(encoding="utf-8"))["pages"]
KEYS = {f"client_act_{i}": i for i in range(12)}


class Panel:
    def __init__(self):
        self.page = 0
        self.pages = [row.copy() for row in DEFAULTS]

    def apply(self, event):
        key = KEYS.get(event.get("kind"))
        if key is None or event.get("page") != self.page:
            return False
        fields = self.pages[self.page]
        if key in (0, 1):
            slot = 2 + key * 2
            fields[slot] = "Off" if fields[slot] == "On" else "On"
        elif key in (2, 3):
            level = int(fields[6]) + (-10 if key == 2 else 10)
            fields[6] = str(max(0, min(100, level)))
        elif 4 <= key <= 7:
            fields[6] = str((key - 3) * 25)
        elif key in (8, 10):
            self.page = (self.page + (-1 if key == 8 else 1)) % len(self.pages)
        elif key == 9:
            fields[2] = fields[4] = "Off"
        elif key == 11:
            self.pages[self.page] = DEFAULTS[self.page].copy()
        return True


def run(address=("127.0.0.1", 9121)):
    panel = Panel()
    retry = 0.25
    while True:
        try:
            with socket.create_connection(address, timeout=3) as sock, sock.makefile("rb") as reader:
                token = None

                def send(kind, **params):
                    msg = dict(v=1, type=kind, slug=APP["slug"], **params)
                    if token:
                        msg["token"] = token
                    sock.sendall((json.dumps(msg) + "\n").encode())
                    line = reader.readline()
                    if not line:
                        raise ConnectionError("Host closed")
                    reply = json.loads(line)
                    if reply.get("type") == "error":
                        if reply.get("code") == "unauthorized":
                            raise SystemExit(0)
                        raise RuntimeError(reply["code"])
                    return reply

                ack = send("register", name=APP["name"], version=APP["version"])
                token = ack["token"]
                if not ack.get("layout"):
                    send("set_text", slot=0, value="Requires layout v2")
                    send("set_text", slot=1, value="Check host and layout.json")
                    return
                retry = 0.25
                changed = True
                while True:
                    if changed:
                        send("set_view", page=panel.page, texts=panel.pages[panel.page])
                        changed = False
                    batch = send("poll_events")
                    if batch.get("app_open"):
                        for event in batch["events"]:
                            previous = panel.page
                            changed |= panel.apply(event)
                            if panel.page != previous:
                                break
                    time.sleep(0.1)
        except OSError:
            time.sleep(retry)
            retry = min(5, retry * 2)


def self_test():
    panel = Panel()

    def press(key):
        assert panel.apply(dict(kind=f"client_act_{key}", page=panel.page))

    for key in (0, 1):
        press(key)
    assert panel.pages[0][2:5:2] == ["Off", "On"]
    for key in range(4, 8):
        press(key)
        assert int(panel.pages[0][6]) == (key - 3) * 25
    press(3)
    assert panel.pages[0][6] == "100"
    for _ in range(11):
        press(2)
    assert panel.pages[0][6] == "0"
    press(10)
    assert panel.page == 1 and not panel.apply(dict(kind="client_act_0", page=0))
    press(9)
    assert panel.pages[1][2:5:2] == ["Off", "Off"]
    press(11)
    press(8)
    assert panel.page == 0 and panel.pages[0][6] == "0"
    press(11)
    assert panel.pages == DEFAULTS
    print("All twelve control actions passed")


if __name__ == "__main__":
    self_test() if "--self-test" in sys.argv else run()
