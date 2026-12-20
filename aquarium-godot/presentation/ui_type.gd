extends RefCounted
## Typographic roles of the original interface, for live text drawn on original plates (ui_bases.gd).
##
## The game bakes its labels into the art; none of these faces is the one it used. Each role file is a free
## (SIL OFL) family that came closest when measured against that role's baked text, with the weight, horizontal
## scale and tracking fitted once for the whole role and built into the file (installation/fonts/LICENSES.md;
## the role generator lists the calibration). Sizes give the original cap height at 1920x1080.
## Japanese and other text a Latin role file lacks falls back to Rounded M+ (the closest measured family for the
## game's Japanese UI), then Gen Jyuu Gothic, then the installed game's own menu face.

const Art := preload("res://installation/ui/installer_art.gd")
const UiFont := preload("res://presentation/ui_font.gd")

const ROLES := {
	# role: font file (installation/fonts/), size in px giving the original cap height at 1920x1080
	"tab": {"file": "roles/AqTab.ttf", "size": 26, "cap": 18},
	"tab_large": {"file": "roles/AqTabLarge.ttf", "size": 34, "cap": 24},
	"system": {"file": "roles/AqSystem.ttf", "size": 24, "cap": 17},
	"page": {"file": "roles/AqPage.ttf", "size": 23, "cap": 16},
	"display": {"file": "roles/AqDisplay.ttf", "size": 53, "cap": 37},
	"heading": {"file": "roles/AqHeading.ttf", "size": 48, "cap": 35},
	"option": {"file": "roles/AqOption.ttf", "size": 24, "cap": 16},
	"jp": {"file": "MPLUSRounded1c-Black.ttf", "size": 22, "cap": 19},
}
## The installed game, whose own menu face (fontresource.dat) is the last fallback, with full JIS coverage.
static var game_root := "user://game"

static var _fonts := {}


static func has_role(role: String) -> bool:
	return ROLES.has(role)


static func size(role: String) -> int:
	return int(ROLES[role].size)


## The role's font. Weight, horizontal scale and tracking are built into the role files
## (tools/ui_fonts/make_role_fonts.py): Godot's FontVariation transform narrows outlines but not advances.
static func font(role: String) -> Font:
	if _fonts.has(role):
		return _fonts[role]
	var spec: Dictionary = ROLES[role]
	var variation := FontVariation.new()
	variation.base_font = Art.font(str(spec.file))
	variation.fallbacks = _fallbacks(str(spec.file))
	_fonts[role] = variation
	return variation


## {font, size} that keeps `text` within `room` pixels, reducing the size when it does not fit.
static func fit(role: String, text: String, room: float) -> Dictionary:
	var f := font(role)
	var final_size := size(role)
	if room > 0.0:
		while final_size > 8 and f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, final_size).x > room:
			final_size -= 1
	return {"font": f, "size": final_size}


## Content margins (top, bottom) that put the text's baseline `baseline` px below the top of a box `height` px tall,
## given that Godot centres the line box (ascent + descent) vertically in the content area.
static func baseline_margins(f: Font, font_size: int, height: float, baseline: float) -> Vector2:
	var ascent := f.get_ascent(font_size)
	var descent := f.get_descent(font_size)
	var top := 2.0 * baseline - height - ascent + descent
	return Vector2(top, 0.0) if top >= 0.0 else Vector2(0.0, -top)


## Applies a role to a Label or a Button: font, size and, when `room` > 0, the fit for its current text.
static func apply(control: Control, role: String, room := 0.0) -> Dictionary:
	var text := str(control.get("text"))
	var fitted := fit(role, text, room)
	control.add_theme_font_override("font", fitted.font)
	control.add_theme_font_size_override("font_size", fitted.size)
	return fitted


static func _fallbacks(primary: String) -> Array[Font]:
	var list: Array[Font] = []
	if primary != "MPLUSRounded1c-Black.ttf":
		list.append(Art.font("MPLUSRounded1c-Black.ttf"))
	list.append(Art.font("GenJyuuGothic-P-Heavy.ttf"))
	var game := UiFont.stock_font(game_root)
	if game != null:
		list.append(game)
	return list


static func release() -> void:
	_fonts.clear()
