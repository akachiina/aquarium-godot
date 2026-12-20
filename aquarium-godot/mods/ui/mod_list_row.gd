extends Button
## CONFIG option art at native height, inside a larger row hit target.

const Bases := preload("res://presentation/ui_bases.gd")
const Type := preload("res://presentation/ui_type.gd")
const Feedback := preload("res://presentation/button_feedback.gd")
const IDLE := "option.idle"
const SELECTED := "option.selected"
const ROW_HEIGHT := 60.0
const PLATE_HEIGHT := 36.0

var _idle: StyleBoxTexture
var _selected: StyleBoxTexture
var _is_selected := false
var _feedback := Feedback.new()
var _highlight: Control
var _strength := 0.0

func _init() -> void:
	custom_minimum_size.y = ROW_HEIGHT
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

func use_installed_plates() -> bool:
	_idle = Bases.stylebox(IDLE)
	_selected = Bases.stylebox(SELECTED)
	if _idle == null or _selected == null:
		return false
	var clear := StyleBoxEmpty.new()
	clear.content_margin_left = 26.0
	clear.content_margin_right = 26.0
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		add_theme_stylebox_override(state, clear)
	add_theme_font_override("font", Type.font("option"))
	add_theme_font_size_override("font_size", Type.size("option"))
	add_theme_color_override("font_disabled_color", Color("#C4C4C4"))
	_highlight = Control.new()
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_highlight.material = additive
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_highlight.focus_mode = Control.FOCUS_NONE
	_highlight.show_behind_parent = true
	var base := Control.new()
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	base.show_behind_parent = true
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.draw.connect(func() -> void:
		base.draw_style_box(_selected if _is_selected else _idle, plate_rect()))
	resized.connect(base.queue_redraw)
	draw.connect(base.queue_redraw)
	add_child(_highlight)
	_highlight.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_highlight.draw.connect(func() -> void:
		_highlight.draw_style_box(_selected if _is_selected else _idle, plate_rect()))
	_highlight.hide()
	return true

func plate_rect() -> Rect2:
	return Rect2(0.0, floorf((size.y - PLATE_HEIGHT) * 0.5), size.x, PLATE_HEIGHT)

func set_selected(value: bool) -> void:
	_is_selected = value
	if _idle == null or _selected == null:
		theme_type_variation = &"SelectedModButton" if value else &""
		return
	var ink := Color.WHITE if value else Color("#a56a80")
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		add_theme_color_override(state, ink)
	queue_redraw()

func _process(delta: float) -> void:
	if _idle == null or _selected == null:
		return
	_feedback.advance(delta, not disabled and (has_focus() or is_hovered()))
	var strength := _feedback.strength()
	if strength == _strength:
		return
	_strength = strength
	_highlight.visible = strength > 0.0
	_highlight.modulate = Feedback.additive(strength)
	_highlight.queue_redraw()
