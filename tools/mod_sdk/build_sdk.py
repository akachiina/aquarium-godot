#!/usr/bin/env python3
"""Build a portable public SDK from an allowlist. No installed game data is read."""
import argparse
import json
from pathlib import Path
import re
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

from public_api import author_api

SDK = Path(__file__).resolve().parent
ROOT = SDK.parent.parent
GAME = ROOT / "aquarium-godot"
TEMPLATE_FILES = ["project.godot", "author.gd", "author.tscn", "manifest.json",
                  "export_presets.cfg", "mod_content/org.example.starter/entry.gd"]
IMPORT = re.compile(r'preload\(\s*"res://([a-z0-9_/]+\.gd)"\s*\)')


def build(output):
    entries = {"LICENSE": (ROOT / "LICENSE").read_bytes()}
    for name in ("README.md", "UI_AUTHORING.md", "anchors.gd", "ui_inventory.gd", "make_ui_label.gd",
                 "package_mod.py", "new_mod.py", "test_package.py", "validate.gd"):
        entries["tools/mod_sdk/" + name] = (SDK / name).read_bytes()
    entries["tools/mod_sdk/author_api.gd"] = author_api()
    for name in TEMPLATE_FILES:
        entries["tools/mod_sdk/template/" + name] = (SDK / "template" / name).read_bytes()
    for name in ("modding-preview.md", "mod-localization.md", "mod-native-strings.md",
                 "mod-presentation.md", "mod-ui-kit.md", "mod-save-compatibility.md", "mod-composition.md"):
        entries["docs/" + name] = (ROOT / "docs" / name).read_bytes()
    # Reuse the host's package inspector and the exact read-only catalog parsers.
    # Include GDScript source dependencies only, never their project data or art.
    pending = set()
    for source in ("validate.gd", "anchors.gd", "ui_inventory.gd"):
        pending.update(IMPORT.findall((SDK / source).read_text(encoding="utf-8")))
    seen = set()
    while pending:
        name = pending.pop()
        if name in seen:
            continue
        seen.add(name)
        data = (GAME / name).read_bytes()
        entries["reader-project/" + name] = data
        pending.update(IMPORT.findall(data.decode("utf-8")))
    # The detached catalog builder has no game UI. Ship only the stable
    # message contracts, not a second copy of the menu or its dependencies.
    installer_po = "installation/i18n/installer.po"
    entries["reader-project/" + installer_po] = (GAME / installer_po).read_bytes()
    from native_messages import DATA, collect
    if json.loads(DATA.read_text()) != collect():
        raise ValueError("Native UI catalog stale: run tools/mod_sdk/native_messages.py")
    entries["reader-project/presentation/native_message_keys.json"] = DATA.read_bytes()
    entries["reader-project/project.godot"] = (
        'config_version=5\n[application]\nconfig/name="AQUARIUM SDK tools"\n'
        '[rendering]\nrenderer/rendering_method="gl_compatibility"\n').encode()
    entries["README.md"] = (b"# AQUARIUM mod SDK\n\nStart at [Author a mod](tools/mod_sdk/README.md). "
                            b"Read the [public contracts](docs/modding-preview.md).\n")
    with ZipFile(output, "x") as archive:
        for name, data in sorted(entries.items()):
            info = ZipInfo(name)
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            info.compress_type = ZIP_DEFLATED
            archive.writestr(info, data)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path, help="New SDK ZIP; never overwritten.")
    args = parser.parse_args()
    build(args.out)
