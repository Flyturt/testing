# Reverse Engineering Checklist (Ghidra)

This file tracks **functional targets** to locate in `game_scarlett_master.exe` (Xbox Series build running under VODKA).
Do **not** commit binary dumps, Ghidra databases (`.gpr`, `.rep/`, `.gzf`), or copyrighted code/asset chunks.

For reference, PS5 (`PPSA38500` v01.002.001) offsets from FruitBasket are listed **only as behavioral clues** — they are NOT valid on Windows/Xbox.

## Target Hook Sites

| ID | Purpose | PS5 Clue (do not use!) | Xbox Series RVA | Signature (bytes) | Status |
| --- | --- | --- | --- | --- | --- |
| `LOAD` | Intercepts UI file loads (`phone_launcher`, `homescreen_main`, `app_tile`, `app_sandbox_main`) | `0x209de30` | `0x09df920` | `41 56 56 57 53 48 81 ec 38 01 00 00` | **VERIFIED live** (`app_tile` 3902 B, `homescreen_main` 27806 B, `phone_launcher` 19678 B; caller `+0x222154f`) |
| `EV` | `CELLPHONE` script event handler (captures grid focus & button presses) | `0x33ae110` | `0x1b96760` | `41 57 41 56 41 55 41 54 56 57 55 53 48 81 ec 78` | **VERIFIED live** (captures `ch=0xc44a10d7` `CELLPHONE`: focus `0x984750e7`, action `0xb841988c`, `LaunchFocusedApp=0xe15de0a1`, `exit=0x728e4b44`) |
| `WK` | Binding walker / `RawText` binding handler | `0x25ca33c` | `0x22b8680` | `56 b8 70 18 00 00 e8 b5 ea 38 03 48 29 c4 81 3a` | Found in Ghidra (`RawText` setter `+0x0b84d20` **VERIFIED live**!) |
| `NT` | Script-thread notify / binding-changed dispatcher | `0x71604f0` | `0x0787a70` | `56 57 55 53 48 83 ec 38 80 b9 10 2b 08 00 01 75` | **VERIFIED live** (`mgr=0x7ff83d3984f0`, fires on UI model property changes) |
| `PP` | `PLAYER_PED_ID` native handler (optional, post-`v0.1` native calls with phone closed) | `0x707c1d0` | _TBD_ | _TBD_ | Optional |

## Verified Helper Functions (`game_scarlett_master.exe`, base `0x140000000`)

| Name | RVA | Entry Signature | Notes |
| --- | --- | --- | --- |
| `fiDeviceMemory::MakeMemoryFileName` | `0x14e7eb0` | `41 57 41 56 56 57 55 53 48 83 ec 38` | Formats `"memory:$%p,%d,%d:%s"` (24 callers) |
| `fiDeviceMemory::MakeMemoryFileNameHash` | `0x1ca18e0` | _TBD_ | Formats `"memory:$%p,%d,%d:%08x"` (7 callers) |
| `rbfWriter::WriteHeader` | `0x4065a10` | _TBD_ | Writes `"RBF0"` + `0xfffb` + `1` (string at RVA `0x6789640`) |
| `game_alloc` (RAGE allocator) | `0x4d9c140` | `48 89 c8 48 89 d1` | Known from VODKA `larp-hle::native_actions` (`1.0.2.1` / `b99f876b`) |
| `joaat_cs` (case-sensitive JOAAT) | `0x4fc2280` | `0f b6 01 84 c0` | Verified live (`seed=0x0`); used by `parManager` RBF parser (`+0x40635af`) on `SCRN_*`, `GRD_*`, `TXT_*`, `UiHomeScreenApp`, `cellphone_*` |
| `joaat_ci` (case-insensitive JOAAT) | `0x4fc21f0` | _TBD_ | Called via 5-byte thunk `+0x115aa0` (54 callers, incl. RBF parser `+0x4063555`) |

