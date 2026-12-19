"""Black-box tests for the private packaging helpers; fixtures contain no game art."""
import configparser
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from PIL import Image, ImageDraw
from verify_android_update import ANDROID_ID, ANDROID_CERT, Package, enforce, inspect_apk
from unittest.mock import patch

HERE = Path(__file__).resolve().parent


def run_script(name, *args, check=True):
    # Never pass real signing credentials to these tests.
    env = {k: v for k, v in os.environ.items() if not k.startswith("GODOT_ANDROID_KEYSTORE_")}
    return subprocess.run([sys.executable, str(HERE / name), *map(str, args)], env=env,
                          check=check, capture_output=True, text=True)


class PackagingTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        art = Image.new("RGBA", (256, 256), (245, 135, 170, 255))
        draw = ImageDraw.Draw(art)
        draw.rectangle((10, 10, 246, 246), fill="white")
        draw.ellipse((90, 75, 110, 95), fill="blue")
        self.source = self.root / "source.ico"
        art.save(self.source, sizes=[(16, 16), (32, 32), (256, 256)])
        self.icons = self.root / "icons"
        run_script("prepare_icon.py", self.source, self.icons)

    def stage(self, name):
        path = self.root / name
        path.mkdir()
        (path / "project.godot").write_text('config_version=5\n\n[application]\nconfig/name="internal"\n\n[display]\n')
        return path

    def test_reference_and_mask_geometry(self):
        self.assertEqual(self.source.read_bytes(), (self.icons / "Aquarium.ico").read_bytes())
        with Image.open(self.source) as src, Image.open(self.icons / "icon.png") as base, \
             Image.open(self.icons / "foreground.png") as fg, Image.open(self.icons / "background.png") as bg:
            self.assertEqual(src.convert("RGBA").tobytes(), base.tobytes())
            self.assertEqual(fg.size, (432, 432))
            self.assertEqual(bg.size, fg.size)
            self.assertEqual(bg.getextrema(), tuple((v, v) for v in base.getpixel((128, 0))[:3]))
            x, y, right, bottom = fg.getchannel("A").getbbox()
            side = right - x
            self.assertEqual(side, bottom - y)
            self.assertGreaterEqual(side, 240)
            self.assertEqual(fg.crop((x, y, right, bottom)).tobytes(),
                             base.resize((side, side), Image.Resampling.LANCZOS).tobytes())
            # Reference artwork coordinates: eyes, mascot face, main title.
            for px, py in [(133, 97), (214, 94), (161, 172), (21, 210), (129, 211)]:
                xx, yy = x + side * px / 256, y + side * py / 256
                self.assertLess((xx - 216)**2 + (yy - 216)**2, 132**2)

    def test_actual_cli_for_each_platform(self):
        for target in ("linux", "windows", "web", "ios", "macos"):
            with self.subTest(target=target):
                stage = self.stage(target)
                run_script("prepare_export.py", stage, target, "--icons", self.icons)
                preset = configparser.ConfigParser(interpolation=None)
                preset.read(stage / "export_presets.cfg")
                opt = preset["preset.0.options"]
                if target in ("linux", "windows", "macos", "web"):
                    self.assertIn('config/icon="res://export_app_icon.png"', (stage / "project.godot").read_text())
                    self.assertEqual((stage / "export_app_icon.png").read_bytes(), (self.icons / "icon.png").read_bytes())
                if target in ("ios", "macos"):
                    self.assertEqual(json.loads(opt["application/bundle_identifier"]), "io.github.akachiina.aquarium")
                if target == "ios":
                    self.assertEqual(Path(json.loads(opt["icons/icon_1024x1024"])), self.icons / "icon.png")
                if target == "windows":
                    self.assertEqual(Path(json.loads(opt["application/icon"])), self.icons / "Aquarium.ico")
                if target == "macos":
                    self.assertEqual(json.loads(opt["application/app_category"]), "Games")
                    self.assertEqual(opt["codesign/codesign"], "0")
                if target == "web":
                    self.assertIn('href="aquarium.webmanifest"', json.loads(opt["html/head_include"]))
                    manifest = json.loads((HERE / "aquarium.webmanifest").read_text())
                    self.assertIn("games", manifest["categories"])
                    self.assertEqual(manifest["start_url"], "./index.html")

    def test_no_fallback_signing_or_overwrite(self):
        stage = self.stage("android")
        for channel in ("qa", "android"):
            self.assertNotEqual(run_script("prepare_export.py", stage, channel,
                                          "--version-code", 33, "--version-name", "0.33.0", check=False).returncode, 0)
        self.assertFalse((stage / "export_presets.cfg").exists())
        linked = self.stage("linked")
        original = linked / "project.godot"
        original.unlink()
        os.link(stage / "project.godot", original)
        prior = (stage / "project.godot").read_bytes()
        self.assertNotEqual(run_script("prepare_export.py", linked, "linux", "--icons", self.icons,
                                       check=False).returncode, 0)
        self.assertEqual(prior, (stage / "project.godot").read_bytes())
        original.unlink()
        run_script("prepare_export.py", stage, "linux", "--icons", self.icons)
        prior = (stage / "project.godot").read_bytes()
        self.assertNotEqual(run_script("prepare_export.py", stage, "linux", "--icons", self.icons,
                                       check=False).returncode, 0)
        self.assertEqual(prior, (stage / "project.godot").read_bytes())


class AndroidIdentityTests(unittest.TestCase):
    def test_exact_identity_and_signer(self):
        enforce(Package(ANDROID_ID, 33, ANDROID_CERT))
        for wrong in (Package("org.akachiina.aquarium.qa32", 33, ANDROID_CERT),
                      Package(ANDROID_ID, 33, "0" * 64)):
            with self.assertRaises(ValueError):
                enforce(wrong)

    def test_predecessor_is_required_except_canonical_v32(self):
        for flags in (("--expected-version-code", 34),
                      ("--expected-version-code", 34, "--first-install")):
            result = run_script("verify_android_update.py", "unused.apk", *flags, check=False)
            self.assertEqual(result.returncode, 2)
            self.assertIn("previously delivered APK" if len(flags) == 2 else "exclusive to", result.stderr)

    def test_compiled_metadata_and_extra_signer_rejected(self):
        with tempfile.NamedTemporaryFile() as apk:
            one = f"Signer #1 certificate SHA-256 digest: {ANDROID_CERT}\n"
            manifest = f"package: name='{ANDROID_ID}' versionCode='33' versionName='irrelevant'\n"
            with patch("verify_android_update.tool_output", side_effect=[one, manifest]):
                self.assertEqual(inspect_apk(apk.name, "apksigner", "aapt2"), Package(ANDROID_ID, 33, ANDROID_CERT))
            with patch("verify_android_update.tool_output", return_value=one + one.replace("#1", "#2")):
                with self.assertRaises(ValueError):
                    inspect_apk(apk.name, "apksigner", "aapt2")


if __name__ == "__main__":
    unittest.main()
