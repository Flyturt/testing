# iFruit Store for VODKA

Add your own apps to the in-game phone in *Grand Theft Auto VI* on Windows. One DLL adds **iFruit Store** for local apps and **Now Playing** for music controls on the home screen.

**[Download v0.2.0 for Windows x64](https://github.com/ScymicX/iFruit-Store/releases/tag/v0.2.0)** · [Installation](docs/INSTALL.md) · [Build an app](docs/DEVKIT.md) · [Changelog](CHANGELOG.md) · [ScymicX on GitHub](https://github.com/ScymicX)

| 1. Enable Home Panel | 2. Open its new tile | 3. Try the controls |
| :---: | :---: | :---: |
| ![iFruit Store lists Home Panel with an Enable button and three free slots](docs/images/store.jpg) | ![Home Panel appears beside iFruit Store below the Now Playing widget](docs/images/home-screen.jpg) | ![Home Panel shows two living room lights and a brightness setting of 50%](docs/images/living-room.jpg) |

**Home Panel is a UI test.** Its buttons change sample values in memory. It does not connect to Home Assistant or control real lights. For a live app, see [how to map controls to device actions](docs/DEVKIT.md#companion-app-design).

## Get started

1. Close the game. Copy `ifruit_store.dll` into your VODKA launcher's `mods\` folder and start the game. Now Playing works without installing an extra app.
2. To try the Home Panel demo, extract `home_panel.zip` into `mods\ifruit\apps\home_panel\`. The folder should contain `manifest.json`, `layout.json` and `HomePanel.exe` directly.
3. Open **iFruit Store** on the phone. Select **Install** the first time, or **Enable** if you previously disabled the app. Return to the home screen and open **Home Panel**. The demo requires .NET Framework 4.x.

Only install apps you trust. They run as separate processes with your Windows account's permissions and communicate with the host over localhost. **Disable** stops an app and hides its tile while keeping its settings.

The **v0.2.0 release** supports native layouts and up to three extra home screen tiles. Installation is local. HTTPS downloads and updates are planned.

## Try the new controls

Open [Layout Studio](sdk/preview.html) locally. Select **Controls v2** for switches, brightness, volume and four-column button rows. Select **Track search** to filter sample titles with an on-screen keypad. Both previews run offline.

The experimental [Control Lab](sdk/README.md#controls-v2) app exercises twelve actions on the phone with the matching development DLL. In-game testing on Windows with VODKA confirmed the Home Assistant screen, switch, segmented brightness control, paired buttons and sensor values.

## Share your app

[Submit an app or browse the community catalog](https://github.com/ScymicX/iFruit-Apps). Publish a versioned ZIP in your own GitHub Releases and use the catalog submission tool to generate your listing. GitHub checks the package before maintainer review. Approved apps currently require manual installation.

## Build an app

**Using an AI chat?** Attach [LLM_CONTEXT.md](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/LLM_CONTEXT.md) and describe the app you want. The file starts with a sample prompt. Use the [full devkit](https://github.com/ScymicX/iFruit-Store/releases/download/v0.2.0/iFruit-Devkit.zip) for the offline designer, host DLL and demo. Windows build tools are required to compile a C# app.

Extract `iFruit-Devkit.zip` and open `START_HERE.md`. The kit includes a matching host, the Home Panel demo, an offline layout editor and `LLM_CONTEXT.md` for coding assistants.

- Follow the [SDK walkthrough](sdk/README.md) to build the [C# demo](sdk/templates/home_panel/) or generate a Python app.
- Open [Layout Studio](sdk/preview.html) in a browser from your local copy to preview screens.
- See the [app guide](docs/DEVKIT.md) for layouts and the [IPC protocol](docs/PROTOCOL.md) for clients in other languages.

## Build from source

Use Windows x64, Python 3.10+, Rust with the MSVC toolchain, Visual Studio C++ Build Tools and .NET Framework 4.x. Run these commands from the repository root in a Developer PowerShell window. Tests run without the game.

```powershell
.\scripts\check.ps1
cargo build --manifest-path host/Cargo.toml --release --locked
.\sdk\tools\build_home_panel.ps1
python scripts/package_devkit.py
```

The host is built at `host\target\release\ifruit_store.dll`. The demo and devkit ZIPs are in `dist\`. See the [architecture](docs/ARCHITECTURE.md), [contribution rules](AGENTS.md) and [release checklist](docs/RELEASING.md).

## From FruitBasket to Windows

[FruitBasket](https://github.com/hadobedo/FruitBasket) by hadobedo inspired this project and provided a starting point for understanding the phone UI on PS5. The Xbox Series build running through [VODKA](https://github.com/skuza-oss/vodka) on Windows uses different memory addresses and calling conventions. Getting the phone to load custom tiles and respond to input required [separate reverse engineering and in-game testing](docs/REVERSE_ENGINEERING.md).

## License

Project code is licensed under [GPL-3.0-or-later](LICENSE). No game files are included. This independent project is unaffiliated with Rockstar Games, Take-Two Interactive or Microsoft.
