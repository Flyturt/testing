# Build an iFruit Store app for Windows | unreleased preview

For a coding assistant, use LLM_CONTEXT.md from the release devkit. It contains the complete starter, the host contract, tests and installation steps. No game files, host source, SDK imports or third-party Python packages are needed to build it.

## Instructions for the agent

1. Choose the player requirements and layout first. Use the fixed starter for v0.1 or the native layouts below for v0.2.0 and v0.2.1. Explain any limits before claiming a feature is supported. Use English for all project content.
2. Pick a unique slug and create a folder with that exact name. Deliver the folder, a tested ZIP, its SHA-256 digest, installation steps and the test results. Keep user data and credentials out of both deliverables.
3. For a Python client, start with the two files below. Replace the sample logic in `apply`, `render`, the initial state and the self-test. Use a timer in `render` for live information. Keep slow work off the IPC loop. Only update slots when their contents change.
4. Test offline first. If you have the running host, also check the in-game steps below. Clearly distinguish what you ran from what still needs verification.

## Choose the player requirements first

Prefer a Windows x64 executable with its dependencies built in. The player copies one host DLL into `mods` and extracts each trusted app to `mods/ifruit/apps/<slug>/`. The Store launches it after installation. No SDK, browser, compiler or separate server is needed for the host. The host builds its JSON parser into the DLL. Existing media features use Windows PowerShell.

- For general distribution, ship a native standalone EXE or a self-contained single-file Windows build. Test the extracted ZIP on a machine without your development tools. Use `runtime: "exe"` and set `entrypoint` to the EXE filename. The packager skips DLLs. A framework-dependent executable may require extra software. State the actual prerequisites in the description and release notes.
- The SDK's Home Panel uses the Windows .NET Framework 4.x runtime including System.Web.Extensions. No NuGet, Python or Node.js installation is needed for this app. The developer builds with the Windows Framework C# compiler using `./sdk/tools/build_home_panel.ps1`. Extract `dist/home_panel.zip` into `mods/ifruit/apps/home_panel/`. The three files are manifest.json, layout.json and HomePanel.exe. The demo uses simulated devices.
- The Python starter below is a reference implementation. A player running it needs Python 3.10+ on PATH. Node apps require Node.js on PATH. The Store shows the runtime category. It cannot detect arbitrary dependencies inside a Windows executable.

## Home screen tile

The host builds the tile for both fixed screens and native layouts. Use the same slug in the app folder, manifest and IPC registration. Pick a distinctive manifest `name` that fits in 14 characters. Longer names are valid up to 47 characters, but the tile shows only the first 14. For example, `ha_companion` with the name `HA Companion` gets the caption **HA Companion**.

Starting with v0.2.1 the host draws a built-in house and circuit tile for the ha_companion slug. Other apps use one of three built-in graphics by slot. A stepper with initial values ending in °C or °F on every page uses minus and plus buttons. The graphic can change when app order changes. Omit the reserved `icon` field. An EXE icon, PNG file or layout theme cannot change this graphic. A client cannot reserve a position. Identify apps by slug, never by graphic or slot.

Test from the extracted package. With a free slot, select **Install**, check the caption and focus ring, launch with A, close with B, then reopen. Check that **Disable** hides the tile and **Enable** restores it. Check two enabled apps together for caption collisions and correct action routing. Report any steps that still need a game session.

## Native layouts

Place optional UTF-8 `layout.json` beside `manifest.json`. Do not add a layout key to the manifest. The host reads it during registration and screen creation. Disable the app and close its screen before editing. Re-enable and reopen it afterward. The original v0.1 DLL only supports the fixed screen. Check `register` → `ack.layout === true` before using layout commands. Missing or invalid layouts fall back to the fixed screen. Look for `[LAYOUT]` in host.log on errors. Report incompatibility in slots 0 and 1 and skip custom actions if the flag is absent or false.

