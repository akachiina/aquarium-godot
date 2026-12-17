extends RefCounted
## The font the original's menus and message text use: the first row of fontresource.dat, loaded once per root.

const Table := preload("res://config/button_table.gd")

static var _fonts := {}


## The font, or null when the install has no table or file for it.
static func menu_font(root: String) -> FontFile:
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
