"""Stage the standalone DLL and AI context, optionally with the complete devkit."""
import argparse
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
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--standalone", action="store_true",
                        help="Stage the DLL and separate AI context without building the demo ZIP")
    mode.add_argument("--player", action="store_true",
                      help="Create only the player ZIP for extraction into the launcher folder")
    args = parser.parse_args()
    if args.player:
        package_player(ROOT / "host/target/release/ifruit_store.dll", DIST / "iFruit-Store-Frontier-test.zip")
        return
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
    DIST.mkdir(exist_ok=True)
    if args.standalone:
        stage_standalone(files)
        return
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
    stage_standalone(files)
    print(f"Verified {len(files)} files in {output}")


def package_player(dll: Path, output: Path):
    # Never include the contents of an installed mods directory or local profiles.
    content = dll.read_bytes()
    if not content:
        raise ValueError("Empty host DLL")
    output.parent.mkdir(parents=True, exist_ok=True)
    temp = output.with_suffix(".tmp")
    member = "mods/ifruit_store.dll"
    with ZipFile(temp, "w", ZIP_DEFLATED) as archive:
        archive.writestr(member, content)
    with ZipFile(temp) as archive:
        if archive.namelist() != [member] or archive.read(member) != content:
            raise ValueError("Player ZIP verification failed")
    temp.replace(output)
    print(f"Verified {output}")


def stage_standalone(files):
    for key in ("mods/ifruit_store.dll", "LLM_CONTEXT.md"):
        output = DIST / Path(key).name
        temp = output.with_suffix(output.suffix + ".tmp")
        temp.write_bytes(files[key])
        if temp.read_bytes() != files[key]:
            raise ValueError(f"Verification failed for {output.name}")
        temp.replace(output)
        print(f"Verified {output}")


if __name__ == "__main__":
    main()
