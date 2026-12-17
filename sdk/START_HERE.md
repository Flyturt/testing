# iFruit Devkit for Windows and VODKA

## Give the kit to a coding assistant

Attach the release devkit ZIP and describe your app. If the assistant cannot open archives, attach just `LLM_CONTEXT.md`. It includes the development guide, protocol, schema, complete C# example and build script. The standalone file also includes the Python Control Lab, validator, packager and host installation guide. Use a fresh release download. Never upload local settings, passwords, access tokens or logs. Replace the bracketed parts in this prompt.

> Read LLM_CONTEXT.md. Build an iFruit app called [name] for [purpose]. It should [actions and data source]. Give it a distinct [visual style]. Use the native layout and a separate Windows client with no third-party packages. Specify the tile caption (up to 14 characters) and explain the host-assigned icon. Map each page and action ID to a real operation. Identify any simulation and unavailable features. Deliver the editable source, offline tests, installable app ZIP, SHA-256 and installation steps. Report which checks actually ran, including tile launch and reopening.

## Instructions for the app developer

Target the included layout-capable host. For switches, level bars or up to twelve actions, use layout version 2 and study the Control Lab example. Keep the manifest and IPC at version 1. Start with the native layouts section of docs/DEVKIT.md. The fixed two-line Python starter is for simpler apps. Existing multi-page v1/v2 layouts can be converted with `python sdk/tools/migrate_layout.py <app_dir> --write`; the v3 format is an unreleased preview. The migration leaves auto false so action numbers stay the same. Use English for project files and UI. No repository checkout or game assets are needed.

1. Choose a unique slug. Copy sdk/templates/home_panel into local_apps/<slug>. Change the manifest, executable name, source, layout and tests. For text-only input recreate the files from the labeled sections below. Keep the host separate from the app.
2. Design the app around its own use case. Choose rows, a palette, spacing and per-action styles. Open sdk/preview.html locally to experiment. Keep a table of field indices and action IDs for every row. Update the action handler and test expectations when changing the layout.
3. Keep the localhost registration, reconnect, event filtering and stale-page checks. Never execute strings from the UI. Keep secrets in local config.json and out of packages. Simulate external services in offline tests and identify simulated data.
4. Implement a terminating --self-test with a nonzero exit on failure. Test every action, limits and page changes. Review generated code before running it. On Windows run the following from the extracted root, replacing my_app with the slug.

~~~powershell
.\sdk\tools\build_app.ps1 -SourceDirectory .\local_apps\my_app
~~~

The script uses Windows PowerShell, .NET Framework 4.x and its C# compiler. Use compatible C# 5 syntax. It compiles top-level .cs files, runs the test and packages exactly manifest.json, layout.json and the EXE into dist/<slug>.zip. For optional validation use Python 3.10+ and run python sdk/tools/validate_app.py on the printed staging folder. If Windows compilation is unavailable, supply complete sources and build instructions and say what remains untested.

## Install and test

The mods directory contains the matching host DLL and a ready-to-run Home Panel demo. With VODKA closed, copy the DLL to the launcher's mods folder if needed. Copy only the desired app folders into mods/ifruit/apps/. Preserve existing settings. For a newly built app, extract its ZIP into mods/ifruit/apps/<slug>/ with manifest.json directly inside. Open iFruit Store and choose Install. Test the first focus, directional navigation, A, B and reopening. The game controls final rendering.

See sdk/README.md for the Python workflow and docs/INSTALL.md for host setup. Never include the host DLL, demo binaries, credentials or logs in a new app ZIP.
