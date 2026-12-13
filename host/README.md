# iFruit Store host for Windows x64

Build from the repository root in an x64 Visual Studio developer shell with the Rust MSVC toolchain installed.

```powershell
.\scripts\check.ps1
cargo build --release --manifest-path host/Cargo.toml
```

Copy `host\target\release\ifruit_store.dll` to the launcher's `mods\` folder. See the [installation guide](../docs/INSTALL.md) for app setup.

## Runtime

- `lib.rs`, `paths.rs` and `sig.rs` handle startup, portable data paths and build checks.
- `load_hook.rs`, `phone_edits.rs` and `ev_hook.rs` build the phone screens and route input.
- `store.rs`, `ipc.rs` and `supervisor.rs` manage local apps over [localhost IPC](../docs/PROTOCOL.md).
- `media.rs` embeds the Windows media bridge and `SessionVolume.cs`. Controller input lives in `media/shoulders.rs`.
