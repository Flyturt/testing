# Installation Guide

## Standard Install (Recommended — VODKA & compatible `larp` forks)
1. Put only `ifruit_store.dll` in the launcher's `mods\` folder and start the game. The Store and Now Playing are built in. The first launch creates `mods\ifruit\` with `README.txt`, `apps\`, `settings\`, `logs\` and `store.txt`.
2. Unzip a trusted app into `mods\ifruit\apps\<slug>\`. For example, `apps\hello\manifest.json` and `apps\hello\main.py` belong together. Keep the original folder name. Some apps need Python or Node.js.
3. Open iFruit Store on the phone and choose **Install**. A copied app stays inactive until you approve it, including apps from earlier builds. The Store can show four apps per page. Up to three enabled apps fit on the home screen.
4. Choose **Disable** to stop and hide an app, or **Enable** to bring it back. Both keep your data. With the game closed, you can also edit the last line of `settings\<slug>.txt`. Use `available` for a Store listing, `on` to install and enable, or `off` to disable.

The current Store uses local folders. `store.txt` is reserved for HTTPS sources. See `logs\host.log` for startup errors.

## Test Control Lab with layout v2

Control Lab is an offline test app. It needs Python 3.10 or later on PATH. Its switches and levels affect sample values only.

1. Close the game and back up your existing `ifruit_store.dll` outside the launcher folder. From `iFruit-Controls-Test.zip`, copy the matching DLL into `mods\` and the complete `control_lab` folder into `mods\ifruit\apps\`. Keep your other apps and settings.
2. Start the game. Open **Control Lab** on the phone. If the tile is missing, choose **Install** or **Enable** in iFruit Store. Make sure a home screen slot is free.
3. On a fresh launch, check that **Floor lamp** is on, **Desk lamp** is off and **Brightness** reads 60%. Press A or Enter on a switch. Its text and thumb should change together.
4. Select minus or plus with Left or Right and confirm with A or Enter. Each press changes the level by 10 percentage points. Try all four presets and check that the bar follows the displayed value.
5. Select **Next** to open **Audio**. Change **Volume**, try **All off**, then select **Reset audio**. Volume should return to 30%. Select **Prev** and verify that the living room kept its changes.

If you see **Requires layout v2**, check the DLL and `layout.json` versions and inspect `mods\ifruit\logs\host.log`. To roll back, disable Control Lab in the Store, close the game and restore the backed-up DLL.

## Phone controls

These example keyboard mappings come from VODKA's `bindings.ini`. Check your own bindings if they differ.

| Action | Controller | Keyboard |
| --- | --- | --- |
| Move selection | D-pad | Arrow keys |
| Open or confirm | A | Enter or Shift |
| Go back | B | Backspace or R |
| Lower volume with Now Playing selected | LB | Tab |
| Raise volume with Now Playing selected | RB | Q |

## Advanced Install (Game Folder / Custom Data Dir)
- You can place `ifruit_store.dll` in the game folder when using a compatible ASI/DLL loader, or add a separate folder via `LARP_MODS_DIR`.
- To keep apps, logs, and `store.txt` outside `mods\` (so launcher updates never overwrite them), set the environment variable:
  ```powershell
  $env:IFRUIT_DATA_DIR = "D:\iFruitData"
  ```

## Optional Flags
- `IFRUIT_POC_LABEL=1` — enables the `v0.02` proof-of-life edit that replaces the bottom phone pill text with `"iFruit Store"`.
- The phone resource and input-event hooks remain active. The broad live-text hook is disabled by default for stability; create `mods\ifruit\enable_rt_hook.on` and restart to enable live label updates. This may conflict with VODKA game UI.

## Safety Notes
- Every hook site is byte-signature checked before patching; on an unsupported build the mod logs a single error and disables itself cleanly.
- Apps run **out-of-process** over `127.0.0.1:9121` — never as third-party DLLs injected into GTA VI.
- Keep secrets/API tokens strictly inside per-app `config.json` files (never commit or share them).

