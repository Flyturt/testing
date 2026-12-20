"""Police Jammer, an iFruit Store app. Python 3.10+, standard library only.

This app is the phone screen. The game logic (delaying police dispatch and
taking payment) lives in ifruit_police_jammer.luau, a VISE script. The app
reads that script's status from its VISE storage file and sends it commands
through VISE's menu command mailbox. See README.md.
"""
import json
import os
import re
import socket
import sys
import tempfile
import time
from pathlib import Path

APP_DIR = Path(__file__).resolve().parent
APP = json.loads((APP_DIR / "manifest.json").read_text(encoding="utf-8"))
ADDRESS = ("127.0.0.1", 9121)

MENU_ID = "ifruit_police_jammer"
STATUS_FILE = "ifruit_police_jammer.json"
SCRIPT_FILE = "ifruit_police_jammer.luau"
CONFIRM_WINDOW = 5.0
ONLINE_WINDOW = 8.0
MESSAGE_SECONDS = 5.0
RESEND_SECONDS = 1.0
GIVE_UP_SECONDS = 4.0
FIND_SECONDS = 5.0
NUMBER = (int, float)
REQUIRED = {"beat": NUMBER, "level": NUMBER, "levels": NUMBER, "min_s": NUMBER, "max_s": NUMBER,
            "cost": NUMBER, "calls": NUMBER, "seconds": NUMBER, "enabled": (bool,)}


def load_config(path=None):
    """Read config.json. Accepts a Notepad BOM and Windows paths with single backslashes."""
    path = Path(path) if path else APP_DIR / "config.json"
    try:
        raw = path.read_text(encoding="utf-8-sig")
    except (OSError, ValueError):
        return {}
    for candidate in (raw, re.sub(r"\\+", r"\\\\", raw)):
        try:
            cfg = json.loads(candidate)
        except ValueError:
            continue
        # C:\temp is valid JSON but means a tab, so control characters mean "try again".
        if isinstance(cfg, dict) and not any(
                isinstance(v, str) and re.search(r"[\x00-\x1f]", v) for v in cfg.values()):
            return cfg
    return {}


def vodka_runner_dir():
    """Folder of the runner chosen in the VODKA launcher, if it saved one."""
    path = Path(os.environ.get("APPDATA") or ".") / "app.skuza.vodka" / "launcher-config.json"
    try:
        exe = json.loads(path.read_text(encoding="utf-8-sig"))["paths"]["larpExe"]
        return Path(exe).parent if exe else None
    except (OSError, ValueError, KeyError, TypeError):
        return None


def find_scripts_dir(cfg, app_dir=APP_DIR):
    """Returns (folder, hint). The folder is None when the script is not installed anywhere known."""
    value = os.environ.get("VISE_SCRIPTS_DIR") or cfg.get("vise_scripts_dir")
    if isinstance(value, str) and value:
        folder = Path(value)
        if (folder / SCRIPT_FILE).is_file():
            return folder, ""
    # This app sits in <launcher>/mods/ifruit/apps/police_jammer, VISE in <launcher>/scripts.
    bases = [*list(Path(app_dir).parents)[:5], vodka_runner_dir()]
    for base in bases:
        if base is None:
            continue
        for folder in (base / "scripts", base / "bin" / "scripts"):
            if (folder / SCRIPT_FILE).is_file():
                return folder, ""
    return None, "Script not found in scripts"


def mailbox_dir(cfg):
    value = cfg.get("vise_mailbox_dir")
    if isinstance(value, str) and value:
        return Path(value)
    if os.name == "nt":
        return Path(os.environ.get("LOCALAPPDATA", "")) / "VISE"
    return Path(os.environ.get("TMPDIR", "/tmp")) / "VISE"


def find_status(doc, depth=0):
    """Find the script's "status" table anywhere near the top of its storage file."""
    if not isinstance(doc, dict) or depth > 3:
        return None
    candidate = doc.get("status")
    if isinstance(candidate, dict) and all(
            isinstance(candidate.get(k), t) for k, t in REQUIRED.items()):
        return candidate
    for value in doc.values():
        found = find_status(value, depth + 1)
        if found is not None:
            return found
    return None


def read_status(folder):
    """Returns (status, age in seconds of the file), or (None, 0)."""
    if folder is None:
        return None, 0.0
    path = Path(folder) / ".data" / STATUS_FILE
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
        age = max(0.0, time.time() - path.stat().st_mtime)
    except (OSError, ValueError):
        return None, 0.0
    return find_status(doc), age


def new_link():
    return {"status": None, "beat_at": -1e9, "message": "", "message_at": -1e9,
            "message_id": None, "armed_until": -1e9, "seq": 0, "pending": None}


def show(link, message, now):
    link["message"], link["message_at"] = message, now


def observe(link, status, now, age=0.0):
    """Fold a freshly read status (or None) into the link."""
    if status is None:
        return
    previous = link["status"]
    link["status"] = status
    if previous is None:
        # The file outlives the game, so its age says whether the script is running.
        link["beat_at"] = now - age
    elif status["beat"] != previous["beat"]:
        link["beat_at"] = now
    pending = link["pending"]
    if pending and status.get("ack") == pending["seq"]:
        link["pending"] = None
    message_id, message = status.get("message_id"), status.get("message")
    if message_id != link["message_id"]:
        if previous is not None and isinstance(message, str) and message:
            show(link, message, now)
        link["message_id"] = message_id


