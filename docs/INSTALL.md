# Installation guide

## Frontier test ZIP

1. Close the game and launcher. Open the Frontier folder that contains `launcher.cmd` and `bin`.
2. Extract `iFruit-Store-Frontier-test.zip` directly into that folder. Choose the folder itself as the extraction destination. The ZIP creates `mods\ifruit_store.dll` next to the existing `bin` folder. If upgrading, keep the existing `mods\ifruit` data folder.
3. Start Frontier normally and open the phone. Look for the sunset on **Now Playing** and the **iFruit Store** icon below the original apps.

The test uses the game's own home screen. It does not activate the experimental browser renderer. To remove the mod, close the game and remove only `mods\ifruit_store.dll`. The test archive is local and has not been published.

## Install with one file

Close GTA VI and VODKA. Download [ifruit_store.dll](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/ifruit_store.dll). Open the folder containing `vodka.exe` and place the DLL inside `mods`. Create the `mods` folder if it is missing.

~~~text
VODKA/
  vodka.exe
  mods/
    ifruit_store.dll
~~~

Start the game and open the phone. **iFruit Store** and **Now Playing** are built in. An empty app list is normal. The mod creates `mods\ifruit\` automatically. To update, close the game and launcher, replace the DLL and leave that folder in place.

## Optional demo with simulated lights

1. Close GTA VI and VODKA. Open the launcher folder containing `vodka.exe`. If you already have `mods\ifruit_store.dll`, back it up outside the launcher folder before updating.
2. Download [iFruit-Devkit.zip](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/iFruit-Devkit.zip). In File Explorer, right-click the ZIP and choose **Extract All**.
3. Open the extracted folder. Copy its `mods` folder next to `vodka.exe`. Merge the folders, keeping unrelated files. The demo requires .NET Framework 4.x.
4. Start the game and open the phone. **Now Playing** and **iFruit Store** are built in. Select **Home Panel** in the Store and choose **Install** or **Enable**. Return to the home screen to open the demo.

## Check your folders

~~~text
VODKA/
  vodka.exe
  mods/
    ifruit_store.dll
    ifruit/
      apps/
        home_panel/
          manifest.json
          layout.json
          HomePanel.exe
~~~

| What you see | What to check |
| --- | --- |
| No Store or Now Playing | Check that the DLL is directly inside `mods`, not `mods\mods`. Check `mods\ifruit\logs\host.log` after launching. |
| Store opens but no apps appear | The DLL alone has no sample apps. Check that `manifest.json` is directly inside `home_panel`, not inside a second `home_panel` folder. Restart the game after copying files. |
| Home Panel is listed but has no tile | Select **Install** or **Enable**. If three extra tiles are already active, disable one to free a slot. |
| The demo works but my room lights do not change | Home Panel uses simulated devices. For live controls, install [iFruit Companion](https://github.com/ScymicX/iFruit-Companion) on Home Assistant and Windows. |

## Add another app

Close the game. Extract a trusted app ZIP into `mods\ifruit\apps\<slug>\`, using the folder name specified by the developer. Check its runtime requirements. Start the game and install it from the phone. **Disable** stops an app and hides its tile without deleting settings. The Store shows four apps per page.

The first launch creates the data folder under `mods\ifruit\`. The Store reads local apps only. The file `store.txt` is reserved for future HTTPS sources.

## Test Control Lab with layout v2

Control Lab is an offline test app. It needs Python 3.10 or later on PATH. Its switches and levels affect sample values only.

1. Close the game. With the v0.2.0 Store DLL installed, extract [control_lab.zip](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/control_lab.zip) into `mods\ifruit\apps\control_lab\`. Keep your other apps and settings.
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

## Safety Notes
- Every hook site is byte-signature checked before patching; on an unsupported build the mod logs a single error and disables itself cleanly.
- Apps run **out-of-process** over `127.0.0.1:9121` — never as third-party DLLs injected into GTA VI.
- Keep secrets/API tokens strictly inside per-app `config.json` files (never commit or share them).

