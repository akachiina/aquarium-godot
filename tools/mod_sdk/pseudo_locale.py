#!/usr/bin/env python3
"""Generate an external, non-translating QA locale from a local UI inventory.

Never reads original pixels. The generated patch draws a small synthetic Q;
it tests addressing/composition, not whether a whole label fits a translation.
"""
import argparse
import json
from pathlib import Path
import struct
import zlib

ID = "org.example.pseudo-ui"
# Group actual SPM names by the screens consuming them. Exclude unrelated
# narrative effects, optional unreachable replay and actor sprite atlases.
GROUPS = {
    "title": "title_button titlebar",
    "config": "config tabbar command keyboardbutton soundbar",
    "save-load": "save",
    "backlog": "backlog",
    "choices": "selectmenu",
    "dialogue": "messagewindow controlbar quickconfigbar",
    "confirmations": "checkwindow",
    "bonus-cg": "extramode extramodebutton extramodetabbutton slideshowbar",
    "bonus-music": "playlist bgmtitle",
    "common": "systembar systemmenu helpchip",
}
DYNAMIC = {
    "config.sample.game": "QA game", "config.sample.text.1": "QA timing",
    "save.empty": "QA empty", "aquarium.error.save.suspend_kept": "QA preserved", "aquarium.native.title.start": "QA start",
    "gallery.event.0.title": "QA event", "music.track.0.title": "QA track",
    "config.font_color.1": "QA tint", "config.assignment.help.28": "QA action",
    "story.returned_previous_choice": "QA previous",
    "aquarium.error.opening_menu": "QA opening", "aquarium.error.story_load": "QA story",
    "aquarium.error.save_load": "QA save", "aquarium.error.title_repair": "QA repair",
    "installer.Choose folder": "QA folder", "aquarium.mod_menu.title": "QA mods",
    "aquarium.mod_menu.package_count": "QA packs %d",
    "aquarium.mod_menu.keep_original": "QA original", "aquarium.mod_menu.clear_decision": "QA clear",
    "aquarium.mod_menu.disable_operation": "QA disable %s", "aquarium.mod_menu.enable_operation": "QA enable %s",
    "aquarium.mod_menu.play_composition": "QA composition", "aquarium.mod_menu.conflict_same_point": "QA conflict",
    "aquarium.mod_menu.resolve_before_play": "QA resolve",
}

def marker():
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = ("01111100", "11000110", "11000110", "11000110",
            "11010110", "11001110", "01111110", "00000011")
    data = b"".join(b"\x00" + b"".join(bytes((17, 209, 87, 255) if v == "1" else (79, 21, 167, 255))
                                            for v in row) for row in rows)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 8, 8, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(data)) + chunk(b"IEND", b""))