def online(link, now):
    return link["status"] is not None and now - link["beat_at"] <= ONLINE_WINDOW


def money(value):
    return f"${int(value):,}"


def duration(seconds):
    seconds = int(round(seconds))
    if seconds < 60:
        return f"{seconds} s"
    if seconds < 3600:
        return f"{seconds // 60}m {seconds % 60:02d}s"
    return f"{seconds // 3600}h {seconds % 3600 // 60:02d}m"


def text(value):
    clean = " ".join(str(value).replace("\x00", "").split())
    return clean.encode("utf-8")[:511].decode("utf-8", errors="ignore") or "-"


def handle(link, kind, page, now):
    """Handle one layout action. Returns (command, page). command is None or an item id."""
    if kind == "client_act_2":
        link["armed_until"] = -1e9
        return None, 1 - page
    # One command at a time: VISE's mailbox holds only the latest one.
    if not online(link, now) or link["pending"] or "ack" not in link["status"]:
        return None, page
    status = link["status"]
    if kind == "client_act_0":
        return "off" if status["enabled"] else "on", page
    if kind == "client_act_1":
        if status.get("ready") is False:
            return None, page
        if page == 1 and status.get("offer"):
            return "move", page
        if int(status["level"]) >= int(status["levels"]):
            return None, page
        if now >= link["armed_until"]:
            link["armed_until"] = now + CONFIRM_WINDOW
            return None, page
        link["armed_until"] = -1e9
        return "upgrade", page
    return None, page


def render(link, page, now, hint=""):
    status = link["status"]
    title = "Police Jammer" if page == 0 else "Jammer stats"
    delay = level = calls = last = "-"
    toggle = "Unknown"
    if now - link["message_at"] <= MESSAGE_SECONDS:
        title = link["message"]
    if not online(link, now):
        upgrade = hint or "Waiting for VISE script"
    else:
        delay = f"{int(status['min_s'])}-{int(status['max_s'])} s"
        level = f"{int(status['level'])} of {int(status['levels'])}"
        toggle = "On" if status["enabled"] else "Off"
        calls, last = str(int(status["calls"])), duration(status["seconds"])
        if "ack" not in status:
            upgrade = "Update the VISE script"
        elif link["pending"]:
            upgrade = "Sending"
        elif status.get("ready") is False:
            upgrade = "Waiting for your save"
        elif page == 1 and status.get("offer"):
            upgrade = f"Use old level {int(status['offer'])} on this save"
        elif int(status["level"]) >= int(status["levels"]):
            upgrade = "Jammer fully upgraded"
        elif now < link["armed_until"]:
            upgrade = f"Press again: pay Cal {money(status['cost'])}"
        else:
            upgrade = f"Upgrade: pay Cal {money(status['cost'])}"
    if page == 0:
        return [title, "Jam delay", delay, "Level", level, "Jammer", toggle, upgrade, "Show stats", "Refresh"]
    return [title, "Calls jammed", calls, "Last jam", last, "Jammer", toggle, upgrade, "Back", "Refresh"]


def write_command(folder, item, seq):
    """Write one command into VISE's menu command mailbox (atomic replace)."""
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    payload = {"session": "ifruit_police_jammer_app", "seq": seq, "menu_id": MENU_ID,
               "item_id": item, "type": "action", "value": None}
    fd, tmp = tempfile.mkstemp(dir=folder, prefix="custom_menu_cmd", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle_:
            json.dump(payload, handle_, separators=(",", ":"))
        os.replace(tmp, folder / "custom_menu_cmd.json")
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)


def next_seq(link):
    link["seq"] = max(link["seq"] + 1, int(time.time() * 10))
    return link["seq"]


def queue_command(link, item, now):
    link["pending"] = {"item": item, "seq": next_seq(link), "since": now, "sent": -1e9}


def pump(link, mailbox, now):
    """Send the waiting command, resend it under the same number, or give up on it.

    The script runs each number once, so a resend can never pay twice.
    """
    pending = link["pending"]
    if not pending:
        return
    try:
        if now - pending["since"] >= GIVE_UP_SECONDS:
            link["pending"] = None
            show(link, "No reply from VISE", now)
            # Replace the command so it cannot run, or charge money, later.
            write_command(mailbox, "cancel", next_seq(link))
        elif now - pending["sent"] >= RESEND_SECONDS:
            write_command(mailbox, pending["item"], pending["seq"])
            pending["sent"] = now
    except OSError:
        pass  # VISE may hold the file for a moment; the next pass tries again


