# AGENTS.md — iFruit Store (PC / VODKA)

Project-wide instructions for developers and AI coding agents working in this repository.

## Project language

English is the only project language. Write all source code, comments, user interface text, logs, examples, generated files, documentation, tests, and contributor-facing messages in English.

## Project Summary
**iFruit Store** is an open-source, Windows x64 PC counterpart to [hadobedo/FruitBasket](https://github.com/hadobedo/FruitBasket) for the in-game iFruit phone in *Grand Theft Auto VI* running under **VODKA** (and compatible `larp` forks such as LarpCity / Darner).

- **Host mod (`host/`)**: A small native Windows DLL (`.dll` / `.asi`, Rust `cdylib`) loaded via the fork's `mods\` directory (or advanced game-folder install).
- **Apps**: Run as **out-of-process** local clients talking to the host over `127.0.0.1` — never loaded directly into the game process.
- **Devkit (`sdk/`)**: Python UI layout tooling (adapted from FruitBasket's `phonekit`), manifest schema, and app templates.
- **Store**: In-game `iFruit Store` phone app supporting local apps and remote HTTPS repositories listed in `store.txt`.

## Non-Negotiable Rules

### 1. Legal & GitHub Hygiene
**NEVER commit or push:**
- Game files, extracted UI archives (`.rpf`, textures, game bytes, shaders, strings dumps).
- Game executables (`.exe`), memory dumps (`.dmp`), or Ghidra project databases (`.gpr`, `.rep/`, `.gzf`).
- Compiled binaries (`.dll`, `.asi`, `.exe`, `.pdb`, `.zip`) unless uploaded solely as GitHub Release assets.
- Personal configs, API keys, OAuth tokens, Home Assistant tokens, `config.json`, `store.txt`, or log files.
- Scratch files, temporary scripts, or superseded experiments.

Check `git status` and run `scripts/check.ps1` before every commit and release.

### 2. Architecture & Security Guardrails
- **NO arbitrary third-party `.dll` injection.** Remote or local apps from the store MUST run out-of-process and communicate over localhost (`127.0.0.1`).
- **NO hardcoded offsets without byte-signature verification.** Every hook site in `game_scarlett_master.exe` must verify its expected signature before patching. On mismatch, log one clear line and disable cleanly without crashing the game.
- **NO PS5-specific hacks.** Do not port springboard hot-swaps, page-table writes, or fixed `.prx` memory caves from FruitBasket.
- **NO embedded browser (CEF/WebView) inside the game process.** Use the game's native iFruit UI through the host models.
- **Use Microsoft x64 ABI.** Xbox Series / Windows x64 uses `rcx, rdx, r8, r9` + 32-byte shadow space (unlike PS5's System V ABI).
- **Keep host paths portable.** Default to `mods\ifruit\` beside the host DLL, with an optional `IFRUIT_DATA_DIR` override. Never write user data into locations overwritten by launcher updates.
- **Remote repos (`store.txt`)**: Require `https://`, verify SHA-256 digests from `index.json`, and store user secrets only in per-app local `config.json`.

### 3. Code Quality & Release Hygiene
- **Keep the repo clean.** Remove dead code, obsolete prototypes, unused dependencies, and superseded docs **before** tagging any release.
- **Minimum viable changes.** Build the vertical slice first (see `docs/ROADMAP.md`). Do not add speculative abstractions or store polish before the core hook works in-game.
- **Blocker-first freeze.** While any core hook (`EV`, `WK`, `NT`) is unverified live, do NOT add new features to `examples/`, `sdk/`, store UI, or extra docs. Focus strictly on reverse engineering and the minimal vertical slice.
- **No 1-probe-per-launch loops.** Use batched static Ghidra analysis (xrefs, vtables, call graphs) to find multiple candidates before touching the host DLL. When runtime verification is unavoidable, bundle checks behind a single diagnostic flag instead of adding separate `*_probe.rs` modules.
- **Immediate probe cleanup.** Record the finding in `docs/REVERSE_ENGINEERING.md` and remove any temporary probe code in the same step.
- **Hard `v0.1` scope.** `v0.1` covers `LOAD` + `EV` + `WK` + `NT` + 1 working custom tile/screen + IPC + `iFruit Store` + `hello` + `now_playing`. `home_assistant` and extra polish are post-`v0.1`.
- **Versioning**:
  - Alpha builds start at **`v0.01`** (`v0.01`, `v0.02`, `v0.03`, ...).
  - First public stable release target is **`v0.1`**.
  - Update `VERSION` and `CHANGELOG.md` together with every tagged build.
- **Documentation**: When architecture, protocol messages, manifest fields, or reverse-engineered offsets change, update the matching file in `docs/` in the same commit.

## Key Documents
- `docs/ROADMAP.md` — Alpha milestones (`v0.01` → `v0.1` target)
- `docs/ARCHITECTURE.md` — High-level design and directory separation
- `docs/PROTOCOL.md` — Localhost communication protocol between host and apps
- `docs/REVERSE_ENGINEERING.md` — Target hooks and helpers to locate in Ghidra
- `docs/DEVKIT.md` — App development guide (for humans and agents)
- `docs/RELEASING.md` — Cleanup checklist and release process

## Verification Commands
```powershell
.\scripts\check.ps1
```
Run `.\scripts\check.ps1` after every structural, manifest, store, or documentation change.

