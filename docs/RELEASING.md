# Releasing & Cleanup Checklist

Follow this checklist before tagging **every** alpha build (`v0.01`, `v0.02`, ...) and the **`v0.1`** release.

## 1. Repository Cleanup
- [ ] Delete unused prototypes, commented-out experiments, temporary scripts, and superseded docs.
- [ ] Remove unused dependencies from `Cargo.toml` / Python requirements.
- [ ] Confirm `docs/` matches the actual code, protocol, and manifest schema.

## 2. GitHub Safety Audit
- [ ] Run `git status` and review every staged file.
- [ ] Confirm **zero** game files (`.rpf`, extracted UI, game bytes, `.exe`), memory dumps (`.dmp`), Ghidra databases (`.gpr`, `.rep/`, `.gzf`), build outputs (`.dll`, `.asi`, `.pdb`, `.zip`), logs, or secrets (`config.json`, `store.txt`, tokens) are tracked.

## 3. Verification
- [ ] Run `.\scripts\check.ps1` and confirm all tests pass.
- [ ] (When `host/` exists) Run `cargo test` and build release DLL, noting the SHA-256 checksum for release notes.
- [ ] (For in-game milestones) Test clean install into VODKA's `mods\` folder and verify graceful no-crash behavior on build mismatch.

## 4. Tag & Publish
- [ ] Update `VERSION` (e.g. `0.01`, ..., `0.1`).
- [ ] Update `CHANGELOG.md` with user-facing changes.
- [ ] Tag the commit (`v0.01`, `v0.02`, ..., `v0.1`) and attach compiled release artifacts + `SHA256SUMS.txt` to the GitHub Release (never commit binaries into git).

