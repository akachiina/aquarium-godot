"""Exercise the detached localization author workflow without original art or game data."""
import argparse
import json
import os
from pathlib import Path
import struct
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import zlib

from test_detached import run

HERE = Path(__file__).resolve().parent
GAME = HERE.parents[1] / "aquarium-godot"


def ints(*values):
    return struct.pack(f"<{len(values)}i", *values)


def installed_fixture(root):
    # One diagnostic SPM per UI family, sharing an artificial grey square.
    system = root / "system"
    system.mkdir(parents=True)
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    pixels = (b"\0" + bytes((40, 40, 40, 255)) * 16) * 16
    (system / "titlebutton_off.png").write_bytes(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 16, 16, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b""))
    page = ints(1, 1, 16, 16, 0, 0, 16, 16, 0, 0, 0, 0)
    chip = ints(0, 0, 0, 16, 16, 16, 16, 0, 0, 16, 16, 0, 0, 0)
    for name in ("title_button", "config", "save", "backlog", "selectmenu", "messagewindow",
                 "checkwindow", "extramode", "playlist", "systembar"):
        (system / (name + ".spm")).write_bytes(b"SPM VER-2.00\0" + page + chip + ints(1) + b"titlebutton_off.png\0")
    for variant in ("config", "config-en"):
        cfg = root / variant
        cfg.mkdir()
        for table, values in {"configsamplemessage": ["QA", "sample", "timing"],
                              "fontcolor": ["one"], "event": ["", "group", "", "", "example_scene.bin"]}.items():
            (cfg / (table + ".dat")).write_bytes(ints(len(values), *([1] * len(values)))
                                                 + b"".join(v.encode() + b"\0" for v in values))


def test(root, godot):
    game = root / "synthetic-install"
    installed_fixture(game)
    env = dict(os.environ, XDG_CONFIG_HOME=str(root / "config"), XDG_CACHE_HOME=str(root / "cache"))
    run([sys.executable, HERE / "build_sdk.py", root / "sdk.zip"], root, env)
    detached = root / "sdk"
    with ZipFile(root / "sdk.zip") as sdk:
        sdk.extractall(detached)
    sdk = detached / "tools/mod_sdk"
    pair = []
    for script, project in [(sdk, detached / "reader-project"), (HERE, GAME)]:
        inventory = root / (project.name + ".json")
        run([godot, "--headless", "--path", project, "--script", script / "ui_inventory.gd",
             "--", game, inventory, GAME / "installation/original_art"], root, env)
        pair.append(inventory)
    assert pair[0].read_bytes() == pair[1].read_bytes(), "portable inventory differs from checkout"
    inv = json.loads(pair[0].read_text())
    for key in ("save.chapter.example_scene", "config.font_color.1", "aquarium.config.source_language",
                "aquarium.native.title.mod", "installer.INSTALL MENU", "installer.caption.Game Folder"):
        assert key in inv["ui_keys"], f"host contract absent: {key}"
    package, author = root / "fixture.zip", root / "author"
    run([sys.executable, HERE / "pseudo_locale.py", pair[0], author], root, env)
    ledger = json.loads((author / "witnesses.json").read_text())
    assert len(ledger["source_coverage"]) == 10 and len(ledger["witnesses"]) == 20
    assert all(v["occurrences"] == {"en:sampled_source_region": 1, "jp:sampled_source_region": 1}
               for v in ledger["source_coverage"].values())
    run([godot, "--headless", "--path", author, "--import"], root, env)
    run([godot, "--headless", "--path", author, "--export-pack", "Mod PCK", root / "mod.pck"], root, env)
    run([sys.executable, sdk / "package_mod.py", "--manifest", author / "manifest.json", "--pck", root / "mod.pck",
         "--out", package, "--godot", godot], root, env)
    for mode in ("install", "verify", "disabled"):
        out = run([godot, "--headless", "--path", GAME, "--script", "res://tests/mod_pseudo_locale.gd",
                   "--", mode, game, root / "profile", package, author / "witnesses.json"], root,
                  dict(env, XDG_DATA_HOME=str(root / "data")), "Pseudo UI:")
        print(out.split("Pseudo UI:", 1)[1].splitlines()[0])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    with TemporaryDirectory(prefix="aquarium-ui-contracts-") as scratch:
        test(Path(scratch), parser.parse_args().godot)
