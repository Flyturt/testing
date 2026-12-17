# iFruit Store

Windows x64 Rust host in `host/` for VODKA and LARP forks. Ship a drop-in ZIP with `mods/ifruit_store.dll`; preserve the launcher. Keep all project text in English.

## Commands

- Build: `cargo build --manifest-path host/Cargo.toml --release --locked`
- Python: `python -m unittest discover -s tests -p "test_devkit.py"`
- Rust: `cargo test --manifest-path host/Cargo.toml register_update_and_bye_lifecycle`

## Current P0

- Open the phone directly on Neon home. Avoid flicker across repeated openings and closings.
- Support controller navigation between widgets, apps and controls. Restore focus on return and avoid duplicate actions.
- Hand original apps, calls and missions to GTA. Fall back to the original phone if ownership is uncertain or rendering fails.

## Constraints

- Verify each hook's expected byte signature before patching. On mismatch, log once and disable that hook safely.
- Use Microsoft x64 ABI; no PS5 hacks, arbitrary DLL injection, or in-game browsers.
- Keep apps out-of-process; restrict app IPC to loopback (`127.0.0.1`).
- Keep external Chromium out-of-process, behind the guarded texture bridge.
- Default data to `mods/ifruit/` beside the host DLL. Respect `IFRUIT_DATA_DIR`; keep user data safe across updates.
- Remote repositories require HTTPS and SHA-256 verification. Store secrets only in local per-app `config.json`.

## Repository hygiene

- Never commit game files, dumps, Ghidra databases, logs, secrets, local configuration, temporary files or build artifacts. Publish binaries only as release assets.
- Check `git status` before committing.

## Validation

- Choose the smallest relevant check. Review documentation directly; no full-suite requirement.
- Record what was tested and what remains unverified. Separate live evidence from simulation.
- Group related experiments in one run. Keep reusable diagnostics bounded and opt-in. Remove obsolete probes.

## Documentation

- Update `docs/` when architecture, protocol, manifests or verified hook behavior change.
- Update `VERSION` and `CHANGELOG.md` together for tags. Follow [release checklist](docs/RELEASING.md).
