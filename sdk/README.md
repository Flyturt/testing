# iFruit Store SDK | unreleased preview

Give [the standalone app guide](../docs/DEVKIT.md) to a developer or coding agent. It contains a complete, tested app and the host protocol. The Python tools and generated Python client use only the Python 3.10+ standard library.

See [tile setup](../docs/DEVKIT.md#home-screen-tile) for naming and icon limits. The [device controller example](../docs/DEVKIT.md#designing-a-device-controller) maps lights, climate and media to six actions per page. Home Panel uses simulated data only.

## Controls v2

Open [Layout Studio](preview.html) locally and select **Controls v2** or **Track search**. Both work offline. See [field and action mapping](../docs/DEVKIT.md#extended-controls-and-grids). To try switches, levels and a four-column row in the game, use the matching development DLL and Python 3.10+.

~~~powershell
python sdk/templates/control_lab/main.py --self-test
python sdk/tools/package_app.py sdk/templates/control_lab dist/control_lab.zip
~~~

Extract the ZIP into `mods/ifruit/apps/control_lab/`. Install Control Lab from the Store. Its values are simulated. The search example runs in Layout Studio only.

## Layout v3 preview

Layout v3 supports independent rows per page and an optional Next page action. Existing v1/v2 layouts remain valid. Convert a multi-page app without changing its action numbers:

~~~powershell
python sdk/tools/migrate_layout.py path/to/app --write
~~~

Run without `--write` first to print the converted JSON. See the [v3 contract and migration notes](../docs/DEVKIT.md#independent-pages-layout-v3-preview). The preview format may change.

## Windows app and offline designer

Open [Layout studio](preview.html) locally to edit layout.json, simulate Home Panel and inspect events without dependencies. See [Native layouts](../docs/DEVKIT.md#native-layouts) for the full contract. Choose **Appearance** to style the screen and individual actions. Use the matching release host for themed layouts.

Run the developer build from the directory containing sdk using Windows PowerShell with the .NET Framework 4.x compiler.

~~~powershell
.\sdk\tools\build_home_panel.ps1
~~~

Extract dist/home_panel.zip to mods/ifruit/apps/home_panel/ and choose Install in iFruit Store. Players need Windows .NET Framework 4.x. This executable has no third-party packages. It simulates two rooms with lights and brightness. It never connects to real devices. When changing the layout, update the action mapping and field indexes in templates/home_panel/HomePanel.cs too.

## Build a Python app

Run these commands from the folder containing `sdk`. Replace the slug and display name with your own.

```powershell
python sdk/tools/create_app.py tap_counter "Tap Counter"
python local_apps/tap_counter/main.py --self-test
python sdk/tools/validate_app.py local_apps/tap_counter
python sdk/tools/package_app.py local_apps/tap_counter dist/tap_counter.zip
Get-FileHash dist/tap_counter.zip -Algorithm SHA256
```

Edit `apply`, `render` and the self-test in the generated `main.py`. The client reads `manifest.json` beside it. Extract the ZIP into `mods/ifruit/apps/tap_counter/` so the manifest is directly inside that folder. Open iFruit Store and choose **Install**.

## Files

- `templates/tap_counter/` is the runnable starter. It displays two status lines and handles Run action and Reset.
- `manifest_schema.json` defines the package fields. The folder must match the slug. The host reserves `ifruit_store` and `now_playing`.
- `tools/create_app.py` creates a new app without overwriting existing files. Use `--output` to choose another parent folder.
- `tools/validate_app.py` checks the manifest, folder, entrypoint and optional layout.json. Review code and permissions separately before running an app.
- `tools/package_app.py` produces a ZIP and prints metadata with a SHA-256 digest. Check the archive for private files before sharing it.
- `ifruit_kit/` contains experimental RBF0 and layout utilities. The host reads layout.json directly.
