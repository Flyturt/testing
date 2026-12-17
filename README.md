# iFruit Store for GTA VI on Windows

Control music and add apps to your in-game phone. Start with a working Windows x64 installation of GTA VI running through VODKA.

> **Development preview:** This branch contains unreleased changes after the existing v0.2.1 pre-release, including layout v3 validation and its migration tooling. These interfaces may still change. The download links below still point to v0.2.0.

## Install iFruit Store

1. Close GTA VI and VODKA. Download **[ifruit_store.dll](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/ifruit_store.dll)**.
2. Find the folder containing `vodka.exe`. Put the file in **`mods`** inside that folder. Create `mods` if it is missing.
3. Start the game and open your phone. Look for **iFruit Store** and **Now Playing**.

The file should be at `VODKA\mods\ifruit_store.dll`. The mod creates its own folders on first launch. To update, close the game and launcher and replace just the DLL. Keep the `ifruit` folder.

**Want to build an app?** Attach [LLM_CONTEXT.md](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/LLM_CONTEXT.md) to a coding chat and describe your idea. [See the example prompt](#build-an-app).

## Optional demo

**[Download the ready-to-use demo and Store (iFruit-Devkit.zip)](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/iFruit-Devkit.zip)**

1. Close the game and VODKA. Extract the ZIP and open the extracted folder.
2. Copy the **`mods` folder** into the folder containing **`vodka.exe`**. Merge it with any existing `mods` folder. Keep your other mods and settings. You can leave the rest of the ZIP where it is.
3. Start the game, open the phone and select **iFruit Store → Home Panel → Install** (or **Enable**). Go back to the phone's home screen and open **Home Panel**. Try changing the brightness.

| 1. Install or enable Home Panel | 2. Open its new tile | 3. Try the controls |
| :---: | :---: | :---: |
| ![iFruit Store lists Home Panel with an Enable button and three free slots](docs/images/store.jpg) | ![Home Panel appears beside iFruit Store below the Now Playing widget](docs/images/home-screen.jpg) | ![Home Panel shows two living room lights and a brightness setting of 50%](docs/images/living-room.jpg) |

The demo needs .NET Framework 4.x. Its buttons only change sample values. **For real lights**, follow the Home Assistant option below.

## Which files do I need?

| What you want | What to use |
| --- | --- |
| Music controls and an empty Store | Put just [ifruit_store.dll](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/ifruit_store.dll) in `mods` beside `vodka.exe`. Now Playing appears on the phone automatically. |
| Home Assistant like the in-game screenshot | Install the Store DLL once, then follow the [Companion setup](https://github.com/ScymicX/iFruit-Companion#install-the-home-assistant-editor). You need the integration in Home Assistant and the companion app on Windows. The Home Panel demo is optional. |
| Your own app | [Start with an AI chat or the SDK](#build-an-app). You can preview layouts in a browser. |

**Store empty?** The Store lists apps you have copied onto your PC. It does not download apps from GitHub. [Check your folder layout](docs/INSTALL.md#check-your-folders) or see [all release files and checksums](https://github.com/ScymicX/iFruit-Store/releases/tag/v0.2.0).

Only install apps you trust. Apps run as separate programs with your Windows account permissions. Up to three extra apps can appear on the home screen. **Disable** hides an app and stops it while keeping its settings.

## Try the new controls

Open [Layout Studio](sdk/preview.html) locally. Select **Controls v2** for switches, brightness, volume and four-column button rows. Select **Track search** to filter sample titles with an on-screen keypad. Both previews run offline.

The experimental [Control Lab](sdk/README.md#controls-v2) app exercises twelve actions on the phone with the matching development DLL. In-game testing on Windows with VODKA confirmed the Home Assistant screen, switch, segmented brightness control, paired buttons and sensor values.

## Share your app

[Submit an app or browse the community catalog](https://github.com/ScymicX/iFruit-Apps). Publish a versioned ZIP in your own GitHub Releases and use the catalog submission tool to generate your listing. GitHub checks the package before maintainer review. Approved apps currently require manual installation.

## Build an app

Attach [LLM_CONTEXT.md](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/LLM_CONTEXT.md) from the same release as your DLL. Try this prompt with your own app name and idea.

> Read LLM_CONTEXT.md. Build an iFruit Store app called Focus Timer with a 25-minute countdown, Start, Pause and Reset. Keep the host DLL unchanged. Give me the source, a tested app ZIP and the exact folder to put it in. If you cannot build or test it here, tell me what remains and give me the Windows steps.

Review generated code before running it. Keep tokens, personal settings and logs out of the chat. The [full devkit](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/iFruit-Devkit.zip) includes the offline designer and demo. Windows build tools are required to compile a C# app.

Extract `iFruit-Devkit.zip` and open `START_HERE.md`. The kit includes a matching host, the Home Panel demo, an offline layout editor and `LLM_CONTEXT.md` for coding assistants.

- Follow the [SDK walkthrough](sdk/README.md) to build the [C# demo](sdk/templates/home_panel/) or generate a Python app.
- Open [Layout Studio](sdk/preview.html) in a browser from your local copy to preview screens.
- [Migrate an existing multi-page layout](docs/DEVKIT.md#independent-pages-layout-v3-preview) to the v3 preview without changing action numbering.
- See the [app guide](docs/DEVKIT.md) for layouts and the [IPC protocol](docs/PROTOCOL.md) for clients in other languages.

## Build from source

Use Windows x64, Python 3.10+, Rust with the MSVC toolchain, Visual Studio C++ Build Tools and .NET Framework 4.x. Run these commands from the repository root in a Developer PowerShell window.

```powershell
cargo build --manifest-path host/Cargo.toml --release --locked
.\sdk\tools\build_home_panel.ps1
python scripts/package_devkit.py
```

To skip the demo and devkit ZIP, run `python scripts/package_devkit.py --standalone` immediately after the Cargo build. Both packaging modes produce `dist\ifruit_store.dll` for players and `dist\LLM_CONTEXT.md` for app developers. See the [architecture](docs/ARCHITECTURE.md), [contribution rules](AGENTS.md) and [release checklist](docs/RELEASING.md).

## From FruitBasket to Windows

[FruitBasket](https://github.com/hadobedo/FruitBasket) by hadobedo inspired this project and provided a starting point for understanding the phone UI on PS5. The Xbox Series build running through [VODKA](https://github.com/skuza-oss/vodka) on Windows uses different memory addresses and calling conventions. Getting the phone to load custom tiles and respond to input required [separate reverse engineering and in-game testing](docs/REVERSE_ENGINEERING.md).

## License

Project code is licensed under [GPL-3.0-or-later](LICENSE). No game files are included. This independent project is unaffiliated with Rockstar Games, Take-Two Interactive or Microsoft.
