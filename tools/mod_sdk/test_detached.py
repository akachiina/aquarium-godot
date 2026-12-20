#!/usr/bin/env python3
"""Verify independent mod authoring with the detached SDK and the real loader."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent


def run(command, cwd, env, marker=None):
    result = subprocess.run([str(arg) for arg in command], cwd=cwd, env=env, capture_output=True,
                            text=True, timeout=120)
    combined = result.stdout + result.stderr
    if result.returncode or "SCRIPT ERROR:" in combined or (marker and marker not in combined):
        raise RuntimeError(f"{command[0]} failed ({result.returncode})\n{combined[-3300:]}")
    return combined


def author_resource(project, mod_id):
    # Create a tiny fixture locally, not a published example package.
    own = project / "mod_content" / mod_id
    (own / "authored.tres").write_text(
        '[gd_resource type="Gradient" format=3]\n[resource]\n'
        'colors = PackedColorArray(1, 0, 0, 1, 0, 0, 1, 1)\n', encoding="utf-8")
    preset = project / "export_presets.cfg"
    text = preset.read_text()
    preset.write_text(text.replace('export_files=PackedStringArray(',
                                   f'export_files=PackedStringArray("res://mod_content/{mod_id}/authored.tres", ', 1),
                      encoding="utf-8")
    entry = own / "entry.gd"
    text = entry.read_text()
    assert text.count("\treturn api != null") == 1, "starter is not inert"
    entry.write_text(text.replace("\treturn api != null", f'''
    var palette = api.load_mod_resource("mod:{mod_id}/authored.tres")
    if not palette is Gradient or not palette.sample(0.5).is_equal_approx(Color(0.5, 0, 0.5, 1)):
        return false
    if not api.register_service("palette", 1, palette):
        return false
    print("EXTERNAL_AUTHOR_PALETTE_OK")
    return true
'''.strip("\n").replace("    ", "\t")), encoding="utf-8")


def test(godot):
    with TemporaryDirectory(prefix="aquarium-external-author-") as temp:
        root = Path(temp)
        env = os.environ.copy()
        archive = root / "sdk.zip"
        run([sys.executable, HERE / "build_sdk.py", archive], root, env)
        repeat = root / "repeat-sdk.zip"
        run([sys.executable, HERE / "build_sdk.py", repeat], root, env)
        assert archive.read_bytes() == repeat.read_bytes(), "SDK archive is not reproducible"
        detached = root / "distribution"
        with ZipFile(archive) as zipped:
            names = zipped.namelist()
            assert not any(Path(name).suffix.lower() in {".pck", ".zip", ".png", ".ogv", ".apk"} or
                           "mod_proof" in Path(name).parts for name in names), "SDK contains a demo or binary"
            zipped.extractall(detached)
        sdk = detached / "tools/mod_sdk"
        assert not (detached / "aquarium-godot").exists()
        project = root / "external project"
        mod_id = "org.external.starter"
        run([sys.executable, sdk / "new_mod.py", "--typed", "--id", mod_id, "--title",
             "External project", project], root, env)
        author_resource(project, mod_id)
        manifest = json.loads((project / "manifest.json").read_text())
        assert manifest["id"] == mod_id
        for source in project.glob("mod_content/**/*.gd"):
            text = source.read_text()
            assert not re.search(r'\bapi\._', text), "fixture accesses private API"
            for path in re.findall(r'(?:load|preload)\(\s*"(res://[^"]+)"', text):
                assert path.startswith("res://mod_content/" + mod_id + "/"), "fixture imports host internals"
        run([godot, "--headless", "--path", project, "--import"], root, env)
        pck = root / "external.pck"
        run([godot, "--headless", "--path", project, "--export-pack", "Mod PCK", pck], root, env)
        package = root / "external.zip"
        run([sys.executable, sdk / "package_mod.py", "--manifest", project / "manifest.json",
             "--pck", pck, "--out", package, "--godot", godot], root, env)
        run([sys.executable, sdk / "test_package.py", "--manifest", project / "manifest.json",
             "--pck", pck, "--godot", godot], root, env)
        game = HERE.parent.parent / "aquarium-godot"
        runtime_env = dict(env, XDG_DATA_HOME=str(root / "player-data"), XDG_CONFIG_HOME=str(root / "player-config"),
                           XDG_CACHE_HOME=str(root / "player-cache"))
        log = run([godot, "--headless", "--path", game, "--script", HERE / "template_test.gd",
                   "--", package], root, runtime_env, "AQUARIUM_SDK_STARTER_OK")
        assert "EXTERNAL_AUTHOR_PALETTE_OK" in log, "newly authored behavior did not execute"
        print("DETACHED_AUTHOR_RUNTIME_OK")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    test(parser.parse_args().godot)
