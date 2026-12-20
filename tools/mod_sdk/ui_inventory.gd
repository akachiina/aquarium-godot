extends SceneTree
## Local catalog for the UI region author. Filename IDs only, not semantic labels.

const Reader := preload("res://presentation/spm_reader.gd")
const Installer := preload("res://installation/ui/installer_art.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Manifest := preload("res://mods/mod_manifest.gd")
const Table := preload("res://config/button_table.gd")
const UiLocale := preload("res://presentation/ui_locale.gd")
const PortStrings := preload("res://installation/ui/port_strings.gd")
const FAMILIES := ["system", "system-en", "config", "config-en"]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [2, 3] or not args[0].is_absolute_path() or not DirAccess.dir_exists_absolute(args[0]):
		_fail("Usage: -- ABSOLUTE_DISPOSABLE_INSTALL_DIR NEW_OUTPUT.json [LOCAL_INSTALLER_ART_DIR]")
		return
	var destination := args[1]
	if not destination.is_absolute_path() or FileAccess.file_exists(destination) or not destination.ends_with(".json"):
		_fail("Pass a new absolute .json destination.")
		return
	var art: String = args[2] if args.size() == 3 else Installer.DIR
	if args.size() == 3 and (not art.is_absolute_path() or not DirAccess.dir_exists_absolute(art)):
		_fail("The optional installer art directory must exist.")
		return
	var report := inventory(args[0], art)
	var out := FileAccess.open(destination, FileAccess.WRITE)
	if out == null or not out.store_string(JSON.stringify(report, "\t") + "\n"):
		_fail("Could not write UI inventory.")
		return
	out.close()
	quit()

static func inventory(root: String, installer_dir: String) -> Dictionary:
	var report := {"format": 1, "images": {}, "spm": {}, "ui_keys": _ui_keys(root)}
	var sheets: Dictionary = report.images
	for family: String in FAMILIES:
		var folder := root.path_join(family)
		for leaf: String in _files(folder):
			if Manifest.relative_path(leaf) and leaf.ends_with(".png"):
				sheets["original:" + family + "/" + leaf] = _png(folder.path_join(leaf))
	for path: String in Assets.UI_VISUALS:
		if FileAccess.file_exists(root.path_join(path)):
			sheets["original:" + path] = _png(root.path_join(path))
	for leaf: String in _files(installer_dir):
		if Manifest.relative_path(leaf) and leaf.ends_with(".png"):
			sheets["port:installer/" + leaf] = _png(installer_dir.path_join(leaf))
	for alias: String in Assets.PATHS:
		var canonical := "original:" + str(Assets.PATHS[alias])
		if sheets.has(canonical):
			if not sheets[canonical].has("aliases"):
				sheets[canonical].aliases = []
			sheets[canonical].aliases.append("original:" + alias)
	var english := DirAccess.dir_exists_absolute(root.path_join("config-en"))
	for family: String in FAMILIES:
		var folder := root.path_join(family)
		for leaf: String in _files(folder):
			if not Manifest.relative_path(leaf) or not leaf.ends_with(".spm"):
				continue
			report.spm[family + "/" + leaf] = _spm(Reader.new().read(folder.path_join(leaf)), sheets, english)
	return report

## Listing the message identifier and format tokens is sufficient for a
## validation language; never copy installed text or dialogue into the SDK.
static func _ui_keys(root: String) -> Dictionary:
	var result := {}
	var formats := RegEx.create_from_string("%(?:%|[-+ #0]*[0-9]*(?:\\.[0-9]+)?[sdiouxXfFeEgGcv])")
	for suffix in ["english", "japanese"]:
		var path := root.path_join("language/nexas_%s.lngt" % suffix)
		if not FileAccess.file_exists(path):
			continue
		for line: String in FileAccess.get_file_as_string(path).split("\n"):
			var fields := line.split(":", true, 1)
			if fields.size() != 2 or not fields[0].begins_with("MSG_"):
				continue
			var value: Variant = JSON.parse_string(fields[1].strip_edges())
			if value is String:
				result[fields[0].strip_edges()] = _format_signature(formats, value)
	# The same generated list of IDs and format tokens ships with the
	# detached SDK, without copying the original UI or its fallback text.
	var literals: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://presentation/native_message_keys.json"))
	result.merge(literals)
	for action in ["start", "continue", "extra", "config", "bonus", "end", "mod"]:
		result["aquarium.native.title." + action] = []
	for where in ["card", "sidebar"]:
		for operation in ["lock", "unlock"]:
			result["save.help.%s.%s" % [where, operation]] = []
	for family: String in ["config", "config-en"]:
		var colors := Table.new().load_table(root.path_join(family + "/fontcolor.dat"))
		for row: int in colors.get("rows", []).size():
			result["config.font_color.%d" % (row + 1)] = []
		var events := Table.new().load_table(root.path_join(family + "/event.dat"))
		for row: Array in events.get("rows", []):
			if row.size() > 4:
				var scene := str(row[4]).get_basename().to_lower().trim_suffix("_en")
				if not scene.is_empty():
					result["save.chapter." + scene] = []
	for failure: String in UiLocale.SAVE_ERRORS:
		result["aquarium.error.save." + str(UiLocale.SAVE_ERRORS[failure])] = _format_signature(formats, failure)
	for heading in ["Game Folder", "Language", "Install"]:
		result["installer.caption." + heading] = []
	for key: String in PortStrings.all_ids():
		result["installer." + key] = _format_signature(formats, key)
	for source in [["bgm", "music.track.%d.title"], ["event", "gallery.event.%d.title"],
			["button", "aquarium.native.config.help.%d"]]:
		var table := Table.new().load_table(root.path_join("config/%s.dat" % source[0]))
		for row: int in table.get("rows", []).size():
			result[source[1] % row] = []
	for command in range(1,29):
		result["config.assignment.help.%d" % command] = []
	for sample in range(1,6):
		result["config.sample.text.%d" % sample] = []
	return result

static func _format_signature(formats: RegEx, source: String) -> Array:
	return formats.search_all(source).map(func(hit: RegExMatch): return hit.get_string())

static func _files(path: String) -> PackedStringArray:
	return DirAccess.get_files_at(path) if DirAccess.dir_exists_absolute(path) else PackedStringArray()

static func _png(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"status": "unreadable"}
	var bytes := file.get_buffer(24)
	if bytes.size() != 24 or bytes.slice(0, 8).hex_encode() != "89504e470d0a1a0a" \
			or bytes.slice(12, 16).get_string_from_ascii() != "IHDR":
		return {"status": "unrecognized_header"}
	var w := _be32(bytes, 16)
	var h := _be32(bytes, 20)
	if w < 1 or h < 1 or w > 0x7fffffff or h > 0x7fffffff:
		return {"status": "invalid_dimensions"}
	var digest := FileAccess.get_sha256(path)
	if digest.is_empty():
		return {"status": "unreadable"}
	return {"status": "header_identified", "size": [w, h], "sha256": digest}

static func _be32(bytes: PackedByteArray, offset: int) -> int:
	return (int(bytes[offset]) << 24) | (int(bytes[offset + 1]) << 16) \
		| (int(bytes[offset + 2]) << 8) | int(bytes[offset + 3])

static func _spm(parsed: Dictionary, sheets: Dictionary, english: bool) -> Dictionary:
	if not parsed.get("ok", false):
		return {"status": "unidentified", "error_code": parsed.get("error", {}).get("code", "unknown")}
	var entries: Array = []
	var names: Array = parsed.images
	for page: Dictionary in parsed.pages:
		var chips: Array = []
		for index: int in range(page.chips.size()):
			var chip: Dictionary = page.chips[index]
			var image_index: int = chip.image_index
			var result := {"chip": index, "image_index": image_index, "source_rect": chip.src_rect}
			if image_index < 0 or image_index >= names.size():
				result.status = "unidentified_image_index"
			else:
				var name := str(names[image_index]).to_lower()
				if not Manifest.relative_path(name) or "/" in name:
					result.status = "unidentified_image_name"
				else:
					if name.get_extension().is_empty():
						name += ".png"
					result.status = "filename_only"
					result.image_leaf = name
					var base := "original:system/" + name
					var variant := "original:system-en/" + name
					var en := variant if english and sheets.has(variant) else base
					result.localized_candidates = {
						"jp": _bounds(base, chip.src_rect, sheets),
						"en": _bounds(en, chip.src_rect, sheets),
					}
			chips.append(result)
		entries.append({"page": page.index, "chips": chips})
	return {"status": "decoded", "version": parsed.version, "pages": entries}

static func _bounds(id: String, rect: Array, sheets: Dictionary) -> Dictionary:
	var sheet: Dictionary = sheets.get(id, {})
	if sheet.is_empty():
		return {"status": "missing"}
	if not sheet.has("size"):
		return {"status": "unidentified", "id": id}
	var dimensions: Array = sheet.size
	var bounded: bool = rect[0] >= 0 and rect[1] >= 0 and rect[2] > 0 and rect[3] > 0 \
		and rect[0] + rect[2] <= dimensions[0] and rect[1] + rect[3] <= dimensions[1]
	return {"status": "bounds_match" if bounded else "outside_image", "id": id}

func _fail(message: String) -> void:
	printerr(message)
	quit(2)
