extends RefCounted
## Live captions on the original check-window buttons (280 × 81 logical pixels).

const Bases := preload("res://presentation/ui_bases.gd")
const Type := preload("res://presentation/ui_type.gd")
const Art := preload("res://installation/ui/installer_art.gd")
const SIZE := Vector2i(280, 81)
const INK := Color("#FCFAF8")
const CAP_INSET := 36


static func apply(button: Button) -> void:
	for state: String in ["normal", "disabled", "hover", "pressed", "hover_pressed", "focus"]:
		var lit := state not in ["normal", "disabled"]
		button.add_theme_stylebox_override(state, _plate(lit))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color",
			"font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_color_override("font_disabled_color", Color(INK, 0.6))
	Type.apply(button, "display", SIZE.x - 2 * CAP_INSET)


static func _plate(lit: bool) -> StyleBox:
	var margin := Rect2(CAP_INSET, 0, CAP_INSET, 0)
	var original := Bases.stylebox("confirm.pink" if lit else "confirm.gray", margin)
	if original != null:
		return original
	var texture := Art.cell("pill_big", int(lit), 2)
	if texture != null:
		var box := StyleBoxTexture.new()
		box.texture = texture
		box.texture_margin_left = CAP_INSET
		box.texture_margin_right = CAP_INSET
		box.texture_margin_top = 34
		box.texture_margin_bottom = 34
		box.content_margin_left = CAP_INSET
		box.content_margin_right = CAP_INSET
		box.content_margin_top = 0
		box.content_margin_bottom = 0
		return box
	var fallback := StyleBoxFlat.new()
	fallback.bg_color = Color("#F587AA") if lit else Color("#A9A9A9")
	fallback.set_corner_radius_all(40)
	fallback.content_margin_left = CAP_INSET
	fallback.content_margin_right = CAP_INSET
	return fallback
