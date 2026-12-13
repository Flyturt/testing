# Architecture

## Design Goals
1. **Stability first**: Third-party apps must never crash the game process.
2. **Fork-agnostic**: Work as a drop-in `.dll` / `.asi` in `mods\` on VODKA, LarpCity, Darner, and similar `larp` forks.
3. **Developer-friendly**: Apps can be written in any language capable of talking JSON over `127.0.0.1`.
4. **Portable & safe**: Clean separation between binary, user data, local apps, and secrets.

## High-Level Diagram

```text
┌──────────────────────────────────────────────────────────┐
│  VODKA / larp fork (Windows x64)                         │
│                                                          │
│  game_scarlett_master.exe                                │
│    ├── LOAD hook (+0x09df920) ──► RBF0 UI editor &      │
│    │                              screen builder        │
│    ├── EV hook   (+0x1b96760) ◄── CELLPHONE events      │
│    └── RT hook   (+0x0b84d20) ◄──► Live UIText updates  │
│                          ▲                               │
│                          │ in-process (Rust cdylib)      │
│                          ▼                               │
│                  ifruit_store.dll                        │
│                    ├── Signature checker (6/6 verified)  │
│                    ├── Built-in Now Playing SMTC widget  │
│                    ├── Built-in iFruit Store UI          │
│                    ├── App supervisor + Win32 JobObject  │
│                    ├── Store client (local + HTTPS)      │
│                    └── Local IPC server (127.0.0.1:9121) │
└──────────────────────────▲───────────────────────────────┘
                           │ JSON over TCP (127.0.0.1:9121)
            ┌──────────────┴──────────────┐
            ▼                             ▼
   apps/hello/                   apps/home_assistant/
   (separate process,            (separate process,
    kill-on-close JobObject)      reads local config.json)
```

## Components

### 1. Host Mod (`host/` → `ifruit_store.dll`)
- Loaded by VODKA's built-in `mods\` loader (`LoadLibraryW`) before the title starts.
- Advanced option: placed in the game folder via a compatible proxy/ASI loader or `LARP_MODS_DIR`.
- Verifies expected byte signatures at each hook site before writing any detour (Microsoft x64 ABI).
- Uses normal Windows heap/virtual memory (`VirtualAlloc`) — **no** PS5 memory caves or page-table hacks.
- **Built-in `Now Playing` widget (`host/src/media.rs`)**: Runs directly inside the host via a persistent hidden WinRT SMTC bridge (`CREATE_NO_WINDOW`) so media transport (`|<`, `||`/`>`, `>|`) and metadata for TIDAL, Spotify, Chrome/YouTube, and VLC work out-of-the-box on the HomeScreen without cluttering the app grid.
- **Child process lifecycle (`host/src/supervisor.rs`)**: Binds all spawned helper/app processes to a Windows Job Object configured with `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`, guaranteeing zero orphaned background processes when VODKA exits.

The DLL builds the Store in the native phone UI. The host excludes the reserved Store and Now Playing folders from local discovery. An app package cannot opt into startup through its manifest alone. Installing enables the existing local folder and starts its process. Disabling stops it without deleting user files. Opening a tile starts an enabled app when needed.

### 2. Data Directory Layout
Default location is beside the host DLL (`mods\ifruit\`), overridable via environment variable `IFRUIT_DATA_DIR`.

```text
mods/ifruit/
├── README.txt                # First-run instructions
├── store.txt                 # Reserved for HTTPS sources
├── settings/<slug>.txt       # available (default), on, or off
├── logs/
│   ├── host.log
│   └── <slug>.log
└── apps/
    └── <slug>/
        ├── manifest.json     # App metadata, entrypoint, permissions
        ├── icon.png          # Optional metadata, currently unused
        ├── layout.json       # Optional validated native rows and page defaults
        ├── config.json       # Local user settings & API tokens (never in package)
        └── <entrypoint>      # .exe / .py / etc., launched as a child process
```

The SMTC worker embeds `host/src/SessionVolume.cs`. While the widget has focus and VODKA is in the foreground, the host reads shoulder buttons from gamepads already opened by the launcher through SDL3, with XInput as a fallback. The widget shows the shortcuts in its subtitle. LB/RB request a five percentage point change to the single active Core Audio session matching the player on the default multimedia output. Unknown players, missing sessions and ambiguous matches leave audio unchanged. The host keeps these volume events local to prevent older IPC clients from sending system volume keys.

The development host parses optional [layouts](DEVKIT.md#native-layouts) into native controls when creating the screen. The registry tracks the open client and stages complete view updates. Only the UI thread applies live labels. Layout v2 also uses the existing signature-checked panel setters for switch positions and ten level segments. Each panel has its own marker, rechecked before a change. When the setters are unavailable, the host renders toggle and slider rows instead. Native and Store screen labels share the same lifetime. The offline preview runs outside the game.

### 3. Why Out-of-Process Apps?
- A crash or unhandled exception in Spotify, Tidal, or Home Assistant does **not** crash GTA VI.
- No arbitrary third-party `.dll` injection inside the game process.
- Apps can use standard OS APIs (HTTPS, OAuth, WebSockets, Windows SMTC) freely without interfering with game threads or render pipelines.

### 4. Comparison with PS5 FruitBasket
| Area | PS5 FruitBasket | PC iFruit Store |
| --- | --- | --- |
| Injection | ELF payload + kernel/page-table writes | Standard `mods\` `.dll`/`.asi` |
| Hooks ABI | System V AMD64 (`rdi, rsi, rdx, rcx`) | Microsoft x64 (`rcx, rdx, r8, r9` + shadow space) |
| Control block | Fixed `.prx` free page (`0x8073e000`) | Normal heap / structs inside `ifruit_store.dll` |
| App format | PS5 `.elf` sent to port `9021` | `.zip` package with `manifest.json` + local process |
| IPC | UDP `127.0.0.1:9120` binary structs | JSON over WebSocket/TCP on `127.0.0.1` (+ optional UDP `9120` compat) |
| Store sources | `/data/fruitbasket/sources.txt` | `mods\ifruit\store.txt` (HTTPS + SHA-256) |

