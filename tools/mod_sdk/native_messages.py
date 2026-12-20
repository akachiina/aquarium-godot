"""Catalog the literal host UI contracts without redistributing source text."""
import argparse
import json
from pathlib import Path
import re

GAME = Path(__file__).resolve().parents[2] / "aquarium-godot"
DATA = GAME / "presentation/native_message_keys.json"
TOKEN = re.compile(r"%(?:%|[-+ #0]*[0-9]*(?:\.[0-9]+)?[sdiouxXfFeEgGcv])")
LITERAL = r'"([^"\n]+)"'
MENU = re.compile(r'_localized\(\s*' + LITERAL + r',\s*(?:tr\()?'
                  + r'"((?:\\.|[^"\\])*)"')
CALL = re.compile(r'\b(?:Mod)?UiLocale\.(?:text|template)\(\s*' + LITERAL + r'\s*,')
FALLBACK = re.compile(r'\s*(?:tr\()?"((?:\\.|[^"\\])*)"')


def collect():
    result = {}
    for source in sorted(GAME.glob("*/*.gd")) + sorted(GAME.glob("*/*/*.gd")):
        if source.relative_to(GAME).parts[0] == "tests":
            continue
        text = source.read_text(encoding="utf-8")
        for hit in CALL.finditer(text):
            fallback = FALLBACK.match(text, hit.end())
            result[hit[1]] = TOKEN.findall(fallback[1]) if fallback else []
        if source.relative_to(GAME).as_posix() == "mods/ui/mod_menu.gd":
            for key, fallback in MENU.findall(text):
                result["aquarium.mod_menu." + key] = TOKEN.findall(fallback)
        elif source.relative_to(GAME).as_posix() == "mods/ui/mod_locale_picker.gd":
            for key, fallback in re.findall(r'_text\(\s*' + LITERAL + r',\s*tr\(' + LITERAL, text):
                result["aquarium.config." + key] = TOKEN.findall(fallback)
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    encoded = json.dumps(collect(), indent=1, sort_keys=True) + "\n"
    if args.check:
        if DATA.read_text() != encoded:
            raise SystemExit("Native key catalog stale: run tools/mod_sdk/native_messages.py")
    else:
        DATA.write_text(encoded)
