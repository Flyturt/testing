"""Build the single developer handoff after building the release host and Home Panel."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
CONTEXT = [
    "sdk/README.md", "docs/INSTALL.md", "sdk/tools/validate_app.py", "sdk/tools/package_app.py",
    "sdk/templates/control_lab/manifest.json", "sdk/templates/control_lab/layout.json",
    "sdk/templates/control_lab/main.py",
    "docs/DEVKIT.md", "docs/PROTOCOL.md", "sdk/manifest_schema.json",
    "sdk/templates/home_panel/manifest.json", "sdk/templates/home_panel/layout.json",
    "sdk/templates/home_panel/HomePanel.cs", "sdk/tools/build_app.ps1",
]
EXTRA = [
    "LICENSE", "sdk/preview.html",
    "sdk/ifruit_kit/__init__.py", "sdk/ifruit_kit/layout.py", "sdk/ifruit_kit/rbf.py",
    "sdk/templates/tap_counter/main.py", "sdk/templates/tap_counter/manifest.json",
    "sdk/tools/build_home_panel.ps1", "sdk/tools/create_app.py",
]


def main():
    files = {path: (ROOT / path).read_bytes() for path in CONTEXT + EXTRA}
    files["START_HERE.md"] = (ROOT / "sdk/START_HERE.md").read_bytes()
    parts = [files["START_HERE.md"].decode("utf-8")]
    for path in CONTEXT:
        content = files[path].decode("utf-8").rstrip()
        if not path.endswith(".md"):
            content = f"```{Path(path).suffix[1:]}\n{content}\n```"
        parts.append(f"## {path}\n\n{content}")
    files["LLM_CONTEXT.md"] = "\n\n---\n\n".join(parts).encode("utf-8")
    files["mods/ifruit_store.dll"] = (ROOT / "host/target/release/ifruit_store.dll").read_bytes()
    with ZipFile(DIST / "home_panel.zip") as demo:
        for name in ("manifest.json", "layout.json", "HomePanel.exe"):
            value = demo.read(name)
            if name.endswith(".json") and value != files["sdk/templates/home_panel/" + name]:
                raise ValueError("Rebuild Home Panel before packaging")
            files["mods/ifruit/apps/home_panel/" + name] = value
    output = DIST / "iFruit-Devkit.zip"
    temp = output.with_suffix(".tmp")
    with ZipFile(temp, "w", ZIP_DEFLATED) as archive:
        for path, data in sorted(files.items()):
            archive.writestr(path, data)
    with ZipFile(temp) as archive:
        if any(archive.read(path) != data for path, data in files.items()):
            raise ValueError("Devkit verification failed")
    temp.replace(output)
    (DIST / "LLM_CONTEXT.md").write_bytes(files["LLM_CONTEXT.md"])
    print(f"Verified {len(files)} files in {output}")


if __name__ == "__main__":
    main()
