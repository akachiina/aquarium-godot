"""Run against a freshly exported synthetic PCK and its manifest."""
import argparse
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile, ZIP_STORED
import zlib

HERE = Path(__file__).resolve().parent


def chunk(tag, data):
    body = tag + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))


def tiny_icon():
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes((0, 245, 135, 170, 255)))) + chunk(b"IEND", b""))


class PackageTest(unittest.TestCase):
    def test_archive_round_trip(self):
        with TemporaryDirectory() as work:
            root = Path(work)
            icon = root / "test-icon.png"
            icon.write_bytes(tiny_icon())

            def build(name, manifest=ARGS.manifest, extra=()):
                return subprocess.run(
                    [sys.executable, str(HERE / "package_mod.py"), "--manifest", str(manifest),
                     "--pck", str(ARGS.pck), "--out", str(root / name), "--godot", ARGS.godot, *extra],
                    capture_output=True, text=True, timeout=60)

            positive = build("test.zip")
            self.assertEqual(positive.returncode, 0, positive.stderr)
            self.assertEqual(build("repeat.zip").returncode, 0)
            original = (root / "test.zip").read_bytes()
            self.assertEqual(original, (root / "repeat.zip").read_bytes())
            self.assertNotEqual(build("test.zip").returncode, 0)
            self.assertEqual((root / "test.zip").read_bytes(), original)

            with_icon = build("icon.zip", extra=("--icon", str(icon)))
            self.assertEqual(with_icon.returncode, 0, with_icon.stderr)
            with ZipFile(root / "icon.zip") as z:
                self.assertEqual(z.namelist(), ["manifest.json", "content.pck", "icon.png"])
                self.assertTrue(all(member.compress_type == ZIP_STORED for member in z.infolist()))

            rejected = root / "bad.json"
            rejected.write_text(ARGS.manifest.read_text(encoding="utf-8").replace("entry.gd", "missing.gd"),
                                encoding="utf-8")
            self.assertNotEqual(build("bad.zip", rejected).returncode, 0)
            self.assertFalse((root / "bad.zip").exists())
            icon.write_bytes(b"not a PNG")
            self.assertNotEqual(build("bad-icon.zip", extra=("--icon", str(icon))).returncode, 0)
            self.assertFalse((root / "bad-icon.zip").exists())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--pck", type=Path, required=True)
    parser.add_argument("--godot", default="godot")
    ARGS = parser.parse_args()
    unittest.main(argv=[__file__])
