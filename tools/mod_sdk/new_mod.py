#!/usr/bin/env python3
"""Create a namespaced mod project using only the distributed SDK."""
import argparse
import json
from pathlib import Path
import re
from tempfile import TemporaryDirectory
import shutil

HERE = Path(__file__).resolve().parent


def scaffold(out, mod_id, title, typed=False):
    if (not re.fullmatch(r"[a-z][a-z0-9_-]*(?:\.[a-z][a-z0-9_-]*)+", mod_id)
            or len(mod_id) > 80 or mod_id.startswith(("original.", "aquarium."))):
        raise ValueError("Use a lowercase namespaced ID outside reserved prefixes.")
    if not title.strip() or len(title) > 100:
        raise ValueError("Use a title of 1–100 characters.")
    source = HERE / "template"
    manifest = json.loads((source / "manifest.json").read_text(encoding="utf-8"))
    old = manifest["id"]
    manifest.update(id=mod_id, title=title)
    sources = ["project.godot", "export_presets.cfg", "author.gd", "author.tscn",
               f"mod_content/{old}/entry.gd"]
    # All input is validated before creating the requested, nonexisting project.
    with TemporaryDirectory() as scratch:
        stage = Path(scratch)
        for name in sources:
            data = (source / name).read_bytes().replace(old.encode(), mod_id.encode())
            dest = stage / name.replace(old, mod_id)
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
        if typed:
            reference = HERE / "author_api.gd"
            if reference.is_file():
                reference_bytes = reference.read_bytes()
            else:
                from public_api import author_api
                reference_bytes = author_api()
            content = stage / "mod_content" / mod_id
            (content / "author_api.gd").write_bytes(reference_bytes)
            presets = stage / "export_presets.cfg"
            config = presets.read_text(encoding="utf-8")
            config = config.replace('export_files=PackedStringArray(',
                                    f'export_files=PackedStringArray("res://mod_content/{mod_id}/author_api.gd", ', 1)
            presets.write_text(config, encoding="utf-8")
            script = content / "entry.gd"
            body = script.read_text(encoding="utf-8").replace(
                "func activate(api) -> bool:",
                f'const AuthorApi := preload("res://mod_content/{mod_id}/author_api.gd")\n\n'
                "func activate(host: RefCounted) -> bool:\n\tvar api := AuthorApi.new(host)", 1)
            script.write_text(body, encoding="utf-8")
        (stage / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
                                              encoding="utf-8")
        shutil.copytree(stage, out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--id", required=True)
    parser.add_argument("--title", required=True)
    parser.add_argument("--typed", action="store_true", help="Use the generated typed reference to the live API.")
    parser.add_argument("out", type=Path, help="A new project directory; must not already exist.")
    args = parser.parse_args()
    try:
        scaffold(args.out, args.id, args.title, args.typed)
    except (ValueError, OSError) as error:
        parser.exit(1, f"Cannot create mod: {error}\n")
