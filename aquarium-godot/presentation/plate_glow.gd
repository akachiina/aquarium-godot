extends "res://presentation/pulse_glow.gd"
## Pulse the original plate behind the caption. In particular, the warm
## additive tint must not turn pink letters yellow on the selected white tab.

var plate: StyleBox
var _base: Control


func _ready() -> void:
	modulate = Color.WHITE
	self_modulate = Feedback.additive(0.0)
	show_behind_parent = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_base = Control.new()
	_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_base.show_behind_parent = true
	add_child(_base)
	_base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_base.draw.connect(func() -> void:
		if plate != null:
			_base.draw_style_box(plate, Rect2(Vector2.ZERO, _base.size)))
	painter = func(canvas: CanvasItem) -> void:
		if plate != null:
			canvas.draw_style_box(plate, Rect2(Vector2.ZERO, size))


func set_plate(box: StyleBoxTexture) -> void:
	plate = box
	if _base != null:
		_base.queue_redraw()
	var button := get_parent() as BaseButton
	var spacing := box.duplicate() as StyleBoxTexture
	spacing.modulate_color.a = 0.0
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, spacing)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _process(delta: float) -> void:
	var button := get_parent() as BaseButton
	if button != null:
		feedback.advance(delta, not button.disabled and (button.has_focus() or button.is_hovered()))
		self_modulate = Feedback.additive(feedback.strength() * 0.28)
		queue_redraw()
