# Changelog

All notable changes to this project are documented here.
Versioning uses alpha builds (`v0.01`, `v0.02`, ...) leading up to the first stable release **`v0.1`**.

## Unreleased (after v0.2.1 preview)

- Support independent native page layouts and automatic navigation in layout v3.
- Add layout v3 validation and Layout Studio preview support. Add `sdk/tools/migrate_layout.py` to convert existing multi-page v1/v2 layouts without changing labels, row order, theme or action numbering. Single-page and fixed-screen apps remain supported on their current format.

- Draw a native Home Assistant tile for ha_companion and use minus and plus on temperature steppers.
- Keep the Home Assistant icon with its app when other tiles are enabled or disabled (verified in-game).
- Add native Vice Bay Neon homescreen backdrop, aligned custom app dock, and fixed home-screen raycast and media-card navigation (verified in-game).

## v0.2.0 — 2026-12-13 (pre-release)

- Add experimental layout v2 with switch, range and four-column rows, up to 16 fields and 12 actions. Keep v1 limits unchanged. Add Control Lab and an offline search preview.

- Add optional native layouts, per-app visibility and atomic page updates. Keep the v0.1 fixed screen as a fallback.
- Include an offline layout preview, package validation and a Windows Home Panel demo. Show the runtime category in the Store.

## [0.1] — 2026-12-13

### Local Store and phone integration
- Install the built-in Store and Now Playing widget by copying one DLL to the launcher's mods folder. The first run creates the app folders, settings and a quick-start guide.
- Open iFruit Store to install trusted local apps, disable them without losing data, or enable them again. Up to three extra apps can appear on the home screen.
- **Upgrading from v0.02** — Existing app folders start inactive. Select Install in the Store or set the corresponding file in `settings` to `on`. The Store and Now Playing no longer need separate app folders.
- Run apps in separate processes with local IPC. Stop managed apps when disabled or when the host closes.
- Control playback and adjust the current player's volume with LB and RB while the media widget is selected. Keep media labels and app visibility in sync across phone sessions.
- Align custom icons with the stock grid, show the focus ring on selection and keep vertical navigation in the same column.
- Use English throughout the UI, examples and generated instructions.

### Developer kit
- Generate a standalone Python app, run its self-test, validate the package and build a ZIP with a SHA-256 digest. The app guide includes the complete client and manifest.
- Route Run action and Reset to the selected app so background apps do not respond to another app's buttons.

This build installs apps from local folders. HTTPS installation and updates remain on the roadmap.

## [0.02] — First Live In-Game UI Edit (VODKA)

### Verified Live
- Live `LOAD` hook (`+0x09df920`) intercepts `PhoneLauncher`, `HomeScreenMain`, and `AppTile` in-game on VODKA.
- 11/11 FruitBasket `homescreen_main` edit anchors match on Xbox Series / VODKA (`missing=[]`).
- First visible native phone UI modification confirmed in-game: replaced `TXT_AppName` binding/text with `"iFruit Store"` (`poc_patched=true`, rendered in the native bottom pill without crashing).
- Added native structural RBF0 editors (`host/src/phone_edits.rs`): idempotent `custom_app` link insertion in `PhoneLauncher` and hidden `GRD_CustomAppName` label cloning in `HomeScreenMain`.
- Added **`examples/now_playing/`** universal media controller (Windows SMTC — Spotify, Tidal, YouTube Music, VLC) with graceful fallback when `winsdk` is absent.
- Added **`sdk/tools/package_app.py`** (`.zip` packager + SHA-256 `index.json` generator that strips `config.json`/logs/secrets).
- Added **`examples/home_assistant/`** (simplified Home Assistant dashboard using local `config.json`) and **`examples/ifruit_store/`** (local apps + `store.txt` client).
- Added **`docs/INSTALL.md`** (standard `mods\` install, advanced game-folder install, `IFRUIT_DATA_DIR`, and `IFRUIT_POC_LABEL=1`).
- Wired out-of-process `autostart` spawning (`CREATE_NO_WINDOW`, passes `IFRUIT_DATA_DIR`) in `host/src/supervisor.rs` + `host/src/lib.rs`, and added `list_apps` to `host/src/ipc.rs`.
- Wired `mods\ifruit\store.txt` HTTPS repository loading & logging into host startup (`host/src/lib.rs`).
- Verified live out-of-process IPC → native iFruit UI rendering on VODKA: `examples/ifruit_store/main.py` queries `list_local_apps` and sends `"Local apps: 1/1"` over `127.0.0.1:9121`, rendered in the native bottom pill (`poc_label.on`).
- Fixed `add_custom_app_state` crash (`+0x58d6ab0` / `FUN_1458d6930` flow-tree init) by cloning `app_homescreen_view` instead of constructing a bare `Item`; verified live with `custom_state=true` (`19678B → 20197B`) and zero crash (`custom_state.on`).

## [0.01] — Alpha Setup

### Added
- Initial repository structure, `.gitignore`, `.gitattributes`, and `AGENTS.md` guardrails.
- Core documentation: `ARCHITECTURE.md`, `ROADMAP.md`, `PROTOCOL.md`, `REVERSE_ENGINEERING.md`, `DEVKIT.md`, and `RELEASING.md`.
- Manifest schema (`sdk/manifest_schema.json`), example `store/` formats, and `examples/hello/` app template.
- Game-free scaffold test suite (`tests/test_scaffold.py`) and `scripts/check.ps1`.
- `host/` Rust `cdylib` skeleton (`ifruit_store.dll`) with portable data-dir resolution, append-only file logging, and read-only byte-signature verification.
- Initial Ghidra findings for `game_scarlett_master.exe`: verified `fiDeviceMemory::MakeMemoryFileName` (`0x14e7eb0`), `MakeMemoryFileNameHash` (`0x1ca18e0`), `rbfWriter::WriteHeader` (`0x4065a10`), and `LOAD` (`0x09df920`).
- Pure-Rust `RBF0` parser/serializer (`host/src/rbf.rs`) verified byte-exact on `homescreen_main`, `app_tile`, and `phone_launcher`.
- Pure-Rust `FBE1` UI edit-program interpreter (`host/src/ui_edit.rs`).
- Localhost JSON/TCP IPC server (`host/src/ipc.rs`, `127.0.0.1:9121`) + stdlib-only `examples/hello/main.py` client and E2E test.
- App `manifest.json` validator (`host/src/manifest.rs`), local app & HTTPS-only `store.txt` / `index.json` parser (`host/src/store.rs`), out-of-process launch planner/crash guard (`host/src/supervisor.rs`), and CLI validator (`sdk/tools/validate_app.py`).
- Python `sdk/ifruit_kit/` toolkit (pure-Python `RBF0` reader/writer + declarative `AppLayout` builder & limit validator) with unit tests.

