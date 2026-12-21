"""Generate one export preset in a disposable copy, not in the development checkout."""
import argparse
import json
from pathlib import Path
import os
import re
import shutil

from verify_android_update import ANDROID_ID, ANDROID_CERT, FIRST_CODE, MAX_CODE, enforce, fingerprint, inspect_apk, tool_output

APP_ID = ANDROID_ID
NAME = "#AQUARIUM"
TARGETS = {
    "android": ("Android", "Aquarium.apk"),
    "windows": ("Windows Desktop", "Aquarium.exe"), "linux": ("Linux", "aquarium"),
    "macos": ("macOS", "Aquarium.app"), "ios": ("iOS", "Aquarium.xcodeproj"),
    "web": ("Web", "index.html"),
}
def render(target, icons, version_code=None, version_name=None, bundled_mods=False):
    platform, filename = TARGETS[target]
    options = {}
    exclude = "tests/*,tools/*"
    if target == "android":
        exclude += ",addons/godot-vlc/bin/win-x64/*,addons/godot-vlc/bin/linux-x64/*"
        options.update({
            "gradle_build/use_gradle_build": False, "permissions/vibrate": True, "architectures/armeabi-v7a": False,
            "architectures/arm64-v8a": True, "architectures/x86": False, "architectures/x86_64": False,
            "package/unique_name": ANDROID_ID,
            "package/name": NAME, "package/signed": False,
            # Godot enum index, not Android's compiled CATEGORY_GAME (0).
            "package/app_category": 2,
            "version/code": version_code, "version/name": version_name,
        })
        if icons:
            for option, file in [("main_192x192","icon.png"), ("adaptive_foreground_432x432","foreground.png"), ("adaptive_background_432x432","background.png")]:
                options["launcher_icons/" + option] = str(icons / file)
    elif target in ("macos","ios"):
        options["application/bundle_identifier"] = APP_ID
        if target == "macos":
            options["application/app_category"] = "Games"
            # Localize the unsigned bundle before the owner's signing step.
            options["codesign/codesign"] = 0
        if icons:
            options["application/icon" if target == "macos" else "icons/icon_1024x1024"] = str(icons / "icon.png")
    elif target == "linux":
        # Matches the Linux VLC library shipped with this project.
        options["binary_format/architecture"] = "x86_64"
    elif target == "windows":
        options.update({"application/product_name": NAME, "application/file_description": NAME})
        if icons:
            icon = icons / "Aquarium.ico"
            options["application/icon"] = str(icon if icon.exists() else icons / "icon.png")
    elif target == "web":
        options["html/head_include"] = """<link rel="manifest" href="aquarium.webmanifest">
<script>document.addEventListener('DOMContentLoaded',()=>{document.title=/^ja(?:-|$)/i.test(navigator.language)?'#あくありうむ。':'#AQUARIUM'});</script>"""
    head = {"name": platform, "platform": platform,
            "export_path": "../" + filename, "runnable": False, "export_filter": "all_resources",
            "include_filter": "*.spm,*.json,*.csv,*.bin,*.txt,*.png,*.ogg,*.tsv,*.dat", "exclude_filter": exclude}
    if bundled_mods:
        head["include_filter"] += ",bundled_mods/*.zip"
    def section(fields):
        return "".join(f"{key}={json.dumps(value, ensure_ascii=False)}\n" for key,value in fields.items())
    return "[preset.0]\n" + section(head) + "\n[preset.0.options]\n" + section(options)

