# Releasing & Cleanup Checklist

Use this checklist when preparing a release.

## 1. Repository Cleanup
- [ ] Delete unused prototypes, commented-out experiments, temporary scripts, and superseded docs.
- [ ] Remove unused dependencies from `Cargo.toml` / Python requirements.
- [ ] Confirm `docs/` matches the actual code, protocol, and manifest schema.

## 2. GitHub Safety Audit
- [ ] Run `git status` and review every staged file.
- [ ] Confirm **zero** game files (`.rpf`, extracted UI, game bytes, `.exe`), memory dumps (`.dmp`), Ghidra databases (`.gpr`, `.rep/`, `.gzf`), build outputs (`.dll`, `.asi`, `.pdb`, `.zip`), logs, or secrets (`config.json`, `store.txt`, tokens) are tracked.
- [ ] Audit the **full Git history and every ref that will be published**, not only the current tree: check for forbidden files, local paths, personal contact details, credentials, private notes and local-only tooling (`.agents`, `.codex`). Review commit author identities too. Resolve every finding before pushing or tagging.

## 3. Verification
- [ ] Verify the changed behavior with focused checks. Record any unverified configurations.
- [ ] Build the release DLL and record its SHA-256 checksum for the release notes.
- [ ] (For in-game milestones) Test clean install into VODKA's `mods\` folder and verify graceful no-crash behavior on build mismatch.

## 4. Tag & Publish
- [ ] Update `VERSION` and match the host package version.
- [ ] Update `CHANGELOG.md` with user-facing changes.
- [ ] Tag the commit with `v` followed by the release version and attach compiled release artifacts + `SHA256SUMS.txt` to the GitHub Release (never commit binaries into git).

