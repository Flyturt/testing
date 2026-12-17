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
│                    ├── Store client (local apps only)     │
│                    └── Local IPC server (127.0.0.1:9121) │
└──────────────────────────▲───────────────────────────────┘
                           │ JSON over TCP (127.0.0.1:9121)
            ┌──────────────┴──────────────┐
            ▼                             ▼
   apps/hello/                   apps/home_assistant/
   (separate process,            (separate process,
    kill-on-close JobObject)      reads local config.json)
```

## Experimental phone frames

The Windows DLL embeds the first-party prototype and artwork at build time. Normal startup keeps the native UI and never creates a browser process for this experiment. Run `python research/rendering/d3d12/check_dropin.py` after building the release DLL to test a clean one-file installation in a temporary directory. The test sets `IFRUIT_RENDERER_CHECK=1` in its child only. This replaces normal startup for that process, including game hooks, media, app management and the public IPC service.

The check starts installed Edge or Chrome headlessly with a fresh profile. Only the bundled UI runs. A dedicated ephemeral loopback endpoint serves one page and accepts one 512 × 1024 binary frame per input response. It validates the session path, host, origin and size. This is a first-party test transport, not an app API or a security boundary against other processes running as the same user. The host checks pixels on its own Direct3D 12 texture, compares readbacks after GPU completion and closes the isolated browser. No game surface is selected. The test uses simulated input, not a physical gamepad.

The host's Rust picture decoder consumes stable, exclusively owned snapshots. It does not open a global mapping, add IPC commands or change live rendering. The development producer leases three slots and publishes completed frames through a separate queue. Each slot follows the [Pocket-iOS framebuffer layout](https://github.com/FaZeBuns/Pocket-iOS-GTA6/blob/main/src/victory-phone/vphone_ios.rs) with a 64-byte header and tightly packed BGRA8 data. The decoder checks dimensions, length and sequence, then converts to opaque RGBA8. Reset it on producer restart. A future renderer must release each slot after the read and stop sending frames while native screens own the phone.

### Native phone surface provider (experimental)

The opt-in Frontier experiment uses the SDK Barrier and ExecuteCommandLists dispatch fields inside the current process after title signature checks. It requires the D3D12Core implementation and an ordinary mod-loader launch. The launcher files remain unchanged. Set IFRUIT_LIVE_FRONTIER=1 for a test process or build with IFRUIT_BUILD_FRONTIER_PREVIEW=1. A runtime value of 0 disables the experiment. The media focus event arms recognition. Four independent submission fences protect reusable uploads and pre-composite readbacks. Media selection routes to the preview while it owns the display. This is a visual prototype with sample data, incomplete input routing and intermittent native frames.

While Neon owns the media card, release LB or RB to focus the previous or next control. Release both together for Back. The media selection event confirms the focused control. The original volume behavior resumes outside preview ownership. The browser simulator additionally supports directional grid movement. Native directional events still belong to the game and can dismiss Neon.

Repeated media focus keeps the current generation. Other focus, launch, menu and exit events yield to GTA. A stale completion cannot revoke a newer generation. Repeated uploads use a session-local immutable CPU image while the next one is being published. Each upload requires a free fenced lane. Session logs count busy lanes, adapter lock misses and unavailable draws. These count recording opportunities, not presented frames.

Use the x64 C layout `Capture { ID3D12Resource *texture, *buffer; }` and `Batch { uint64_t generation, frame, ticket; const Capture *samples; size_t count; }`. Hold strong references through fence completion and the final bind attempt. Supply every candidate once per native frame, up to 32. Use a distinct readback buffer per sample. Keep each texture paired with the buffer recorded from it. The DLL matches by resource identity, independent of array order. Signal increasing fence values after submission. A reset without submission invalidates that batch. Never reuse its ticket to signify a different submission.

The provider assigns a new nonzero generation on each confirmed home entry. Revoke it on exit, takeover, target recreation or device loss. Only bind the latest two consecutive native frames of the active generation. Never retry a prior pair after closing a session. The caller must guarantee these facts. Fence values alone cannot establish home ownership or prove that a command list executed.

The host DLL exports a Windows x64 interface for a trusted in-process graphics provider. Stock VODKA 0.7.5 has no identified caller for it. No device addresses, handles or rendering commands are exposed to Store apps. The provider must identify the actual phone independently, serialize calls, keep the DLL loaded for the process lifetime and yield immediately on native UI takeover.

| Export | Contract |
| --- | --- |
| `ifruit_phone_capture_v1(barrier, commands, readback)` | Before an eligible enhanced barrier on freshly rendered native home, record a copy into an exclusive READBACK buffer of at least 2 MiB. Always issue the original barrier. Returns 1 for recorded, 0 for busy or bound, -1 for invalid input. |
| `ifruit_phone_bind_v1(generation, fence, previous, current)` | Poll two complete capture batches from the same direct queue. Return a new phone session only for one stable home match. Zero leaves ownership with the native UI. No GPU wait. |
| `ifruit_phone_select_v1(candidates, count, native_home)` | Optional visual corroboration. Supply 1–32 C records of two const byte pointers (previous, current) and a size_t byte count per frame. Use distinct, completed, tightly packed 512 × 1024 RGBA8 native readbacks of the same resource in consecutive frames. With independent native home confirmation (int32 1), returns a one-based size_t index of a unique matching pair. Zero means abstain. Never use the index after a target or ownership change. |
| `ifruit_phone_open_v1(texture)` | Supply a confirmed 512 × 1024 single-sample, single-mip RGBA8 sRGB phone render target. Returns a nonzero 64-bit session or zero if unsupported or busy. |
| `ifruit_phone_input_v1(id, key)` | Keys 0–7 are Up, Down, Left, Right, Select, Back, LB and RB. Returns 1 if queued. |
| `ifruit_phone_draw_v1(id, texture, commands, buffer, state)` | Borrow the same texture, an open direct graphics command list outside a render pass, and a dedicated free upload buffer on the same device. The incoming state must be RENDER_TARGET. The DLL records a copy and restores that state. It never submits this list or waits on the provider GPU. |
| `ifruit_phone_before_barrier_v1(id, barrier, commands, buffer)` | Enhanced-barrier counterpart. Supply a pointer to a live D3D12_TEXTURE_BARRIER for the bound phone and the same list and buffer contract. Call only before the final native transition out of RENDER_TARGET, outside any render pass. Always record the original barrier afterwards for every return value. |
| `ifruit_phone_close_v1(id)` | Revoke the session on phone close, native app, call, mission, device loss or target replacement. A stale ID has no effect. |
| `ifruit_phone_idle_v1()` | Returns 1 when the binding and browser session are no longer active. Retry opening on a later frame while cleanup is pending. |

The provider must use the barrier model already in effect for the texture. Never fall back to the legacy draw on an enhanced target. The enhanced path requires device support, a command list supporting version 7, and an unsplit transition to shader read or Frontier's combined shader and copy read. No game or launcher callback is installed by these exports.

A positive draw result is the image generation recorded. Zero means no copy was recorded. Negative results relinquish the phone. The provider should close the session and handle -1 as exit or fallback, -2 as Messages, -3 as Contacts, -4 as Camera and -5 as Phone. These are requests only. The game must confirm the new screen before the provider may rebind. Keep the texture and at least 2 MiB of upload buffer alive until the provider's submission fence completes. The pointer identities, device and descriptors are checked, but only the caller knows the semantic identity, synchronization and true resource state. The provider test uses an isolated process with `IFRUIT_RENDERER_CHECK=provider` to skip unrelated game startup.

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

The development host parses optional [layouts](DEVKIT.md#native-layouts) into native controls when creating the screen. The registry tracks the open client and stages complete view updates. Only the UI thread applies live labels. Layout v2 also uses the existing signature-checked panel setters for switch positions and ten level segments. Each panel has its own marker, rechecked before a change. When the setters are unavailable, the host renders toggle and slider rows instead. The preview-only layout v3 lets each page choose its own rows; its [migration and contract](DEVKIT.md#independent-pages-layout-v3-preview) are not a released interface. Native and Store screen labels share the same lifetime. The offline preview runs outside the game.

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

