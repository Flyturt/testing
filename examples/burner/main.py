"""Burner, an iFruit Store app. Python 3.10+, standard library only.

This app is the phone screen. The game logic lives in burner.luau, a VISE
script. The app reads that script's status from its VISE storage file and sends
it commands through VISE's menu command mailbox. See README.md.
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

MENU_ID = "burner"
STATUS_FILE = "burner.json"
SCRIPT_FILE = "burner.luau"
ONLINE_WINDOW = 8.0
MESSAGE_SECONDS = 5.0
RESEND_SECONDS = 1.0
GIVE_UP_SECONDS = 4.0
FIND_SECONDS = 5.0
NUMBER = (int, float)
REQUIRED = {"beat": NUMBER, "ack": NUMBER, "level": NUMBER, "heat": NUMBER, "units": NUMBER,
            "mode": (str,), "stock": (list,), "clients": (list,)}
HOME, ORDER, STOCK, CLIENTS, RECORD, DROP, RIVALS = range(7)
PAGES = 7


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
    # This app sits in <launcher>/mods/ifruit/apps/burner, VISE in <launcher>/scripts.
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
            "message_id": None, "seq": 0, "pending": None, "product": 0, "client": 0, "amount": 0, "rival": 0}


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


def text(value):
    clean = " ".join(str(value).replace("\x00", "").split())
    return clean.encode("utf-8")[:511].decode("utf-8", errors="ignore") or "-"


AMOUNTS = ("All", "Half", "10", "5", "1")


def drop_amount(link):
    """Units the chosen amount comes to, of the drug on show."""
    stock = link["status"]["stock"]
    have = int(stock[link["product"] % len(stock)][1])
    choice = AMOUNTS[link["amount"]]
    return min(have, {"All": have, "Half": (have + 1) // 2}.get(choice) if not choice.isdigit() else int(choice))


def handle(link, kind, page, now):
    """Handle one layout action. Returns (command, page). command is None or an item id.

    Actions on every page: 0 main button, 1 and 2 the pair, 3 back, 4 next, 5 refresh
    (Amount on the Drop bag page).
    """
    if kind == "client_act_3":
        return None, (page - 1) % PAGES
    if kind == "client_act_4":
        return None, (page + 1) % PAGES
    if not online(link, now):
        return None, page
    status = link["status"]
    stock, clients = status["stock"], status["clients"]
    # Browsing is local and always works.
    if page == RIVALS:
        size = len(status.get("rivals") or ())
        if size and kind in ("client_act_1", "client_act_2"):
            link["rival"] = (link["rival"] + (1 if kind == "client_act_2" else -1)) % size
        return None, page
    if page in (STOCK, CLIENTS, DROP) and kind in ("client_act_1", "client_act_2"):
        key, size = ("product", len(stock)) if page != CLIENTS else ("client", len(clients))
        link[key] = (link[key] + (1 if kind == "client_act_2" else -1)) % size
        return None, page
    if page == DROP and kind == "client_act_5":
        link["amount"] = (link["amount"] + 1) % len(AMOUNTS)
        return None, page
    # One command at a time: VISE's mailbox holds only the latest one.
    if link["pending"] or not status.get("ready"):
        return None, page
    order = status.get("order")
    if page == HOME:
        return {"client_act_0": "open" if status["mode"] == "closed" else "close",
                "client_act_1": "ditch" if status.get("can_ditch") else "load", "client_act_2": "post"}.get(kind), page
    if page == ORDER and order:
        if kind == "client_act_0":
            return ("route" if order["accepted"] else "accept"), page
        if kind == "client_act_1" and not status.get("meeting"):
            return "decline", page
        return None, page
    if page == STOCK and kind == "client_act_0" and status.get("bag_items"):
        return "load", page
    if page == STOCK and kind == "client_act_0" and status.get("plug"):
        return f"buy:{link['product'] % len(stock) + 1}", page
    if page == CLIENTS and kind == "client_act_0":
        person = clients[link["client"] % len(clients)]
        return (f"call:{int(person[6])}" if len(person) > 6 and person[6] else None), page
    if page == DROP and kind == "client_act_0":
        amount = drop_amount(link)
        return (f"drop:{(link['product'] % len(stock) + 1) * 1000000 + amount}" if amount and "stash" in status else None), page
    if page == RECORD and kind == "client_act_0":
        return "bribe", page
    return None, page


def heat_word(heat):
    return "Cold" if heat < 20 else "Warm" if heat < 45 else "Hot" if heat < 75 else "On fire"


def trust_word(trust):
    return "New" if trust < 25 else "Okay" if trust < 50 else "Regular" if trust < 80 else "Solid"


def render(link, page, now, hint=""):
    """Fields: title, three name and value rows, a text line, main button, pair, Back, Next, Refresh."""
    status = link["status"]
    title = ["Burner", "Orders", "Stock", "Clients", "Record", "Drop bag (beta)", "Rivals"][page]
    if now - link["message_at"] <= MESSAGE_SECONDS:
        title = link["message"]
    tail = ["Back", "Next", "Refresh"]
    if not online(link, now):
        return [title, "Status", "Offline", "Stock", "-", "Heat", "-", hint or "Waiting for VISE script",
                "Waiting", "-", "-", *tail]
    busy = "Sending" if link["pending"] else None if status.get("ready") else "Waiting for your save"
    order = status.get("order") or None
    if page == HOME:
        mode = {"closed": "Closed", "open": "Open", "posted": "Posted up"}.get(status["mode"], "-")
        return [title, "Status", mode, "Street stock", f"{int(status['units'])} units, {money(status['street'])}",
                "Heat", f"{int(status['heat'])}% {heat_word(status['heat'])}",
                f"In your bag: {status['bag_text']}" + (f" ({money(status['bag_value'])})" if status["bag_value"] else ""),
                busy or ("Open for business" if status["mode"] == "closed" else "Close up"),
                "Working" if status.get("loading") else "Ditch bag" if status.get("can_ditch") else "Load bag", "Post up here", *tail]
    if page == ORDER:
        if not order:
            return [title, "Client", "-", "Wants", "-", "Offer", "-",
                    "No texts yet" if status["mode"] == "open" else "Open for business to get texts",
                    busy or "No order", "-", "-", *tail]
        where = f"At {order['place']}, {int(order['left']) // 60}:{int(order['left']) % 60:02d} left"
        return [title, "Client", order["name"], "Wants", order["goods"],
                "Offer", money(order["offer"]), where if order["accepted"] else order["text"],
                busy or ("Set waypoint" if order["accepted"] else "Accept"),
                "Cancel" if order["accepted"] else "Decline", "-", *tail]
    if page == STOCK:
        index = link["product"] % len(status["stock"])
        name, units, price, trend, cost = status["stock"][index]
        mood = {1: "Everybody wants this right now", -1: "Nobody wants this right now"}.get(trend, "Normal demand")
        buy = f"Buy {int(status['plug'])} from plug: {money(cost)}" if status.get("plug") else "Load your bag for more"
        if status.get("bag_items"):
            buy, mood = "Load bag", f"In your bag: {status['bag_text']}"
        return [title, "Product", name, "You have", f"{int(units)} units", "Street price", f"{money(price)} each",
                f"{mood}. {index + 1} of {len(status['stock'])}", busy or buy, "Previous", "Next one", *tail]
    if page == CLIENTS:
        index = link["client"] % len(status["clients"])
        name, trust, burned, deals, likes, known, person, past = status["clients"][index]
        if not person:
            return [title, "Client", "-", "Trust", "-", "Status", "-", "Sell to somebody and they end up here",
                    busy or "Nobody yet", "-", "-", *tail]
        state = "Number is dead" if burned else "Doesn't know you yet" if not known else f"{trust_word(trust)}, {int(deals)} deals"
        return [title, "Client", name, "Trust", "-" if burned or not known else f"{int(trust)}%", "Status", state,
                f"Likes {likes}." + (f" Last time: {past}." if past else "") + f" {index + 1} of {len(status['clients'])}", busy or f"Text {name}",
                "Previous", "Next one", *tail]
    if page == RIVALS:
        rivals = status.get("rivals") or []
        if not rivals:
            return [title, "Rival", "-", "Rank", "-", "Hates you", "-", "Nobody is after you. Yet.", "All quiet", "-", "-", *tail]
        index = link["rival"] % len(rivals)
        name, rank, hate, temper, past, won, lost = rivals[index]
        return [title, "Rival", name, "Rank", f"{int(rank)} of 5", "Hates you", f"{int(hate)}%",
                f"{past}. You {int(lost)}, them {int(won)}. Temper: {temper}. {index + 1} of {len(rivals)}",
                "Watch your back", "Previous", "Next one", *tail]
    if page == DROP:
        index = link["product"] % len(status["stock"])
        name, units = status["stock"][index][:2]
        amount = drop_amount(link)
        choice = AMOUNTS[link["amount"]]
        return [title, "Product", name, "On you", f"{int(units)} units", "Leave here", f"{choice} ({amount})" if not choice.isdigit() else str(amount),
                f"{status['stash']}. {index + 1} of {len(status['stock'])}",
                busy or (f"Drop {amount} {name}" if amount else "None on you"), "Previous", "Next one", "Back", "Next", "Amount"]
    goal = f"{int(status['xp'])} of {int(status['next_xp'])}" if status["next_xp"] else "Top"
    return [title, "Level", f"{int(status['level'])} {status['level_name']}", "Respect", goal,
            "Earned", money(status["earned"]),
            f"{int(status['deals'])} deals, robbed {int(status['robbed'])} times, {int(status['busts'])} busts",
            busy or f"Cool the heat: {money(status['bribe'])}", "-", "-", *tail]


def safe_render(link, page, now, hint=""):
    """A script from another version may send other fields. Say so instead of crashing."""
    try:
        return render(link, page, now, hint)
    except (KeyError, IndexError, TypeError, ValueError):
        return ["Update needed", "Status", "Versions differ", "Stock", "-", "Heat", "-",
                "Restart the game to finish the Burner update", "-", "-", "-", "Back", "Next", "Refresh"]


def write_command(folder, item, seq):
    """Write one command into VISE's menu command mailbox (atomic replace)."""
    folder = Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    payload = {"session": "ifruit_burner_app", "seq": seq, "menu_id": MENU_ID,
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
                            try:
                                command, page = handle(link, event["kind"], page, now)
                            except (KeyError, IndexError, TypeError, ValueError):
                                command = None
                            if command:
                                queue_command(link, command, now)
                            shown = None
                        pump(link, mailbox, now)
                        view = (page, safe_render(link, page, now, hint))
                        # The host shows a new view once and may not redraw until the next
                        # press, so wait for the answer instead of showing "Sending".
                        waiting = link["pending"] and now - link["pending"]["since"] < 1.5
                        if view != shown and not waiting:
                            request("set_view", page=page, texts=[text(v) for v in view[1]])
                            shown = view
                        time.sleep(0.04 if link["pending"] else 0.1)
                except KeyboardInterrupt:
                    request("bye")
                    return
        except (OSError, ValueError, KeyError, RuntimeError):
            time.sleep(delay)
            delay = min(delay * 2, 5)


def sample(**changes):
    return {"beat": 1, "ack": -1, "ready": True, "message": "old", "message_id": 1, "mode": "closed", "heat": 12,
            "units": 10, "street": 500, "bag_value": 725, "bag_items": 2, "bag_text": "Cocaine x1, Ecstasy x1",
            "level": 1, "level_name": "Nobody", "xp": 0, "next_xp": 300, "earned": 0, "deals": 0, "robbed": 0,
            "busts": 0, "bribe": 700, "plug": 5, "meeting": False, "order": False,
            "stash": "1 stashed. Nearest, 40 m: 5 Weed", "stashes": 1,
            "rivals": [['Dre "Switch"', 3, 70, "?", "You beat them", 2, 1], ["Hector", 1, 40, "coward", "Robbed you", 1, 0]],
            "stock": [["Cocaine", 8, 112, 1, 300], ["Ecstasy", 2, 50, 0, 190]],
            "clients": [["Big Roxy", 40, 0, 2, "Weed", 1, 12, "Bought 3 Weed"], ["Marisol", 20, 1, 3, "Ecstasy", 1, 4, "Robbed you"]],
            **changes}


def self_test():
    layout = json.loads((APP_DIR / "layout.json").read_text(encoding="utf-8"))
    link = new_link()
    assert render(link, HOME, 0.0)[2] == "Offline"
    observe(link, sample(), 100.0, age=3600.0)
    assert not online(link, 100.0)
    observe(link, sample(beat=2), 101.0)
    order = {"name": "Dex", "goods": "2 Weed and 1 Ecstasy", "qty": 3, "offer": 60, "text": "Need 2", "place": "Bar",
             "accepted": False, "left": 75}
    assert len(layout["pages"]) == PAGES
    for extra in ({}, {"order": order}, {"order": dict(order, accepted=True)}, {"ready": False}, {"plug": 0}, {"rivals": []}, {"rivals": {}}):
        link["status"] = sample(beat=2, **extra)
        for page in range(PAGES):
            view = render(link, page, 101.0)
            assert len(view) == len(layout["pages"][page]) == 14 and all(text(v).strip() for v in view), view
    link["status"] = sample(beat=2)
    assert "Cocaine x1" in render(link, HOME, 101.0)[7] and "$725" in render(link, HOME, 101.0)[7]
    assert handle(link, "client_act_0", HOME, 101.0) == ("open", HOME)
    assert handle(link, "client_act_1", HOME, 101.0) == ("load", HOME)
    assert handle(link, "client_act_3", HOME, 101.0) == (None, RIVALS)
    link["status"] = sample(beat=2, bag_items=0, can_ditch=True)
    assert render(link, HOME, 101.0)[9] == "Ditch bag"
    assert handle(link, "client_act_1", HOME, 101.0) == ("ditch", HOME)
    link["status"] = sample(beat=2)
    assert handle(link, "client_act_0", ORDER, 101.0) == (None, ORDER)
    assert handle(link, "client_act_2", STOCK, 101.0) == (None, STOCK)
    assert render(link, STOCK, 101.0)[2] == "Ecstasy"
    assert render(link, STOCK, 101.0)[8] == "Load bag"
    assert handle(link, "client_act_0", STOCK, 101.0) == ("load", STOCK)
    link["product"] = 0
    assert handle(link, "client_act_0", DROP, 101.0) == ("drop:1000008", DROP)
    assert render(link, DROP, 101.0)[8] == "Drop 8 Cocaine" and "5 Weed" in render(link, DROP, 101.0)[7]
    assert handle(link, "client_act_5", DROP, 101.0) == (None, DROP) and render(link, DROP, 101.0)[6] == "Half (4)"
    handle(link, "client_act_5", DROP, 101.0)
    assert render(link, DROP, 101.0)[6] == "8"
    handle(link, "client_act_5", DROP, 101.0)
    assert handle(link, "client_act_2", DROP, 101.0) == (None, DROP)
    assert handle(link, "client_act_0", DROP, 101.0) == ("drop:2000002", DROP)
    assert render(link, RIVALS, 101.0)[4] == "3 of 5" and "You 1, them 2" in render(link, RIVALS, 101.0)[7]
    assert handle(link, "client_act_1", RIVALS, 101.0) == (None, RIVALS) and render(link, RIVALS, 101.0)[2] == "Hector"
    assert handle(link, "client_act_0", RIVALS, 101.0) == (None, RIVALS)
    link["product"] = 1
    link["status"] = sample(beat=2, bag_items=0)
    assert handle(link, "client_act_0", STOCK, 101.0) == ("buy:2", STOCK)
    assert handle(link, "client_act_0", CLIENTS, 101.0) == ("call:12", CLIENTS)
    assert "Last time: Bought 3 Weed" in render(link, CLIENTS, 101.0)[7]
    link["status"] = sample(beat=2, bag_items=0, clients=[["Nobody yet", 0, 0, 0, "-", 0, 0, ""]])
    assert handle(link, "client_act_0", CLIENTS, 101.0) == (None, CLIENTS) and render(link, CLIENTS, 101.0)[8] == "Nobody yet"
    link["status"]["order"] = order
    assert handle(link, "client_act_0", ORDER, 101.0) == ("accept", ORDER)
    link["status"]["order"] = {"name": "From another version"}
    assert render(link, HOME, 101.0) and safe_render(link, ORDER, 101.0)[0] == "Update needed"
    link["status"]["order"] = order
    with tempfile.TemporaryDirectory() as box:
        mail = Path(box) / "custom_menu_cmd.json"
        queue_command(link, "buy:2", 102.0)
        pump(link, box, 102.0)
        first = json.loads(mail.read_text())
        assert first["menu_id"] == "burner" and handle(link, "client_act_0", STOCK, 102.5) == (None, STOCK)
        pump(link, box, 103.5)
        assert json.loads(mail.read_text())["seq"] == first["seq"]
        observe(link, sample(beat=3, ack=first["seq"], message="Bought", message_id=2), 104.0)
        assert not link["pending"] and render(link, HOME, 104.0)[0] == "Bought"
        root = Path(box) / "vodka"
        app = root / "mods" / "ifruit" / "apps" / "burner"
        app.mkdir(parents=True)
        (root / "scripts").mkdir()
        (root / "scripts" / SCRIPT_FILE).write_text("")
        assert find_scripts_dir({}, app)[0] == root / "scripts"
    print("Self-test passed")


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        self_test()
    else:
        run()