def run(address=ADDRESS, config=None):
    cfg = load_config() if config is None else config
    folder, hint = find_scripts_dir(cfg)
    mailbox = mailbox_dir(cfg)
    link = new_link()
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

                ack = request("register", name=APP["name"], version=APP["version"])
                token = ack["token"]
                delay = 0.25
                if not ack.get("layout"):
                    request("set_text", slot=0, value="Layout unavailable")
                    request("set_text", slot=1, value="Update the iFruit host")
                    return
                page = 0
                shown = None
                last_read = last_find = -1e9
                try:
                    while True:
                        now = time.monotonic()
                        if folder is None and now - last_find >= FIND_SECONDS:
                            last_find = now
                            cfg = load_config() if config is None else config
                            folder, hint = find_scripts_dir(cfg)
                            mailbox = mailbox_dir(cfg)
                        if link["pending"] or now - last_read >= 1.0:
                            last_read = now
                            status, age = read_status(folder)
                            observe(link, status, now, age)
                        batch = request("poll_events")
                        for event in batch["events"]:
                            if not batch["app_open"] or event.get("page") != page:
                                continue
                            command, page = handle(link, event["kind"], page, now)
                            if command:
                                queue_command(link, command, now)
                            shown = None
                        pump(link, mailbox, now)
                        view = (page, render(link, page, now, hint))
                        if view != shown:
                            request("set_view", page=page, texts=[text(v) for v in view[1]])
                            shown = view
                        time.sleep(0.2)
                except KeyboardInterrupt:
                    request("bye")
                    return
        except (OSError, ValueError):
            time.sleep(delay)
            delay = min(delay * 2, 5)


def self_test():
    link = new_link()
    status = {"beat": 1, "level": 1, "levels": 6, "enabled": True, "min_s": 5, "max_s": 15,
              "cost": 5000, "calls": 0, "seconds": 0, "ack": -1, "message": "old", "message_id": 3}
    assert render(link, 0, 0.0)[7] == "Waiting for VISE script"
    # A file left behind by an earlier session is not a running script.
    observe(link, status, 100.0, age=3600.0)
    assert not online(link, 100.0)
    observe(link, dict(status, beat=2), 101.0)
    view = render(link, 0, 101.0)
    assert online(link, 101.0) and view[0] == "Police Jammer" and view[2] == "5-15 s"
    fields = json.loads((APP_DIR / "layout.json").read_text(encoding="utf-8"))["pages"]
    assert all(len(render(link, p, 101.0)) == len(fields[p]) for p in (0, 1))
    # Paying takes two presses, and a third does nothing while the first pay is in flight.
    assert handle(link, "client_act_1", 0, 101.0) == (None, 0)
    assert render(link, 0, 101.0)[7] == "Press again: pay Cal $5,000"
    assert handle(link, "client_act_1", 0, 102.0) == ("upgrade", 0)
    with tempfile.TemporaryDirectory() as box:
        mail = Path(box) / "custom_menu_cmd.json"
        queue_command(link, "upgrade", 102.0)
        pump(link, box, 102.0)
        first = json.loads(mail.read_text())
        assert first["item_id"] == "upgrade" and handle(link, "client_act_1", 0, 102.5) == (None, 0)
        pump(link, box, 103.5)
        assert json.loads(mail.read_text())["seq"] == first["seq"]
        pump(link, box, 107.0)
        assert json.loads(mail.read_text())["item_id"] == "cancel" and not link["pending"]
        # A reply clears the command and shows its message, even the same text twice.
        for n in (4, 5):
            queue_command(link, "off", 108.0 + n)
            observe(link, dict(status, beat=n, ack=link["seq"], message="Jammer off", message_id=n), 108.0 + n)
            assert not link["pending"] and render(link, 0, 108.0 + n)[0] == "Jammer off"
            assert link["message_at"] == 108.0 + n
        config = Path(box) / "config.json"
        for raw in (r'{"vise_scripts_dir": "C:\temp\new\scripts"}', r'{"vise_scripts_dir": "C:\\temp\\new\\scripts"}',
                    r'{"vise_scripts_dir": "C:\Games\new\scripts"}'.replace("Games", "temp")):
            config.write_text(raw, encoding="utf-8-sig")
            assert load_config(config)["vise_scripts_dir"] == r"C:\temp\new\scripts", raw
        root = Path(box) / "vodka"
        app = root / "mods" / "ifruit" / "apps" / "police_jammer"
        app.mkdir(parents=True)
        (root / "scripts").mkdir()
        (root / "scripts" / SCRIPT_FILE).write_text("")
        assert find_scripts_dir({}, app)[0] == root / "scripts"
    assert handle(link, "client_act_2", 0, 113.0) == (None, 1)
    observe(link, dict(status, beat=6, offer=3), 113.0)
    assert render(link, 1, 113.0)[7] == "Use old level 3 on this save"
    assert render(link, 0, 113.0)[7].startswith("Upgrade")
    assert handle(link, "client_act_1", 1, 113.0) == ("move", 1)
    observe(link, dict(status, beat=7, ready=False), 113.0)
    assert render(link, 0, 113.0)[7] == "Waiting for your save"
    assert handle(link, "client_act_1", 0, 113.0) == (None, 0)
    assert not online(link, 113.0 + ONLINE_WINDOW + 1)
    assert len(text("\u00e9" * 300).encode("utf-8")) <= 511
    print("Self-test passed")


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        self_test()
    else:
        run()
