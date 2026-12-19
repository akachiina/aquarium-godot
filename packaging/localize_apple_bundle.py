"""Localize an unsigned exported application before the owner's normal signing step."""
import argparse
import json
from pathlib import Path
import plistlib
import re

NAMES = {"en": "#AQUARIUM", "ja": "#あくありうむ。"}
APP_ID = "io.github.akachiina.aquarium"

def localize(bundle):
    contents = bundle / "Contents"
    root = contents if (contents / "Info.plist").is_file() else bundle
    if (root / "_CodeSignature").exists():
        raise ValueError("refusing to change a signed bundle; run before CodeSign")
    path = root / "Info.plist"
    raw = path.read_bytes()
    data = plistlib.loads(raw)
    if data.get("CFBundleIdentifier") != APP_ID:
        raise ValueError("unexpected bundle ID")
    data["CFBundleDisplayName"] = NAMES["en"]
    data["CFBundleDevelopmentRegion"] = "en"
    data["CFBundleLocalizations"] = list(dict.fromkeys([*data.get("CFBundleLocalizations", []), *NAMES]))
    fmt = plistlib.FMT_BINARY if raw.startswith(b"bplist") else plistlib.FMT_XML
    resources = root / "Resources" if root == contents else root
    staged = []
    for locale, name in NAMES.items():
        strings = resources / (locale + ".lproj") / "InfoPlist.strings"
        prior = strings.read_bytes() if strings.exists() else b""
        encoding = "utf-16" if prior.startswith((b"\xff\xfe",b"\xfe\xff")) else "utf-8"
        text = prior.decode(encoding)
        # Godot emits one statement per line. Keep unrelated privacy declarations.
        pattern = r'(?m)^\s*"?CFBundleDisplayName"?\s*=\s*"(?:\\.|[^"\\])*"\s*;'
        text, count = re.subn(pattern, "CFBundleDisplayName = " + json.dumps(name, ensure_ascii=False) + ";", text)
        if not count:
            if "CFBundleDisplayName" in text:
                raise ValueError(f"unrecognized existing display-name syntax: {locale}")
            text += "\nCFBundleDisplayName = " + json.dumps(name, ensure_ascii=False) + ";\n"
        staged.append((strings, text.encode(encoding)))
    for strings, new in staged:
        strings.parent.mkdir(parents=True, exist_ok=True)
        strings.write_bytes(new)
    path.write_bytes(plistlib.dumps(data, fmt=fmt, sort_keys=False))

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("unsigned_app", type=Path)
    localize(parser.parse_args().unsigned_app)