def stage_window_icon(project, icon):
    """The desktop window and Web favicon read the project icon (a res:// path)."""
    settings = project / "project.godot"
    if settings.is_symlink() or settings.stat().st_nlink != 1:
        raise ValueError("stage must own its project.godot, not link to another checkout")
    prior = settings.read_text()
    section = re.search(r"(?ms)^\[application\][^\S\n]*\n(.*?)(?=^\[|\Z)", prior)
    if not section:
        raise ValueError("missing application section")
    resource = "export_app_icon.png"
    entry = f'config/icon="res://{resource}"'
    body, changed = re.subn(r"(?m)^config/icon=.*$", entry, section[1])
    if not changed:
        body = entry + "\n" + body
    # This file belongs only in the explicitly private, disposable stage.
    with icon.open("rb") as src, (project / resource).open("xb") as dst:
        shutil.copyfileobj(src, dst)
    settings.write_text(prior[:section.start(1)] + body + prior[section.end(1):])


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("project", type=Path)
    p.add_argument("target", choices=TARGETS)
    p.add_argument("--icons", type=Path, help="Private external directory produced by prepare_icon.py")
    p.add_argument("--bundled-mod", type=Path, action="append", default=[],
                   help="Include a separately built mod ZIP, installed disabled on first boot")
    p.add_argument("--version-code", type=int, help="Explicit Android versionCode")
    p.add_argument("--version-name", help="Explicit Android versionName")
    p.add_argument("--android-offline-previous", type=Path,
                   help="Build unsigned for owner-side signing; verify this prior signed APK first")
    p.add_argument("--apksigner", default="apksigner")
    p.add_argument("--aapt2", default="aapt2")
    args = p.parse_args()
    if args.android_offline_previous and args.target != "android":
        p.error("--android-offline-previous only applies to Android")
    if not (args.project/"project.godot").is_file() or args.project.resolve().is_relative_to(Path(__file__).resolve().parents[1]):
        p.error("stage a disposable project copy outside the checkout")
    if args.target == "android":
        if not args.version_code or not FIRST_CODE <= args.version_code <= MAX_CODE or not (
                args.version_name and args.version_name.strip()):
            p.error(f"Android export requires an explicit versionCode >= {FIRST_CODE} and versionName")
        if args.android_offline_previous:
            try:
                previous = inspect_apk(args.android_offline_previous, args.apksigner, args.aapt2)
                enforce(previous)
                if not FIRST_CODE <= previous.code < args.version_code:
                    raise ValueError("versionCode must exceed the prior signed APK")
            except (OSError, ValueError) as error:
                p.error(str(error))
        else:
            prefix = "GODOT_ANDROID_KEYSTORE_RELEASE_"
            path, alias, password = (os.environ.get(prefix + suffix) for suffix in ("PATH", "USER", "PASSWORD"))
            if not path or not Path(path).is_file() or not alias or not password:
                p.error("the existing app release keystore, alias and password are required; no fallback")
            try:
                info = tool_output("keytool", "-J-Duser.language=en", "-J-Duser.country=US",
                                   "-list", "-v", "-keystore", str(Path(path).resolve()), "-alias", alias,
                                   "-storepass:env", prefix + "PASSWORD")
                digest = re.findall(r"(?m)^\s*SHA256:\s*([a-fA-F0-9:]+)\s*$", info)
                if "Entry type: PrivateKeyEntry" not in info or not digest or fingerprint(digest[0].replace(":", "")) != ANDROID_CERT:
                    raise ValueError("signing key does not match the pinned app certificate")
            except (OSError, ValueError) as error:
                p.error(str(error))
    icons = args.icons.resolve() if args.icons else None
    if icons and not all((icons/n).is_file() for n in ("icon.png","background.png","foreground.png")):
        p.error("missing prepared private icon files")
    if (args.project / "export_presets.cfg").exists():
        p.error("stage already contains an export preset")
    if icons and args.target in ("windows", "linux", "macos", "web"):
        stage_window_icon(args.project, icons / "icon.png")
    seen = set()
    for package in args.bundled_mod:
        if not package.is_file() or package.suffix != ".zip" or package.name in seen:
            p.error("--bundled-mod must be a unique packaged mod ZIP")
        seen.add(package.name)
    if seen:
        bundled = args.project / "bundled_mods"
        bundled.mkdir()
        for package in args.bundled_mod:
            with package.open("rb") as source, (bundled / package.name).open("xb") as destination:
                shutil.copyfileobj(source, destination)
    with (args.project/"export_presets.cfg").open("x") as f:
        f.write(render(args.target, icons, args.version_code, args.version_name, bool(seen)))

if __name__ == "__main__":
    main()