## Probe Notes (Eliminated Dead Ends)
- A temporary read-only `joaat_cs` probe confirmed **50/50** unique hits came solely from the RBF parser (`+0x40635b4`) during screen loading.
- Binding member names (`_homeScreenDynamicAppList`, `_widgetHeaderRawText`, `_widgetSubheaderRawText`, `_cellphoneAppId`) and `CELLPHONE` do **not** pass through `joaat_cs` at runtime — they are resolved via precomputed `u32` hashes or `joaat_ci`, not dynamic string hashing.
- Static byte searches for those four member hashes returned zero matches in the executable. Raw ASCII searches for `"cellphone"`, `"HomeScreen"`, `"INPUT_CELLPHONE"`, `"CELLPHONE_"`, and `"PHONE_LAUNCHER"` also return zero matches in the stripped build (only 6,313 strings are defined in Ghidra).
- `FUN_14006e5d0` (`+0x006e5d0`) and `FUN_1406affb0` (`+0x06affb0`) are generic `atBinaryMap<u32, ...>` lookup helpers with many unrelated callers. Their `0xc44a10d7` (`joaat("cellphone")`) callers (`FUN_1423bf890` with `"INPUT_FEED_INTERACT_HOLD"`, and `FUN_143d3c3a0` HUD update) test `cellphone` as a gameplay/UI context flag, **not** the `CELLPHONE` script event handler (`EV`).

## Verified UI Loader Cluster (`LOAD` Caller & `parManager`)
| Name | RVA | Notes |
| --- | --- | --- |
| `LOAD` caller (UI asset loader) | `0x2221460` | Calls `LOAD` (`+0x09df920`) at `+0x222154a`, then caches entry via `+0x0465ad0` |
| UI cache insert / erase | `0x0465ad0` / `0x07b6330` | Protects global cache map `DAT_147528c58` (`+0x7528c58`, `0xa0`-byte slots) |
| `parManager` tree-to-obj bridge | `0x09dfd80` | Called via `+0x0465c20`; reads singleton `DAT_14abcd240` (`+0xabcd240`) |
| `parStructure` hash lookup | `0x4e95f70` | Maps type hash → `parStructure*` inside `parManager` |
| `LOAD` `out_obj` vtable | `0x659e650` | Referenced by `+0x40653d0` and `+0x0c88520`; verified live in `PAR_PROBE` (`+0x9dfd80`) |
| `parStructure` subclass vtable | `0x65a1960` | Verified live in `PAR_PROBE`; shares vfuncs `+0x4064ab0`/`+0x4fc5ca0` (ctor `+0x1737990`) |

> Note (live `PAR_PROBE` test on VODKA): `HomeScreenMain`, `PhoneLauncher`, and `AppTile` did **not** trigger `parManager::TreeToObj` (`+0x09dfd80`) — only the 2 startup metadata loads above did. Phone UI files go exclusively through `LOAD` (`+0x09df920`).