Open `sdk/preview.html` in a browser directly from disk. Select Home Panel or More controls, edit the example or load a layout file, choose a page and click controls to inspect events. Save the JSON beside your manifest. The title is a preview aid. Set the actual title in the manifest. Home Panel simulates state changes even with a custom theme. Saving preserves your original page defaults. Check text fit and focus in the game. The browser only approximates the native renderer.

A complete two-room layout for a new client follows. Save exactly the JSON inside the block.

~~~json
{
  "version": 1,
  "theme": {
    "background": "paper", "header": "white", "title": "ink",
    "surface": "white", "text": "ink", "muted": "slate",
    "accent": "blue", "onAccent": "white", "radius": 14, "gap": 18,
    "buttons": {
      "3": {"fill": "purple", "text": "white", "radius": 48},
      "4": {"fill": "blue", "text": "white", "radius": 10}
    }
  },
  "rows": ["heading", "metric", "toggle", "slider", "pair"],
  "pages": [
    ["Living room", "Temperature", "21 C", "Lamp", "On", "Brightness", "60", "All off", "Bedroom"],
    ["Bedroom", "Temperature", "19 C", "Lamp", "Off", "Brightness", "20", "All off", "Living room"]
  ]
}
~~~

### Styling your app

Open **Appearance** in the offline editor. Choose **Whole app** or an action number. Click a preview button to find its number in the event output. Changes update the JSON immediately. Save the file to keep them. The editor runs locally with no package installation. The game uses native controls and needs no browser or additional UI library.

Only `version`, `rows` and `pages` are required. The optional `theme` needs a host with theme support. Earlier layout builds reject extra keys. Omit it for those builds. A theme applies across pages and does not change action IDs or IPC.

| Property | Effect | Default |
| --- | --- | --- |
| `background`, `header`, `title` | Screen, title bar and title text | night, charcoal, white |
| `surface`, `text`, `muted` | Row fill, labels and secondary text | charcoal, white, mist |
| `accent`, `onAccent` | Headings, highlighted values and primary fill, then primary label | accent, white |
| `radius`, `gap` | Corner radius 0-48 and vertical spacing 0-32 in whole native units | 26, 14 |
| `buttons` | Per-action overrides keyed by zero-based action number, with optional `fill`, `text` and `radius` | Inherit, with round slider keys |

Choose from `night charcoal paper silver white black ink slate mist blue purple red green amber accent secondary`. These names map to game colors. The preview approximates them. Check contrast and focus in the game, especially when using the player's theme colors `accent` and `secondary`. For an action with two labels the second retains the app accent. The game controls focus adornments.

### Rows and actions

