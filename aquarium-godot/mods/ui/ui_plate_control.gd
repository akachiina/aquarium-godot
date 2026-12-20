extends Button
## Reusable live labels on installed SAVE/LOAD, EXTRA and Quick Config plates.
## The kit supplies author-facing factories; this control owns the fitting and display states.

const Bases := preload("res://presentation/ui_bases.gd")
const Type := preload("res://presentation/ui_type.gd")
const Glow := preload("res://presentation/plate_glow.gd")

const PINK := Color("#F587AA")
const PALE := Color("#FDE7EE")
const FAMILIES := {
	"save": {"idle": "savetab.idle", "selected": "savetab.selected", "width": 84, "height": 68,
		"role": "page", "baseline": 43, "pad": 7, "radius": 19, "idle_fill": PALE},
	"extra": {"idle": "extratab.idle", "selected": "extratab.selected", "width": 254, "height": 68,
		"role": "tab_large", "baseline": 45, "pad": 12, "radius": 19, "idle_fill": PALE},
	"quick": {"idle": "quickcap.a", "selected": "quickcap.b", "width": 128, "height": 40,
		"role": "system", "baseline": 29, "pad": 7, "radius": 10, "idle_fill": Color.WHITE,
		"selected_fill": PINK, "selected_ink": Color.WHITE},
	"save_action": {"idle": "savepill.white", "selected": "savepill.pink", "width": 88, "height": 40,
		"role": "page", "baseline": 28, "pad": 8, "radius": 17, "idle_fill": Color.WHITE,
		"selected_fill": PINK, "selected_ink": Color.WHITE, "round_bottom": true},
	"option": {"idle": "option.idle", "selected": "option.selected", "width": 249, "height": 36,
		"role": "option", "baseline": 27, "pad": 14, "radius": 17, "idle_fill": Color.WHITE,
		"idle_ink": Color("#707070"), "selected_fill": PINK, "selected_ink": Color.WHITE,
		"round_bottom": true, "idle_outline": true},
}

var _spec: Dictionary
var _art_backed := false
var _selected := false
var _glow: Glow


func setup(family: String, caption: String, action: Callable, sound: Callable, selected := false, layout := {}) -> void:
	assert(FAMILIES.has(family))
	_spec = FAMILIES[family].merged(layout, true)
	_selected = selected
	clip_text = true
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var idle: String = _spec.idle
	var active: String = _spec.selected
	_art_backed = Bases.available(idle) and Bases.available(active) 		and Bases.texture(idle) != null and Bases.texture(active) != null
	if _art_backed:
		_glow = Glow.new()
		add_child(_glow)
	pressed.connect(func():
		if sound.is_valid():
			sound.call("select")
		if action.is_valid():
			action.call())
	focus_entered.connect(func():
		if sound.is_valid() and not disabled and not is_hovered():
			sound.call("cursor"))
	mouse_entered.connect(func():
		if sound.is_valid() and not disabled:
			sound.call("cursor"))
	resized.connect(_refresh)
	set_caption(caption)


func set_caption(caption: String) -> void:
	text = caption
	accessibility_name = caption
	_refresh()


func set_selected(selected: bool) -> void:
	_selected = selected
	_refresh()


func _refresh() -> void:
	if _spec.is_empty():
		return
	var min_width := float(_spec.width)
	var plate_height := float(_spec.height)
	var pad := float(_spec.pad)
	var ink: Color = _spec.get("selected_ink", PINK) if _selected else _spec.get("idle_ink", PINK)
	custom_minimum_size = Vector2(min_width, plate_height)
	var fitted := Type.apply(self, _spec.role, maxf(min_width, size.x) - pad * 2.0)
	var margins := Type.baseline_margins(fitted.font, fitted.size, plate_height, _spec.baseline)
	var content := Rect2(pad, margins.x, pad, margins.y)
	var id: String = _spec.selected if _selected else _spec.idle
	var base: StyleBox = Bases.stylebox(id, content) if _art_backed else _fallback(content)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		add_theme_stylebox_override(state, base)
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		add_theme_color_override(state, ink)
	add_theme_color_override("font_disabled_color", ink.lerp(Color("#7c6870"), 0.38))
	if _glow != null:
		_glow.set_plate(base as StyleBoxTexture)
	else:
		var focus := _fallback(content)
		focus.draw_center = false
		focus.set_border_width_all(2)
		focus.border_color = PINK.darkened(0.3)
		add_theme_stylebox_override("focus", focus)


func _fallback(content: Rect2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = _spec.get("selected_fill", Color.WHITE) if _selected else _spec.idle_fill
	box.corner_radius_top_left = _spec.radius
	box.corner_radius_top_right = _spec.radius
	if _spec.get("round_bottom", false):
		box.corner_radius_bottom_left = _spec.radius
		box.corner_radius_bottom_right = _spec.radius
	if not _selected and _spec.get("idle_outline", false):
		box.set_border_width_all(2)
		box.border_color = Color("#C4C4C4")
	box.content_margin_left = content.position.x
	box.content_margin_top = content.position.y
	box.content_margin_right = content.size.x
	box.content_margin_bottom = content.size.y
	return box
