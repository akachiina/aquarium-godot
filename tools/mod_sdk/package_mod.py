#!/usr/bin/env python3
"""Create a stored AQUARIUM ZIP and validate it using the current game's readers."""
import argparse
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo, ZIP_STORED

HERE = Path(__file__).resolve().parent
BUNDLE = HERE.parent.parent / "reader-project"
PROJECT = BUNDLE if BUNDLE.is_dir() else HERE.parent.parent / "aquarium-godot"


def write_archive(destination, sources):
    with ZipFile(destination, "x", compression=ZIP_STORED, allowZip64=False) as archive:
        for name, path, limit in sources:
            with path.open("rb") as source:
                info = ZipInfo(name)
                info.external_attr = 0o100644 << 16
                with archive.open(info, "w") as member:
                    total = 0
                    while chunk := source.read(1024 * 1024):
                        total += len(chunk)
                        if total > limit:
                            raise ValueError(f"{name} exceeds its {limit}-byte limit")
                        member.write(chunk)


def run_validator(godot, archive, scratch):
    # An isolated project prevents discovery of game add-ons, user data, or mods.
    validator = scratch.parent / "validator"
    mods = validator / "mods"
    mods.mkdir(parents=True)
    (validator / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="AQUARIUM Mod SDK validator"\n',
        encoding="utf-8",
    )
    for file in ("mod_package.gd", "mod_manifest.gd"):
        shutil.copyfile(PROJECT / "mods" / file, mods / file)
    result = subprocess.run(
        [godot, "--headless", "--path", str(validator), "--script",
         str(HERE / "validate.gd"), "--", str(archive), str(scratch)],
        check=False, capture_output=True, text=True, timeout=50,
    )
    if result.returncode or "AQUARIUM_MOD_PACKAGE_OK" not in result.stdout.splitlines():
        raise ValueError(result.stderr.strip() or result.stdout.strip() or "Validation failed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--pck", type=Path, required=True)
    parser.add_argument("--icon", type=Path)
    parser.add_argument("--out", type=Path, required=True, help="New .zip; parent directory must already exist.")
    parser.add_argument("--godot", default="godot", help="Godot 4.8 executable")
    args = parser.parse_args()
    sources = [
        ("manifest.json", args.manifest, 64 * 1024),
        ("content.pck", args.pck, 256 * 1024 * 1024),
    ]
    if args.icon:
        sources.append(("icon.png", args.icon, 1024 * 1024))
    try:
        output = args.out.absolute()
        if output.suffix.lower() != ".zip":
            raise ValueError("--out must have a .zip extension")
        for name, path, limit in sources:
            if not path.is_file():
                raise ValueError(f"{name} must be a regular file")
        with TemporaryDirectory(prefix=".aquarium-package-", dir=output.parent) as work:
            stage = Path(work)
            archive = stage / "package.zip"
            write_archive(archive, sources)
            run_validator(args.godot, archive, stage / "validate.pck")
            created = False
            try:
                with output.open("xb") as target:
                    created = True
                    with archive.open("rb") as source:
                        shutil.copyfileobj(source, target)
            except OSError:
                if created:
                    output.unlink(missing_ok=True)
                raise
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"Packaging failed: {error}\n")
    print(output)


if __name__ == "__main__":
    main()
