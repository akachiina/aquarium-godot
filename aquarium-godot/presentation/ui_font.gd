extends RefCounted
## The font the original's menus and message text use: the first row of fontresource.dat, loaded once per root.

const Table := preload("res://config/button_table.gd")

static var _fonts := {}
static var _fallbacks := {}
static var _extended := {}


## The font, or null when the install has no table or file for it.
static func set_optional_fallback(root: String, font: Font) -> void:
	if _fallbacks.get(root) == font:
		return
	if font == null:
		_fallbacks.erase(root)
	else:
		_fallbacks[root] = font
	_extended.erase(root)


static func extend(source: FontFile, fallback: Font) -> FontFile:
	if source == null or fallback == null or fallback == source:
		return source
	var candidate := source.duplicate() as FontFile
	var chain: Array[Font] = source.fallbacks.duplicate()
	chain.append(fallback)
	candidate.fallbacks = chain
	return candidate


static func menu_font(root: String) -> FontFile:
	if not _fallbacks.has(root):
		return stock_font(root)
	if not _extended.has(root):
		var font := extend(stock_font(root), _fallbacks[root])
		if font != null:
			_extended[root] = font
	return _extended.get(root)


static func stock_font(root: String) -> FontFile:
	if _fonts.has(root):
		return _fonts[root]
	var table: Dictionary = Table.new().load_table(root.path_join("config/fontresource.dat"))
	if not table.get("ok", false) or table.rows.is_empty() or table.rows[0].is_empty():
		return null
	var font := FontFile.new()
	if font.load_dynamic_font(root.path_join("system/" + str(table.rows[0][0]).to_lower())) != OK:
		return null
	_fonts[root] = font
	return font
