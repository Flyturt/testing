# store/ — Repository Index Format

Users can list remote HTTPS app repositories in `mods/ifruit/store.txt` (one URL per line, `#` comments allowed). The personal `store.txt` is gitignored so everyone keeps their own sources.

## Files Here
- `store.example.txt` — Example template users can copy to `mods/ifruit/store.txt`.
- `index.example.json` — Example repository index returned by an HTTPS repo URL.

## Rules for Remote Repositories
- **HTTPS only** (`http://` URLs are rejected).
- Every package entry must include a valid 64-character hex **SHA-256** digest.
- Packages are `.zip` archives containing `manifest.json`, optional `icon.png`, and the out-of-process app entrypoint — never DLLs intended to inject into GTA VI.