For layout versions 1 and 2, all 1–16 pages share the same ordered row types. Each page is a flat array of strings, one per field from top to bottom and left to right. Layout version 1 allows 10 fields and 1–6 actions per screen. Version 2 allows 16 fields and 1–12 actions. Both use manifest schema 1 and IPC v1. Layout v3 preview allows each screen its own rows; see [Independent pages](#independent-pages-layout-v3-preview). Each field must be nonempty after trimming, at most 511 UTF-8 bytes, free of control characters and cannot start with `IFRUIT_`. Keep layout.json within 64 KiB. Use short labels and English text.

| Row | Fields in order | Action count and behavior |
| --- | --- | --- |
| heading | Section title | 0 |
| text | Muted line | 0 |
| metric | Name, value | 0 |
| meter | Name, percentage | 0, percentage readout |
| action | Name, value | 1, selectable detail row |
| toggle | Name, On / Off / Unknown | 1, state pill |
| button | Label | 1 |
| primary | Accent button label | 1 |
| pair | Two labels | 2, horizontal |
| trio | Three labels | 3, horizontal |
| quad (v2) | Four short labels | 4, horizontal |
| switch (v2) | Name, On / Off / Unknown | 1, two-position thumb with text |
| range (v2) | Name, percentage | 2, minus and plus with a segmented bar |
| stepper | Current choice | 2, previous and next |
| slider | Name, percentage | 2, minus and plus with a percentage readout |

Percentages are decimal strings from "0" to "100" without a percent sign. Use Up and Down to move between interactive rows. Left and Right cycle through buttons in the same row. Press A to activate the selected button and B to exit. In the offline preview, focus a button and use the arrow keys and Enter. The PC layout uses separate selectable keys. Direct D-pad adjustment, hold-to-repeat, animated switches, custom images, arbitrary coordinates and embedded dashboards are unsupported. Layout versions 1 and 2 require shared rows across pages; v3 removes that limit. For design background see [FruitBasket PhoneKit](https://github.com/hadobedo/FruitBasket/blob/HEAD/sdk/layout/phonekit/ui.py). Its Python layouts and PS5 bindings cannot be loaded by this host.

Number action targets independently from fields, starting at zero on every page. The client owns state, commands and navigation. In the example the lamp is slot 4 and action 0. Brightness is slot 6 and actions 1 and 2. Actions 3 and 4 turn off the lamp and change rooms. For a live device, update the displayed state after confirmation. Use Unknown for an unavailable toggle. Ignore stale events after switching pages.

To adapt the Python starter, import pathlib and replace the registration and polling loop inside `run` after the nested `request` function with the following code. Keep the existing outer connection retry. Load pages once before the retry loop to preserve local edits across reconnects. Adapt the self-test for the new event mapping.

~~~python
ack = request("register", name=APP["name"], version=APP["version"])
token = ack["token"]
if not ack.get("layout"):
    request("set_text", slot=0, value="Layout unavailable")
    request("set_text", slot=1, value="Check layout.json and update the host")
    return
delay = 0.25
dirty = True
while True:
    if dirty:
        request("set_view", page=page, texts=pages[page])
        dirty = False
    batch = request("poll_events")
    for event in batch["events"]:
        if not batch["app_open"] or event["page"] != page:
            continue
        fields = pages[page]
        kind = event["kind"]
        if kind == "client_act_0":
            fields[4] = "Off" if fields[4] == "On" else "On"
        elif kind in ("client_act_1", "client_act_2"):
            step = 10 if kind == "client_act_2" else -10
            fields[6] = str(max(0, min(100, int(fields[6]) + step)))
        elif kind == "client_act_3":
            fields[4] = "Off"
        elif kind == "client_act_4":
            page = 1 - page
        else:
            continue
        dirty = True
    time.sleep(0.2)
~~~

Initialize with `page = 0` and `pages = json.loads(pathlib.Path(__file__).with_name("layout.json").read_text(encoding="utf-8"))["pages"]`. Include layout.json in the ZIP. Test all action numbers, page boundaries, invalid field values, loss of connection, reconnect and inactive screens.

### Extended controls and grids

Use `"version": 2` in layout.json with the matching development host. Older hosts fall back to a fixed screen. Check the registration reply before sending a view. The extra rows are opt-in. The original Home Panel still uses version 1. Treat the native v2 visuals as experimental until tested in the game.

Open **Controls v2** in Layout Studio or run the Control Lab Python template. The same layout exercises all 12 action IDs. Select minus or plus with Left or Right and confirm with A. The client decides the step size, clamps the value and publishes the new state. A range uses ten segments, rounding nonzero values up to the next segment. The number gives the exact percentage. A switch moves between two positions without animation. Unknown has no thumb. Apps still receive a press for Unknown and must decide whether to ignore it.

| Control Lab row | Field indices | Action IDs |
| --- | --- | --- |
| Heading | 0 | None |
| Two switches | 1–2 and 3–4 | 0 and 1 |
| Brightness or volume | 5–6 | 2 and 3 |
| Four level presets | 7–10 | 4–7 |
| Previous, all off, next | 11–13 | 8–10 |
| Reset | 14 | 11 |

Stack three `quad` rows for a 4-column, 3-row keypad. Two-digit event IDs such as `client_act_11` need the entire suffix. Do not read just the last character. Use short captions and test focus at the edges.

**Track search** in Layout Studio filters eight offline sample titles. The first eight keys enter characters. Space, Del, More and Match insert a space, delete one character, change character group and cycle results. Saving exports only the layout. Implement the query buffer and result selection in your client. For a live catalog, keep authentication and network requests outside the game, and discard results for superseded queries. The host provides no keyboard input or streaming service connection.

### Independent pages (layout v3 preview)

Layout v3 is an unreleased preview and may change. Published hosts continue to support v1 and v2. Use v3 when pages need different row types. The migration tool upgrades a multi-page v1/v2 layout without changing its labels, row order, theme or action numbering:

~~~powershell
python sdk/tools/migrate_layout.py path/to/app
python sdk/tools/migrate_layout.py path/to/app --write
~~~

The first command prints the converted JSON; `--write` atomically replaces layout.json after validation. Every screen gets the old rows, old `theme.buttons` become per-screen `buttons`, and `auto` is false, so existing `client_act_N` handlers still match. Layout v3 requires 2–16 pages. Single-page layouts stay on v1/v2, and fixed screens need no layout.json.

A v3 file has exactly `version`, `rows`, `pages`, `theme` and `screens`. `rows` equals `screens[0].rows`. Each screen has exactly `rows`, `buttons` (an object, possibly empty) and boolean `auto`. The shared theme cannot contain `buttons`; put button overrides in each screen, keyed by authored action index. Screens use the v2 row types with up to 16 fields and 12 actions including navigation.

~~~json
{
  "version": 3,
  "rows": ["switch"],
  "theme": {},
  "pages": [["Lamp", "Off"], ["Level", "50"]],
  "screens": [
    {"rows": ["switch"], "buttons": {}, "auto": true},
    {"rows": ["range"], "buttons": {"0": {"fill": "blue"}}, "auto": false}
  ]
}
~~~

With `"auto": true`, the host adds **Next page** as action 0 and moves the screen's authored actions to 1 and above. Button override keys still count authored actions from 0, not the shifted event number. Handle `client_act_0` and send `set_view` for the next page. Without auto, action numbering is unchanged. Layout Studio validates and previews v3. An older host rejects v3 and falls back to a fixed screen.

### Companion app design

Start with a standalone Windows companion for a local service such as Home Assistant. For an editor inside the service, add an optional integration that exports the same validated rows and pages to the companion and previews them with example values. Keep an explicit mapping from (page, action number) to allowed device operations in private local configuration. Never interpret captions as commands. Keep credentials out of layouts, logs, previews and ZIPs. Run network work outside the IPC loop and refresh only changed data while `app_open` is true. A structural change requires reopening the screen and re-registering. Home Panel is an offline reference, with no live integration.

#### Designing a device controller

This layout is a design example for a new client. It contains sample values only. Copy the JSON into Layout Studio to inspect the controls. A working integration must also implement the action table and supply confirmed device state.

~~~json
{
  "version": 1,
  "rows": ["heading", "metric", "trio", "stepper", "button"],
  "pages": [
    ["Living room", "Brightness", "60%", "Dim", "Off", "Brighter", "Warm white", "Climate"],
    ["Climate", "Room", "20.5 C", "Heat", "Auto", "Off", "Target 21 C", "Player"],
    ["Player", "Status", "Playing", "Prev", "Pause", "Next", "Volume 35%", "Living room"]
  ]
}
~~~

| Page | Action 0 | Action 1 | Action 2 | Actions 3 and 4 | Action 5 |
| --- | --- | --- | --- | --- | --- |
| 0 Light | Dim | Toggle power | Brighten | Previous / next color preset | Show 1 |
| 1 Climate | Heat | Auto | Off | Lower / raise target | Show 2 |
| 2 Player | Previous track | Play / pause | Next track | Lower / raise volume | Show 0 |

Fields 0–2 are the heading, metric label and metric value. Fields 3–5 label the three buttons, field 6 shows the stepper value and field 7 labels navigation. The same six actions have different meanings on each page. For example, after a confirmed power-off on page 0, send `set_view` with the updated metric and change field 4 to **On**. Keep the last nonzero brightness separately if supported. Use one `trio` for three independent targets in a single row. A single target produces only one press event.

- **Checkboxes and radio groups.** Use a `toggle` for each independent choice. For mutually exclusive choices use a `stepper` or a `trio` with a `metric` showing the selected value. The client enforces exclusivity. There are no native checkboxes, radio groups, dropdowns or color pickers.
- **Values.** A `slider` has minus and plus targets. Each activation sends one event. Its value is an integer percentage. Use a `stepper` for decimal temperatures or named presets. A `meter` only displays a percentage.
- **Capabilities.** Check each device's supported operations, modes, units, range and increment. Replace unsupported commands with a clear label and ignore those IDs in the handler. There is no per-button disabled flag. Never treat missing data as a confirmed zero. Prefer a metric or stepper when an unavailable reading needs a text placeholder.
- **Live state.** Derive commands from trusted mappings and current state. Reject stale pages, serialize writes per device and avoid retrying an ambiguous toggle. Re-read state after a service call. Discard delayed results for other pages. Test unavailable devices, minimum and maximum values, rapid presses and reconnects.

## Fixed screens without layout.json

The host renders a native tile, an app title, two text lines, **Run action** and **Reset**. The first 14 characters of the name form the tile caption. Use a short name and keep important information at the start of each line. The Store shows the name, version and Install, Enable or Disable. Three extra apps fit on the home screen and the Store displays four per page.

The host owns navigation, B/Back and icons. A fixed screen uses preset button labels. Use layout.json for custom controls. Artwork uploads and repository downloads are unsupported. The experimental ifruit_kit tools can generate experimental files, but the host does not display those files. Do not patch the game, load a DLL, embed a browser or intercept controller input. Each app runs as a separate local process.

## Create the app

With the SDK available, run this from the repository root in PowerShell. Use Python 3.10 or later. The generator refuses to replace an existing folder.

```powershell
python sdk/tools/create_app.py tap_counter "Tap Counter"
```

With only this document, create `local_apps/tap_counter/` and save the manifest and main.py blocks below as UTF-8 without a BOM. Replace the slug and name in the manifest and use the same slug in paths and commands. The client reads its registration fields from the manifest.

### manifest.json

```json
{
  "schema_version": 1,
  "slug": "tap_counter",
  "name": "Tap Counter",
  "version": "1.0.0",
  "runtime": "python",
  "entrypoint": "main.py",
  "autostart": false,
  "permissions": []
}
```

**Manifest contract**

- Required fields are `schema_version` (integer 1), `slug` (2–23 lowercase ASCII letters, digits or underscores), `name` (1–47 characters), `version` (1–24 characters), `runtime` and `entrypoint`. Use a valid Windows folder name. The built-in slugs `ifruit_store` and `now_playing` are reserved.
- Use `python` for a script launched with `python`, `node` for a script launched with `node`, or `exe` for a standalone Windows executable. The runtime must be available to the launcher. Use a relative entrypoint inside the folder. The host sets the working directory to the app folder and provides `IFRUIT_DATA_DIR` pointing to the host data directory.
- Optional fields are `author` (up to 64 characters), `description` (240), `homepage` (HTTPS), `autostart` (boolean, default false), `permissions` (unique strings from `network`, `media_controls`, `notifications`, `local_config`), `args` (string array) and `icon` (reserved string, ignored by the v0.2.0 host). The v0.1 host ignores `args`. Permissions describe intent and provide no operating system isolation. Omit unknown keys.
- Copying a folder does not authorize startup. Install starts the app. An enabled app with `autostart: true` also starts with the host. Otherwise opening its tile starts it when needed. Closing the screen can leave the process running. Disable stops it. Save important state as it changes, since shutdown can be abrupt.

### main.py

```python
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
```

## IPC contract for any language

Connect to TCP `127.0.0.1:9121`. Send one compact UTF-8 JSON object followed by a newline, then read one complete newline-terminated reply before sending again. Handle partial TCP reads. Send literal UTF-8 characters instead of Unicode escape sequences. Do not expose this protocol over a network.

| Request | Additional fields | Successful result |
| --- | --- | --- |
| `register` | `slug`, `name`, `version` from the manifest | `ack` with a fresh `token` |
| `set_text` | `slot`, string `value` | `ack`. Fixed screens show slots 0 and 1. Layouts show their declared slots. |
| `poll_events` | None | `events` array in order, and a shared `custom_screen_open` boolean plus per-client `app_open` on v0.2.0 |
| `ping` | None | `ack`. Regular polling already refreshes the session. |
| `set_int` | `slot` 0–6 and signed 32-bit `value` | `ack`. Storage only. |
| `set_page` | `page` 0–15 | Restore defaults for a declared page. Storage only on fixed screens. |
| `set_view` | `page`, `texts` | Replace a complete layout page atomically. |
| `bye` | None | `ack`. Ends the registration. |

Every request contains `v: 1`, `type` and `slug`. Include the returned token after registration. Keep it in memory. Up to eight clients can register. Re-registering the same slug replaces the previous session. On `{"type":"error","code":"unauthorized","v":1}`, exit immediately. Retry connection failures with capped backoff and republish both lines after reconnecting. For other errors report the code and fix the request. Common codes include `invalid_slug`, `built_in`, `max_apps_reached`, `invalid_slot`, `text_too_long` and `unknown_type`.

Poll every 200–500 ms. The host retains the last 64 phone events and advances a cursor per app. Each event has `kind`, `index`, `param` and `item`. On the fixed screen handle `client_act_0` for Run action and `client_act_1` for Reset. The host assigns these to the selected app when pressed. Ignore unrelated events. Shared focus, exit and menu events and `custom_screen_open` cannot identify your app. Never use them to trigger an action. Keep text within 511 UTF-8 bytes per slot, trim trailing spaces and avoid control characters.

## Test, package and install

Run these commands from the directory containing `local_apps`. Update the assertions to cover your feature, both actions, unrelated events and invalid or missing input.

```powershell
python local_apps/tap_counter/main.py --self-test
python sdk/tools/validate_app.py local_apps/tap_counter
python sdk/tools/package_app.py local_apps/tap_counter dist/tap_counter.zip
Get-FileHash dist/tap_counter.zip -Algorithm SHA256
```

Without the SDK, use this equivalent packaging step for the two-file example. Validate the manifest against the contract above, then explicitly list only files you intend to distribute.

```powershell
New-Item -ItemType Directory -Force dist | Out-Null
Compress-Archive -LiteralPath local_apps/tap_counter/manifest.json,local_apps/tap_counter/main.py -DestinationPath dist/tap_counter.zip
Get-FileHash dist/tap_counter.zip -Algorithm SHA256
```

Inspect the ZIP. Its root must contain `manifest.json` and the entrypoint. Include required assets and a short setup guide for extra dependencies. For private settings read `config.json` beside the entrypoint, show a useful status when it is missing, and ship only a placeholder `config.example.json`. Exclude logs, tokens, caches and private keys. Keep the output ZIP outside the source folder. The packager prints index metadata. A placeholder URL does not publish an app.

1. With the DLL in the launcher's `mods` folder, start the game once. Extract the ZIP **into** `mods/ifruit/apps/tap_counter/`. With a data override use `<IFRUIT_DATA_DIR>/apps/tap_counter/`. Check for double nesting.
2. Open or reopen iFruit Store. Verify that a fresh app shows **Install** and has no tile yet. Press A to install. If all three slots are occupied, disable another app first.
3. Open the tile. Expect **Taps: 0**. Select Run action twice and expect **Taps: 2**. Select Reset and expect **Taps: 0**. Check a second app stays unchanged.
4. Close and reopen the phone. Disable the app in the Store. Confirm its tile disappears and the folder remains. Enable and reopen it. Test restarting the host and the intended autostart behavior.
5. For a missing tile, check the slug, folder, free slots and `settings/tap_counter.txt` under the data directory. With the game closed, `available` means Store only, `off` means disabled and `on` enables the app. For a disconnected app, check `logs/host.log`, runtime availability and the entrypoint. With the managed copy stopped, run `python local_apps/tap_counter/main.py` in a terminal to see errors. Running two copies with the same slug invalidates the first token.