## Runtime Module Discovery (VODKA / `larp`)
- VODKA maps the prepared game executable as a separate Windows DLL named `larp-image-<hash>.dll` via `LoadLibraryExW` at a relocated base (verified live on **`larp-image-b99f876b74d4a77f.dll`**, build `1.0.2.1`, 184,995,840 bytes / 176.4 MB).
- `host/` discovers it via `CreateToolhelp32Snapshot(TH32CS_SNAPMODULE)` on a background thread (because `mods\` DLLs load **before** the game image is mapped).
- Verified live (`v0.02` smoke test on VODKA): **3/3 signatures matched (`OK`)** — `MakeMemoryFileName` (`+0x14e7eb0`), `LOAD` (`+0x09df920`), and `game_alloc` (`+0x04d9c140`).
- Live `LOAD` returns non-null parsed root objects (`out_obj` with shared `vtbl` RVA **`+0x659e650`** — `parTree` / `parStructure` wrapper in the `0x4064ab0`–`0x4065a10` cluster next to `rbfWriter::WriteHeader`).
- Verified live `RBF0` byte-exact roundtrip via Rust `host/src/rbf.rs`:
  - `homescreen_main`: `27806` → `27806` bytes (`top=Some(1)`, `root_kids=1`)
  - `app_tile`: `3902` → `3902` bytes (`top=Some(1)`, `root_kids=1`)
  - `phone_launcher`: `19678` → `19678` bytes (`top=Some(1)`, `root_kids=1`)
- Verified live `v0.02` UI edit on VODKA:
  - **19/19** anchors present across all three phone UI files (`missing=[]` on `HomeScreenMain` [15], `PhoneLauncher` [3], and `AppTile` [1]).
  - Dropping `BindingSet` + `Text` and inserting `RawText("iFruit Store")` on `TXT_AppName` renders cleanly in the native bottom pill (`27806B → 27654B`, `poc_patched=true`; now gated behind `IFRUIT_POC_LABEL=1`).
  - Verified live structural edits (no crash): `HomeScreenMain` (`custom_label_cloned=true`, `27806B → 29202B`) and `PhoneLauncher` (`launcher_link=true`, `19678B → 19780B`, and with cloned `app_custom` flow state `custom_state=true`, `19678B → 20197B`).
  - Flow-tree initializer confirmed via crash trace: `FUN_1458d6930` / `FUN_1458d6ab0` (`+0x58d6930` / `+0x58d6ab0`) walks `PhoneLauncher` states and requires a valid cloned `Item` (with its `type` attribute and `hdr` bytes).
  - Verified live `HomeScreenMain` binding paths match FruitBasket: `UiHomeScreenApp._enableInputs`, `UiHomeScreenApp._enableSelectPrompt`, `BehaviorSet.Behaviors.suggestions.{Enabled,HintVisible}`, `BehaviorSet.Behaviors.select.Enabled`.
  - Verified live `HomeScreenMain` behaviors (`CELLPHONE` script event channel):
    - `select`: `EventChannel=CELLPHONE`, `HashParameter=LaunchFocusedApp`, `HintText=IB_SELECT`, `Message=rage__fwuiInputMessageAccept`
    - `suggestions`: `EventChannel=CELLPHONE`, `HashParameter=LaunchSuggestionsView`, `HintText=HOMESCREEN_REMINDERS_PROMPT`, `Message=rage__fwuiInputMessageMenuOption`
    - Neither the `cs`/`ci` JOAAT hashes of `LaunchFocusedApp`, `LaunchSuggestionsView`, `CELLPHONE` nor `"fwuiInput"` appear in the C++ executable — they live inside compiled script bytecode and pass through the generic UI→script event dispatcher (`EV`).
  - Verified live `PhoneLauncher` `LinkMap` keys: `["custom_app", "exit"]` only — stock app launches (`LaunchFocusedApp`, `LaunchSuggestionsView`) are **not** routed through `PhoneLauncher`'s `LinkMap`.
  - Verified `fwui` flow-tree cluster (from crash trace + Ghidra): `0x58d68b0` (init root), `0x58d6930` (recursive state walk), `0x58d6ab0` (attach parent), `0x402f2a0` (append flow-state transition entry, stride `0xb8`, vtable `+0x658de38`).
  - Verified **`fwuiFlowTree::SetCurrentState`** (`+0x402f120`, signature `56 57 53 48 83 ec 20 89 d6 48 89 cf`): `(FlowTree* rcx, u32 state_or_link_hash edx) -> bool`. Called by `0x402ef60` (init-if-needed wrapper called by `0x402eec0`), `0x402f110` (`SetCurrentState(0)`), and `0x1dbc0f0`. Looks up `edx` via `0x402f1c0` in the `0xb8`-stride entry table (`+0x3c` count, `+0x40` ptr), then calls `0x402d010` to transition.
    - Live `flow_probe.on` confirmed `0xe4df46d5` = `joaat("default")` in every `FlowTree` (`entries=1,2,5,13`), fired on top-level UI flow switches (not per-app `LinkMap` entries like `custom_app` / `app_custom`).
  - Verified **`WK` binding-value evaluator** (`+0x0592930`, `FUN_140592930`, 135 callers): universal `fwui` binding resolver called by `WK_RAWTEXT_HANDLER` (`+0x22b8680`, type `0xb`, buf `0x1800`). Branches by type code to `0x059e0a0`, `0x0592b10` → `0x0592c40`, `0x059d720` (`0xe`), and fallback `0x0593650` → `0x0593f90`. `WK_RAWTEXT_HANDLER` is referenced from binding vtables `0x1461a2de8` and `0x1461a3a38`.
  - Located **`EV` (`+0x1b96760`, `FUN_141b96760`)** via `parStructure` hashes `cs("EventChannel")` (`0x5a2efd38`) and `cs("HashParameter")` (`0x5fad54a0`) at `0x14685ac40`/`0x146866560`:
    - Dispatches `(mgr rcx, u32 channel_hash edx, event_24b* r8)` via a SwissTable of registered script callbacks (`FUN_140b7b6b0`) or ring buffer.
    - 17 callers, including `fwui` behavior dispatchers `+0x233a700` (`FUN_14233a700`) and `+0x22f8eb0` (`FUN_1422f8eb0`), both populating the 24-byte event (`type`, `focused_index`, `HashParameter`, `item_hash`).
  - **VERIFIED LIVE (`diag.on` bundled test on VODKA, zero crashes):**
    - **`EV` (`+0x1b96760`)** fires on `ch=0xc44a10d7` (`CELLPHONE`):
      - `ev_type=0x984750e7`: grid focus change (`idx=0..11`, each tile has its unique app `param` hash).
      - `ev_type=0xb841988c`: button action (`param=0xe15de0a1` = `LaunchFocusedApp`, `param=0x728e4b44` = `exit`).
      - `ev_type=0xda4d50f6`: secondary / submenu action.
    - **`RAWTEXT_SET` (`+0x0b84d20`)** fires live on every phone UI text update (`"Exit"`, `"Select"`, `"Reminders"`, `"Back"`, `"Options"`, `"10:23 am"`–`"10:35 am"`, `"4 Notifications"`).
    - **`NT` (`+0x0787a70`)** fires live on UI model property-change notifications (`mgr=0x7ff83d3984f0`).
  - **VERIFIED LIVE (end-to-end `EV → IPC → RAWTEXT_SET` loop on VODKA, zero crashes):**
    - `host/src/ev_hook.rs` captures `CELLPHONE` events (`focus`, `launch`, `exit`, `menu`) into the bounded IPC `poll_events` queue; out-of-process `examples/ifruit_store/main.py` updates `slot 0`; `RAWTEXT_SET` (`+0x0b84d20`) renders `Local apps: 1/1 [#0]`, `[#1]`, and `[MENU]` live on the native phone UI (including inside sub-apps). `LAST_LABEL_NODE` is cleared on `exit` and on `HomeScreenMain` reload.
  - **VERIFIED LIVE (`diag_chain.on` full phone chain capture, zero crashes):**
    - **`PhoneLauncher` `FlowTree*` confirmed with `entries=13`** (12 stock states + our injected `app_custom` state from `add_custom_app_state`!). `state=0x00000000` = `HomeScreenMain`; sub-app transition uses `SetCurrentState(tree, state_hash)` (e.g. `0xaebd6a85`, returning to `0x00000000` on close).
    - **Button-prompt `ui_node`s identified** (distinct from `TXT_AppName`): `Exit`/`Back`, `Select`/`View`/`Scroll`/`Send`, and `Reminders`/`Options`.
    - **`EV` `0xda4d50f6` unload-burst bug caught:** closing a sub-app emits ~35 `0xda4d50f6` events with `idx=u32::MAX` (`0xffffffff`) and `item=0x00007ffb` — NOT user Menu presses. Filter those out in `ev_hook.rs` and gate media controls strictly to the active custom app screen.
    - **Verified HomeScreen tile hashes (`ev_type=0x984750e7`):** `idx=0: 0xde4c1007`, `idx=1: 0xc703db5f`, `idx=2: 0xdaaf4950`, `idx=3: 0x25584db6`, `idx=4: 0x0c727881`, `idx=7: 0x590c3b27`, `idx=8: 0x6eaf6b7d`, `idx=9: 0x5e18de2b`, `idx=10: 0xc55f9698`, `idx=11: 0xa4feb6f7` (`LaunchFocusedApp=0xe15de0a1`).
  - **VERIFIED LIVE (`PhoneLauncher` `FlowTree` `entries=14` with `to_app_custom=0x13954bfc`!):**
    - `PhoneLauncher`'s top-level `FlowTree` entries (`entry + 0xb0`, stride `0xb8`) are `default` + the 12 `to_app_*` link items (**NOT** nested `app_homescreen_view.Children`):
      - `default=0xe4df46d5`, `to_app_contacts=0x5a77e648`, `to_app_text_messenger=0xaebd6a85`, `to_app_news=0xc2b1577a`, `to_app_social_media=0xea6821b8`, `to_app_payment=0xf7793229`, `to_app_fitness=0x79ec8805`, `to_app_gallery=0x48987a7c`, `to_app_payment_video=0x5328aa21`, `to_app_property_management=0xffc5b7b3`, `to_app_taxi=0x646b1f13`, `to_app_settings=0x735f161c`, `to_app_dating=0xc1b3c5be`.
    - All **13/13** match `joaat_ci(...)` verbatim.
    - Cloning `to_app_settings` → `to_app_custom` pointing to `app_custom` (`phone_edits::add_to_app_custom_entry`) verified live: **`FlowTree=0x1189ccb80 entries=14`**, with **`0x13954bfc`** (`joaat_ci("to_app_custom")`) registered cleanly as entry #14 (zero crashes).
  - **VERIFIED LIVE (Full `PhoneLauncher` → `AppSandboxMain` Custom Screen + HomeScreen `Now Playing` Card & Custom Tiles on VODKA, zero crashes):**
    - `FlowTree::SetCurrentState` (`+0x402f120`) only initializes when `*(u32*)(tree + 0xfc) == 0`; active state transitions while `app_homescreen_view` is open (`fc == 1`) go through `FUN_1440430f0` (`+0x40430f0`) → `FUN_14402ec60` (looks up link key in active state's `LinkMap` at `state + 0x30`/`0x38`) → `FUN_14402e8a0` → `FUN_14402d010`.
    - Exact `RBF0` `LinkMap` grammar required by RAGE (`host/src/phone_edits.rs::flow_link`): `<Item key="to_app_custom"><TargetPath><pathElements><Item>app_custom</Item></pathElements></TargetPath></Item>` with `hdr = [0, 0, 0, 0, 1, 0]` (`u16` count of `0x60` string attributes at `hdr[4..6]`).
    - Exact `app_custom` state structure (`patch_phone_launcher`): `rage__StateResourceLoader` streaming `phone/app_sandbox/screens/app_sandbox_main` (`UIObjectSceneStreamingDependencyResource`) + `phone/app_sandbox/controls/list_item_labeled_button` (`rage__fwuiPrefabStreamingDependencyResource`) with `LinkMap: next -> ["app_sandbox_main"]` and child `StateUIObjectStreamedSceneHost` (`ParentPath = "MV_Phone.PAN_PhoneContainer.VB_PhoneScaler.PAN_PhoneContent.PAN_PhoneHost"`, `exit_app -> ["^", "^"]`).
    - Intercepting `AppSandboxMain` (`SCRN_App_Sandbox_Main`, `3430B`) in `LOAD` (`+0x09df920`) and replacing it with a pure-Rust `RBF0` `UIScreen` (`<Screen><ID>phone_app_sandbox_main</ID></Screen>`, unique root `<Name>SCRN_App_<Slug>_<seq></Name>` to avoid RAGE session binding-cache collisions) renders full-screen interactive apps (`iFruit Store`, `Hello World`) and exits cleanly back to `HomeScreenMain` via `FlowOp("exit_app")`.

### Cached HomeScreen lifecycle (PC)

The live log shows Store toggles and repeated sandbox loads without another HomeScreen load. The Alpha-to-time binding produces `00:00` when a label loses its marker. Preserve media markers across writes so the next binding can reacquire each label after exit. The three reusable tile slots use stable IFRUIT_SLOT markers with 8-11 trailing spaces. Bound captions and Store rows update in place. Home navigation uses directional raycasts and the stock wrap panel leaves its empty last row to the custom tiles. The user confirmed the navigation fix in-game on VODKA. The UI thread checks the anchor again before changing its direct parent with both signature-checked setters. Live testing confirmed tile visibility changes. The tab control produced no volume commands with a direct event channel and hash. The input mapper alone does not establish a tab binding. The card and all three transport buttons now use the same focused script behavior as the working tiles with `IFRUIT_CARD_FOCUS`. Other focus, exit, launch and menu events disarm shoulder handling.

## Verified `fwui` `UIObject` / `UIText` / Input Helpers (Ghidra)

| Function / Offset | RVA / Offset | Signature / Details |
| --- | --- | --- |
| `UIText.RawText` field | `ui_node + 0x190` | `const char*` read/updated by `FUN_140b85050` (`+0x0b85050`, called by `RAWTEXT_SET` `+0x0b84d20`); **verified live** for latching custom `UIText` nodes via trailing-space markers |
| `UIObject.Parent` field | `ui_obj + 0x70` | `UIObject*` walked to root `UIScreen` by `FUN_144f21d00` (`+0x4f21d00`) |
| `UIObject::SetVisible` | `+0x0b844a0` | `56 48 83 ec 20 38 91 54 01 00 00 75 06 48 83 c4` — `(UIObject* rcx, bool visible dl)`, writes `*(u8*)(rcx + 0x154)`, notifies `0xe1a806a2` (`joaat_cs("Visible")`), invalidates layout via `+0x0669ec0` |
| `UIObject::SetEnabled` | `+0x2a301f0` | `56 57 55 53 48 83 ec 58 38 91 53 01 00 00 0f 84` — `(UIObject* rcx, bool enabled dl)`, writes `*(u8*)(rcx + 0x153)`, notifies `0x769b5cd3` (`joaat_cs("Enabled")`) |
| `UIObject::SetAlpha` | `+0x194f690` | Writes `*(u8*)(rcx + 0x157)`, notifies `0xbe14289f` (`joaat_cs("Alpha")`), marks dirty `0x10` via `+0x076c100` |
| `fwui` input → `EV` type mapper | `+0x2a52a70` | Maps input flags in `FUN_1422f8eb0` (`+0x22f8eb0`) to `EV` `ev_type`: `0x984750e7` (focus), `0xda4d50f6` (menu), `0xb841988c` (accept), **`0x29eb385c` (`RB` / `TAB_R1`, bit `0x10`)**, **`0xd4e9057d` (`LB` / `TAB_L1`, bit `0x20`)** |

## Helper Functions & Engine Details to Confirm
- [x] `RawText` setter: `+0x0b84d20` (`56 48 83 ec 20 48 89 ce e8 23 03 00 00 84 c0 74`, `(ui_node rcx, const char* utf8 rdx)` + marks dirty via `+0x0b851e0`)
- [x] `UIObject::SetVisible` (`+0x0b844a0`) & `UIObject::SetEnabled` (`+0x2a301f0`) + `Parent` pointer (`+0x70`)
- [x] `LB` (`0xd4e9057d`) / `RB` (`0x29eb385c`) `CELLPHONE` event types via `uiScreenTabControlBehavior`
- [x] GC write barrier globals (from `EV` `+0x1b96760`): `DAT_14abce178`, `DAT_14abce1e8`, `DAT_14abce1f8`
- [x] Field-changed dispatcher (`+0x0b85100` → `+0x066a890` path builder → `+0x0787a70` thread-safe notify queue with vtable `0x1461af450`)
- [x] `scrThread` lookup (`+0x4f61f30`, `56 48 83 ec 20 85 c9 75 08 31 c0 48 83 c4 20 5e`) & script VM enter (`+0x0066080`, `41 57 41 56 41 54 56 57 53 48 83 ec 28 4c 8d 7c`)
- [ ] Optional post-`v0.1`: script-heap `PhoneApp` model allocator & Windows/Xbox TLS (`gs:[0x58]`) if >6 bound values or native grid list injection (`_homeScreenDynamicAppList`) are needed beyond `LOAD` + `RAWTEXT_SET` + `SetVisible`

## Phone display boundary (2026-12-16)

Read-only batched Ghidra call graph inspection of the local Scarlett image confirms that the initialization path and active UI transition path both reach the state application routine. The active dispatcher calls both link lookup and transition handling. A cached home does not require another UI file load. These edges establish neither current ownership nor a live WK observation. No new game site was patched.

The installed VODKA executable exports only D3D12SDKPath and D3D12SDKVersion. The [v0.7.5 mod loader](https://github.com/skuza-oss/vodka/blob/v0.7.5/apps/larp/src/mods.rs) loads native libraries. The [GPU crate](https://github.com/skuza-oss/vodka/blob/v0.7.5/crates/larp-gpu/src/lib.rs) has no identified mod-facing callback for a confirmed phone target. Do not select one by resolution. A test provider successfully exercised an external command list and two same-sized targets. This does not constitute a live game test.

### Phone target identification

The local Scarlett Ghidra graph traces the Scaleform HAL push through a shared virtual dispatch. Neither that branch nor its immediate callers establish phone ownership or expose the translated Windows command list. No hook or build offset was added. The local VODKA, LarpCity, larp-rr and Frontier executables (including Frontier diagnostics) exported only the two D3D12 SDK symbols. This rules out a direct named phone export on those files. Shared ancestry does not guarantee a common graphics callback.

The [Pocket iOS compositor](https://github.com/FaZeBuns/Pocket-iOS-GTA6/blob/main/src/larp-gpu/phone_overlay.rs) runs inside its graphics layer. The local home photograph maps to a different grid, with green near (308,421) and red near (99,656) after perspective correction. The DLL checks six icon regions across two samples. This profile is specific to the photographed layout. Different themes, rows or lighting can prevent recognition. A visual match alone cannot authorize drawing.

The standalone provider replayed the same local home photograph twice through a test GPU target alongside a separate Store target. Native application transitions and ambiguous pairs were rejected. This replay cannot establish live temporal stability. For offline inspection only, run the test provider from its build directory with previous/current PNG pairs for all candidate resources in the same order. Frontier diagnostic source saves half-size images named `frame-<frame>-<index>-<resource>-512x1024-f29.png`. Pair consecutive frames by resource within one capture, never by index. Check the matching operations log for the last native write and the following sample. Only the diagnostic Frontier binary of the five files inspected contained the target dump switch. A full capture can stall gameplay and write thousands of files. No live capture was available. No diagnostic executable or image is part of the end-user installation.

### Frontier live capture, 2026-12-16

The preceding offline-only assessment was superseded by two local on-demand capture pairs from Frontier v2026.12.09.RC7 (2c32b54), Series X, 3440 × 1440, with a private copy of the save. Frontier held controller input for 61.8 seconds while preparing pipelines. After input resumed, A advanced the gray screen. A brief left-stick movement followed by D-pad Up exposed the stock home. The diagnostic runtime was unmodified. No Store DLL was installed in this runtime.

Frames 5710/5711 and 6391/6392 contained the same phone resource at target indices 0, 117, 427 and 227. Each capture had a single matching 512 × 1024 DXGI format 29 target. Frontier saves a half-resolution RGB preview. The phone icon is in the second column, the camera in the third and the news icon below the camera. The selector checks this layout independently of the earlier widget layout. It rejected the gray-screen baseline. No index, resource address or shader identifier is used as a persistent binding.

Both first-frame logs showed a final indexed draw followed by a transition from RENDER_TARGET to SHADER_RESOURCE for the same texture on the same command list. Both second-frame logs ended without confirming this transition. On-demand logging starts one present early and records multiple lists concurrently. The logs do not establish the consuming draw, the actual host resource state at a future callback, or a safe point to publish a new image. A guest resource identifier is not a Windows COM pointer.

Run `python research/rendering/d3d12/analyze_frontier.py <capture-folder>` with the local test provider built. Its `--replay <previous.png> <current.png>` mode exercises the actual DLL on independent D3D12 test resources from the provider build directory. This passed with the first native pair. It does not install a live callback. Keep captures, scripts containing paths and saves in ignored local test output.

### Enhanced barrier replay

The local Frontier exp4 source archive shows how `larp-gpu/src/barriers.rs` translates the title records. The texture path resolves the host copy and uses its Windows texture. For the captured shader read, `side` changes the layout to GENERIC_READ, includes COPY_SOURCE in access and adds COPY to ALL_SHADING synchronization. This is a source-based prediction for the installed RC7 binary. The capture logs show the title request, not the translated object. The standard loader has no identified callback handing that object and its recording list to the mod.

The DLL can now record a copy before either enhanced transition, restoring the render target for the original barrier. The provider's `--replay` tests the translated form and `--direct` tests the title form. With `IFRUIT_TEST_D3D_DEBUG=1`, the provider checks the D3D12 info queue for warnings and errors. The debug layer caught an invalid switch from legacy initialization in RENDER_TARGET state to enhanced barriers in the test. Enhanced fixtures now use CreateCommittedResource3 with a render-target layout. Both captured pairs, a direct shader-read run and the legacy run passed validation. No live game write has been verified.

### Native Frontier home verification

In an isolated copy of Frontier v2026.12.09.RC7 with the player ZIP extracted into its root, all six host signatures matched. The native home edit and launcher edit succeeded. A live media focus event and captured frames 5880/5881 and 7108/7109 confirm that the sunset artwork and the Store tile appear on the phone without opening a separate app. This path uses the existing native UI loader. No D3D12 provider was installed. The two captures verified the compact ten-icon grid shifted down by the media widget. The selector now checks the same grid profile and vertical alignment in both frames.

With the final test ZIP, frames 5881/5882 showed media focus. D-pad navigation reached the Store tile in 6605/6606. After Back and Up, 7188/7189 showed media focus again with a different title texture identifier. Reacquire the target on every open. Never carry the previous binding across closes. All three pairs passed independent D3D12 replay with the debug layer enabled. This verifies the native edit in game and the external renderer in replay separately.

For diagnostic runs, wait for the pipeline log to report that input is available before interpreting controller actions. Startup varied by tens of seconds. The HDR display surface in one run was not saved by Frontier's 8-bit screenshot path. SDR was used in the test copy for full-frame evidence. The player archive contains no diagnostic settings.

The Frontier home background spans ten grid rows and three columns. The original widget and native app list occupy the central column at rows two and four. On Frontier exp4, art immediately after the background was not visible. The first child of the widget container renders behind the app grid but above the clock and weather. Keep the top status strip clear and balance the vertical margins against the art height so the widget row does not grow. The temporary layout measurement was removed.

On 2026-12-17, Frontier exp4 SDR captures confirmed a 108-unit top inset leaves the clock and weather visible. The standalone selector matched consecutive home frames at media focus and Store focus. An incoming call interrupted the reopen check. This verifies native layout and offline recognition only. It does not establish a live GPU callback.

A second run with no third-party apps captured the empty Store, the home screen with Store focus restored after Back, and the reopened phone with media focus. A second Store activation was not confirmed. Multiple app slots still need live coverage.

### Enhanced capture and automatic binding, 2026-12-17

**Standard Frontier follow-up.** The unmodified exp4 release executable loaded the opt-in preview. The first Up input did not yield a media-focus event while the character held a drink. The later Up input did. Frames 1194, 1223 and 1252 show Neon on the handset. Frame 1281 shows native home again before the session ended. The host logged 76 copies. This confirms live presentation on the release executable but does not establish stable coverage. The earlier negative release run below was inconclusive. The launcher process can outlive a monitoring loop or leave the game running. Use an OS-enforced lifetime for the whole test process tree.

**Live follow-up.** Frontier exp4 SDR diagnostics displayed the external Neon home in presented frame 6290 and Music in 6674 after the A input. The original interface was still visible on intervening frames. Four independent upload lanes recorded 406 copies at 411 eligible transitions during a later run. The monitored command lists used the same dispatch at submission. These counts do not account for every presented frame. The temporary per-list instrumentation was removed. The standard release executable loaded the adapter but did not confirm home ownership during its run. Keep this experimental path out of the default build. Always impose an independent wall-clock limit when capturing.

The standalone D3D12 provider replayed Frontier frames 5829/5830 and 6519/6520 on two same-sized GPU resources. The DLL recorded the native readbacks before the original transition, matched reordered candidates after fence completion and rendered Home and Music on the unique target. Invalid generations, skipped frames, replacement targets, reused buffers and outstanding submissions were rejected. The D3D12 debug layer reported no errors. The test process supplies the command lists, native ownership and queue signals. The stock launcher does not call these exports in this test.

Ghidra cross-references for HAL::PushRenderTarget led to shared Scaleform code. The live renderer shader name led to a data reference. Neither provided a phone-specific Windows graphics callback. The [ReShade D3D12 wrapper](https://github.com/crosire/reshade/blob/main/source/d3d12/d3d12_command_list.cpp) calls the original enhanced Barrier before notifying addons. Passing that notification to the pre-transition ABI would use the wrong layout.

## Safety Rules
1. Every hook installed by `host/` MUST verify the displaced byte signature before patching.
2. Record the exact target build identifier (version / PE timestamp / hash) alongside verified RVAs.
3. On mismatch, log one clear diagnostic line and leave the game untouched.


### Frontier phone ownership and native links

The captured PhoneLauncher link map includes `to_app_text_messenger`, `to_app_contacts`, `to_app_camera` and `to_app_calls`. These correspond to renderer handoff codes 1 through 4. Code 0 yields without a destination. The live preview returns control for manual selection. The existing request_flow_state helper only changes local tracking and does not dispatch a game flow. LaunchFocusedApp acts on native focus, which may differ from the Neon selection. Do not synthesize that action for a requested app.

Media focus plus three completed matching home pairs remains the verified entry path; the low-level selector still compares two images per pair. A tile focus may lead directly into a native flow. An app exit alone cannot establish home ownership. Verify first opening, rapid reopen, return from a native app, interrupted calls and mission takeover in the same live run. Compare consecutive presented images with the recording counters before attributing any remaining alternation to the renderer.
