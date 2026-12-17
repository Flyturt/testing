# Roadmap

The [changelog](../CHANGELOG.md) records delivered features. The original alpha milestones below describe the plan. Some features shipped in a different order.

## Unreleased changes after v0.2.1

This branch contains unreleased changes after the existing v0.2.1 pre-release and may change. The v0.2.0 downloads are unchanged. See the [changelog](../CHANGELOG.md) for delivered preview work and the [layout v3 guide](DEVKIT.md#independent-pages-layout-v3-preview) for the new app-contract and migration tool. Layout v1 and v2 apps remain supported.

## v0.2.0

The v0.2.0 build added native layouts, an offline preview and the Home Panel demo. The Store installs local apps. HTTPS downloads, digest verification during installation and remote updates remain future work.

## Alpha Milestones

### `v0.01` — Reverse Engineering & Host DLL Skeleton
- **Goal:** `ifruit_store.dll` loads cleanly in VODKA's `mods\` folder, logs build info, checks byte signatures safely, and shuts down cleanly on mismatch.
- Locate and verify the core hook sites in `game_scarlett_master.exe` using Ghidra (see `docs/REVERSE_ENGINEERING.md`):
  - `LOAD` (UI file load)
  - `EV` (`CELLPHONE` script event)
  - `WK` (binding walker / home grid list)
  - `NT` (script notify / model registration)
- Verify Xbox Series phone UI archives match FruitBasket `phonekit` element names (`phone_launcher`, `homescreen_main`, `app_tile`, `app_sandbox_main`).
- Implement `host/` Rust `cdylib` skeleton with logging + signature verification.

### `v0.02` — Minimal Vertical Slice (1 Hardcoded Tile + Event Loop)
- **Goal:** One custom tile appears on the in-game iFruit phone home screen, opens its screen (`app_sandbox_main`), and reacts to A/B/D-pad events.
- Port `edit.c` UI patcher logic (in Rust or small C helper) for `phone_launcher`, `homescreen_main`, `app_tile`.
- Register `PhoneApp` / `PhoneAppUI` / `PhoneNav` models on script thread.
- Update at least one live text and one int value at runtime.

### `v0.03` — Local IPC Server & Out-of-Process `hello` App
- **Goal:** Decouple apps from the host DLL over `127.0.0.1`.
- Implement JSON over WebSocket/TCP local IPC server (see `docs/PROTOCOL.md`).
- Build working `examples/hello/` out-of-process client (button press counter, live uptime text, progress bar).
- Add automated protocol unit tests (no game required).

### `v0.04` — Built-in `iFruit Store` App (Local Apps Only)
- **Goal:** Open **iFruit Store** on the phone, see local apps in `mods\ifruit\apps\`, install/enable/disable/launch/stop them.
- Read `manifest.json` from local app folders and validate against `sdk/manifest_schema.json`.
- Process supervisor inside the host (start on demand or autostart, clean stop, crash limit).
- Support custom app icons via borrowed texture slots (BC7).

### `v0.05` — Remote Repositories (`store.txt`) & First Real App
- **Goal:** Download and install apps from HTTPS repositories listed in `store.txt`, with SHA-256 verification.
- Implement `store.txt` parser and `index.json` fetcher (HTTPS only, SHA-256 required, clear source/hash display).
- Package format: `.zip` containing `manifest.json`, icon, screen layout, and entrypoint.
- Ship first practical app proof-of-concept: **Now Playing (Windows SMTC)** — works out-of-the-box with Spotify, Tidal, YouTube Music, etc.

---

## Original v0.1 targets

The v0.1 build focused on local apps. The original targets included the following items.
- [ ] Single-file drop-in install: `ifruit_store.dll` (works in `mods\` on VODKA and verified compatible forks; documented advanced game-folder setup).
- [ ] Graceful build-check: logs one clear error and disables itself on unsupported game builds without crashing.
- [ ] In-game **iFruit Store** app lists, installs, enables/disables, updates, and removes **local apps** and **HTTPS repo apps** (`store.txt`).
- [ ] At least **2 working example apps** bundled/available: `hello` (template) and **Now Playing** (Windows SMTC for Spotify/Tidal/etc.).
- [ ] Clean **Devkit** (`sdk/`): Python UI builder, manifest validator, `docs/DEVKIT.md`, and `AGENTS.md` ready for community & agent-driven app creation.
- [ ] Check the changed features and complete the [release checklist](RELEASING.md).
- [ ] Zero copyrighted game files, dumps, secrets, or dead prototypes in git history/tree.

## Post-`v0.1` Ideas (Out of Scope for `v0.1`)
- Dedicated **Home Assistant** app (REST/WebSocket client with local `config.json` token).
- Dedicated **Spotify / Tidal** apps (playlists, search, like/save via OAuth).
- Optional built-in Rust crate PR for VODKA / LarpCity launchers (like `larp-ultrawide`).
- Optional FruitBasket UDP `127.0.0.1:9120` compatibility bridge.
- `PP` (`PLAYER_PED_ID`) hook for native calls while the phone is closed.

