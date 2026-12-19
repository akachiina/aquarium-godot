extends RefCounted
## CONFIG's story font. The original remains usable without any host fonts.

const UiFont := preload("res://presentation/ui_font.gd")
const LEGACY_FAMILIES := ["", "sans-serif", "serif", "monospace"]
const NAME_FIELDS := ["family_name", "typographic_family_name", "full_name", "full_name_macos", "weight_width_slope_family_name"]
const PREFERRED_WEIGHT := 900 # CreateFontW in FUN_0067d740; never changes the original FontFile.

static var _last_family := ""
static var _last_font: FontFile


static func requested_family(settings: Object) -> String:
	var legacy := posmod(int(settings.value("text_font", 0)), LEGACY_FAMILIES.size())
	return str(settings.value("text_font_family", LEGACY_FAMILIES[legacy])).strip_edges()


## The empty entry represents the original face from the player's own installation.
static func families(root: String) -> PackedStringArray:
	var names := PackedStringArray([""])
	var seen := _font_names(UiFont.menu_font(root))
	seen[""] = true
	for supplied: String in OS.get_system_fonts():
		var name := supplied.strip_edges()
		var key := name.to_lower()
		if name.begins_with("@") or seen.has(key):
			continue
		seen[key] = true
		names.append(name)
	names.sort()
	return names


static func resolve(root: String, family: String) -> FontFile:
	return resolve_for(UiFont.menu_font(root), family)


static func resolve_for(original: FontFile, family: String) -> FontFile:
	var name := family.strip_edges()
	if name.is_empty() or name.begins_with("@") or _font_names(original).has(name.to_lower()):
		return original
	var key := name.to_lower()
	if key != _last_family:
		_last_family = key
		_last_font = _load_face(OS.get_system_font_path(name, PREFERRED_WEIGHT), name)
	return original if _last_font == null else _last_font


## Resolving an OS path is not proof of identity. Check each TTC member on its own RID.
static func _load_face(path: String, family: String) -> FontFile:
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var font := FontFile.new()
	if font.load_dynamic_font(path) != OK:
		return null
	var requested := family.to_lower()
	var generic := requested in LEGACY_FAMILIES and not requested.is_empty()
	var best: FontFile
	var best_distance := 1 << 30
	for index in font.get_face_count():
		var face := font
		if index > 0:
			# Set the index before the data: metadata cached for face 0 survives changing its RID.
			face = FontFile.new()
			face.set_face_index(0, index)
			face.data = font.data
		if not generic and not _font_names(face).has(requested):
			continue
		var style := face.get_font_style()
		var distance := absi(face.get_font_weight() - PREFERRED_WEIGHT)
		if style & TextServer.FONT_ITALIC:
			distance += 1000
		if requested == "monospace" and not (style & TextServer.FONT_FIXED_WIDTH):
			distance += 1000
		if distance < best_distance:
			best_distance = distance
			best = face
	if best != null:
		best.allow_system_fallback = false # The narrative raster chooses a fallback per glyph.
	return best


static func _font_names(font: FontFile) -> Dictionary:
	var names := {}
	if font == null:
		return names
	names[font.get_font_name().strip_edges().to_lower()] = true
	for localized: Dictionary in font.get_ot_name_strings().values():
		for field: String in NAME_FIELDS:
			var name := str(localized.get(field, "")).strip_edges().to_lower()
			if not name.is_empty():
				names[name] = true
	return names