def generate(inventory, target):
    target.mkdir(parents=True, exist_ok=False)
    catalog = inventory["images"]
    sheets, witnesses, skipped = {}, [], {}
    for group, names in GROUPS.items():
        for name in names.split():
            spm = "system/" + name + ".spm"
            for page in inventory["spm"].get(spm, {}).get("pages", []):
                for chip in page["chips"]:
                    r = chip["source_rect"]
                    if min(r[2:]) < 8:
                        continue
                    x, y = r[0] + (r[2]-8)//2, r[1] + (r[3]-8)//2
                    for lang, image in chip.get("localized_candidates", {}).items():
                        if image["status"] != "bounds_match":
                            skipped[image["status"]] = skipped.get(image["status"], 0) + 1
                            continue
                        key = image["id"]
                        locations = sheets.setdefault(key, [])
                        # Reuse a stamp inside this chip regardless of overlaps
                        # between SPM pages or alternate language aliases.
                        existing = next(((a,b) for a,b in locations if
                            r[0]<=a and r[1]<=b and a+8<=r[0]+r[2] and b+8<=r[1]+r[3]), None)
                        if existing:
                            pos = existing
                        elif len(locations) >= 256 or any(abs(x-a)<8 and abs(y-b)<8 for a,b in locations):
                            skipped["overlap_or_limit"] = skipped.get("overlap_or_limit",0)+1
                            continue
                        else:
                            pos = (x,y)
                            locations.append(pos)
                        if chip is page["chips"][-1] and not any(
                                w["group"] == group and w["language"] == lang for w in witnesses):
                            witnesses.append(dict(group=group, language=lang, spm=spm, page=page["page"],
                                chip=chip["chip"], key=key, marker=pos))
    # Count addressable regions separately from what this marker experiment
    # actually exercised. A valid rectangle is not proof of use or text fit.
    native_sheets = {f"system/{name}.spm" for group in GROUPS.values() for name in group.split()}
    catalog_counts = {}
    for spm, parsed in inventory["spm"].items():
        if spm not in native_sheets:
            continue
        counts = {}
        for page in parsed.get("pages", []):
            for chip in page["chips"]:
                for lang in ("en", "jp"):
                    image = chip.get("localized_candidates", {}).get(lang, {})
                    status = image.get("status", chip.get("status", "unknown"))
                    if status == "bounds_match":
                        x, y, w, h = chip["source_rect"]
                        addressed = any(x <= a and y <= b and a+8 <= x+w and b+8 <= y+h
                                        for a,b in sheets.get(image["id"], ()))
                        status = "sampled_source_region" if addressed else "bounds_match_unsampled"
                    key = lang + ":" + status
                    counts[key] = counts.get(key, 0) + 1
        catalog_counts[spm] = dict(status=parsed["status"], occurrences=counts)
    # Include direct (non-SPM) English counterparts and native installer art.
    for key, meta in catalog.items():
        if key.startswith(("original:system-en/", "port:installer/", "original:visual/")) and key not in sheets:
            w,h = meta.get("size",(0,0))
            if min(w,h)>=8: sheets[key] = [((w-8)//2,(h-8)//2)]
    if not witnesses:
        raise ValueError("No matching interface pages; generate a local inventory first")
    entry_dir = target / "mod_content" / ID
    entry_dir.mkdir(parents=True)
    (entry_dir / "q.png").write_bytes(marker())
    manifest = dict(format=1,id=ID,title="Synthetic UI coverage",description="Local QA only.",
                    version="1.0.0",api="0.4",entry="entry.gd",dependencies=[])
    (target/"manifest.json").write_text(json.dumps(manifest)+"\n")
    # Each element is JSON of simple string/int/array values, valid GDScript.
    rows = [[k, catalog[k]["sha256"], v] for k,v in sorted(sheets.items())]
    messages = {key: ("QA%04d " % i) + " ".join(tokens)
                for i, (key, tokens) in enumerate(sorted(inventory.get("ui_keys", {}).items()))}
    messages.update(DYNAMIC)
    entry = """extends RefCounted
func activate(api) -> bool:
	if not api.register_locale("qaa-probe", "QA probe", %s, {}):
		return false
	for sheet: Array in %s:
		var edits := []
		for p: Array in sheet[2]:
			edits.append({"rect": Rect2i(p[0], p[1], 8, 8), "mode": "replace", "resource":"q.png"})
		if not api.register_ui_regions("qaa-probe", sheet[0], sheet[1], edits):
			return false
	return true
""" % (json.dumps(messages, ensure_ascii=False, indent=1),json.dumps(rows,indent=1))
    (entry_dir/"entry.gd").write_text(entry)
    (target/"project.godot").write_text('config_version=5\n[application]\nconfig/name="Synthetic locale"\n[rendering]\nrenderer/rendering_method="gl_compatibility"\n')
    root='res://mod_content/'+ID+'/'
    (target/"export_presets.cfg").write_text('[preset.0]\nname="Mod PCK"\nplatform="Linux"\nexport_filter="resources"\nexport_files=PackedStringArray("'+root+'entry.gd", "'+root+'q.png")\nscript_export_mode=2\n[preset.0.options]\nbinary_format/architecture="x86_64"\n')
    (target/"witnesses.json").write_text(json.dumps(dict(sheets=sheets,witnesses=witnesses,messages=messages,skipped=skipped,source_coverage=catalog_counts,
        other_spm_not_sampled=sorted(set(inventory["spm"]) - native_sheets))))
    print(f"{len(messages)} synthetic messages, {len(sheets)} sheets, {sum(map(len,sheets.values()))} regions, {len(witnesses)} render witnesses; skipped: {skipped}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inventory", type=Path)
    parser.add_argument("new_project", type=Path)
    args = parser.parse_args()
    generate(json.loads(args.inventory.read_text()), args.new_project)
