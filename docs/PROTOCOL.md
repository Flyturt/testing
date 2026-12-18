# Local IPC Protocol (v1, host v0.2.0)

All communication between `ifruit_store.dll` (host) and apps happens on **`127.0.0.1`** only (never bound to `0.0.0.0`).

- **Primary transport (`host/src/ipc.rs`)**: Newline-delimited JSON messages over TCP bound strictly to **`127.0.0.1:9121`** so apps in Python, Node.js, Rust, Go, or C# need zero binary struct packing or external libraries.

## Envelope

Each app request carries `type` and (after registration) `slug` + `token`:

```json
{
  "v": 1,
  "type": "ping",
  "slug": "hello",
  "token": "session-token-from-host"
}
```

## App → Host Messages

| `type` | Fields | Purpose |
| --- | --- | --- |
| `register` | `slug`, `name`, `version` | Start a session for an installed app. Installation controls tile visibility. |
| `set_int` | `slot` (0..6), `value` (int32) | Store an integer (no visible control in v0.1) |
| `set_text` | `slot` (0..9 by default, up to 15 for layout v2), `value` (string, ≤511 bytes) | Update text. Fixed screens display slots 0 and 1. Layouts display their declared fields. |
| `set_page` | `page` (0..15) | Restore the chosen page defaults or store the index on a fixed screen |
| `set_view` | `page` (integer), `texts` (all strings in field order) | Atomically replace the current page and all fields on a layout screen |
| `ping` | — | Keepalive. Regular polling also updates last-seen time. |
| `poll_events` | — | Drain queued live phone events (per-app cursor) captured from `EV` (`focus`, `launch`, `exit`, `menu`, `tile_focus_0..3`, `client_act_0..11`, `store_next`, `store_toggle_0..3`, `app_exit`) |
| `open_custom_screen` | `hash` (optional u32) | Mark/request custom screen state over IPC (diagnostic helper) |
| `close_custom_screen` | — | Clear custom screen open flag over IPC |
| `list_apps` | — | Query currently registered apps (`{"type":"apps","apps":[...]}`) |
| `list_local_apps` | — | Query all local apps under `mods\ifruit\apps\` with `enabled` and `running` state |
| `set_enabled` | `slug`, `enabled` (bool) | Toggle an installed app through `settings/<slug>.txt`. New apps require Store approval (install_required). Three home slots are available (home_screen_full). |
| `launch_app` | `slug` | Launch an enabled local app out-of-process (respects `RestartGuard` + Windows `KILL_ON_JOB_CLOSE` Job Object) |
| `stop_app` | `slug` | Stop a running managed app process and remove its IPC registration |
| `reload` | — | Live-rescan `mods\ifruit\apps\` and `store.txt` without restarting the game |
| `bye` | — | Graceful shutdown (host removes registration) |

## Host → App Messages

| `type` | Fields | Purpose |
| --- | --- | --- |
| `ack` | `token`, `caps`, `shown`, `layout` (registration only) | Registration / keepalive confirmation |
| `events` | `custom_screen_open` (bool), `app_open` (bool), `events` (array of `{kind, index, param, item, page}`) | Response to `poll_events` with unread `CELLPHONE` events since this app's last poll |
| `error` | `code` (`unauthorized`, `invalid_slug`, etc.) | Error reply. **Important:** if a running client receives `"code":"unauthorized"`, a newer instance took over its `slug` and the old client MUST exit immediately. |

On a fixed screen only the selected app receives `client_act_0` (Run action) and `client_act_1` (Reset). The host records the recipient before queuing each action. Other phone events and `custom_screen_open` are shared observations. Only the last 64 events are retained. Picture uploads are unsupported.

### Optional layout extension

The host reads `apps/<slug>/layout.json`. See [field ordering and limits](DEVKIT.md#native-layouts). Original v0.1 hosts omit layout, app_open and event.page. A missing or false layout flag means a fixed screen. Protocol version remains 1.

When layout is true, the first page is 0. Each selectable target in reading order maps to client_act_0 through client_act_5 on layout v1 or client_act_11 on layout v2. Parse the entire numeric suffix. Layout v2 adds switch, range and quad rows with at most 16 fields and 12 actions. Only declared fields can be updated. Layout version and IPC version are independent. The host captures the target and current UI page when queuing each action. Use app_open for the polling client's screen. Ignore unrelated events and stale pages. Send set_view to change displayed state together or set_text for a single field. The host keeps only the current values. Returning via set_page reloads defaults. Keep edited pages client-side. Updates return ack on acceptance. For a layout action, the host briefly waits for the selected app to stage its reply before flushing the live UI, then applies the latest accepted view; updates that arrive after that bounded window wait for the next UI refresh. On invalid_page, invalid_field_count, invalid_slot, invalid_text, invalid_percentage, invalid_toggle or layout_required the previous view stays intact.

Layout v3 (v0.2.1 preview) supports 2–16 independent pages. Supply the first page's row list in `rows`, a shared `theme` without button overrides, and one `screens` entry for each array in `pages`. Each entry contains `rows` (v2 row types), `buttons` (zero-based style overrides for the authored controls), and `auto` (boolean). With `auto` enabled, the host renders Next page as action 0 and authored actions start at 1. The client handles navigation via set_view. Each page has up to 16 fields and 12 actions including navigation. The host validates values against the target page. The 64 KiB file limit still applies.

## Limits
- Up to **8 active apps** simultaneously (initially; expandable after grid testing).
- Text values max **511 bytes** UTF-8.
- Never swap a UI file in place at runtime; drive all live updates through the phone binding models.

## Trust boundary

Use the host on a trusted PC. Loopback restricts network reach. Session tokens correlate updates to a registration and do not authenticate Windows users. Local processes can register an app name and issue management commands. Do not send API keys or personal configuration to the phone. Remove an app manually with the game closed after backing up its data.
