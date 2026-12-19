extends BaseButton
## A hit box derived from the same artwork it draws.

const Pages := preload("res://presentation/sprite_pages.gd")
const AdditiveHighlight := preload("res://presentation/additive_highlight.gd")
const Feedback := preload("res://presentation/button_feedback.gd")

var _atlas: Pages
var _states: Array[int]
var _bounds: Rect2
var base_texture: Texture2D
var _highlighted := false
var feedback := Feedback.new()
var _highlight_progress: int:
	get: return feedback.progress
	set(value): feedback.progress = value
var _highlight_phase: int:
	get: return feedback.phase
	set(value): feedback.phase = value
var _tick_remainder := 0.0
var _additive_highlight: Control
var highlight_opacity := 0.0:
	set(value):
		if highlight_opacity == value:
			return
		highlight_opacity = value
		if _additive_highlight != null:
			_additive_highlight.modulate = Feedback.additive(value)
		else:
			queue_redraw()
var steady_highlight := false
var highlight_focus := true:
	set(value):
		highlight_focus = value
		_animate_highlight()
var active := false:
	set(value):
		if active == value:
			return
		active = value
		if _additive_highlight != null:
			_additive_highlight.page = _states[0] if active or _states[1] < 0 else _states[1]
			_additive_highlight.queue_redraw()
		queue_redraw()


func setup(atlas: Pages, states: Array[int], origin: Vector2) -> bool:
	_atlas = atlas
	_states.clear()
	_bounds = Rect2()
	for sequence: int in states:
		var page := atlas.first_page(sequence)
		var bounds := atlas.bounds(page)
		if bounds.has_area():
			_bounds = _bounds.merge(bounds) if _bounds.has_area() else bounds
		_states.append(page)
	if not _bounds.has_area():
		return false
	position = origin + _bounds.position
	size = _bounds.size
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if states[0] >= 0 and states[2] < 0:
		_additive_highlight = AdditiveHighlight.new()
		_additive_highlight.atlas = atlas
		_additive_highlight.page = _states[0] if active or _states[1] < 0 else _states[1]
		_additive_highlight.offset = -_bounds.position
		_additive_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var additive := CanvasItemMaterial.new()
		additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_additive_highlight.material = additive
		_additive_highlight.modulate = Feedback.additive(highlight_opacity)
		add_child(_additive_highlight)
	return true


func _ready() -> void:
	mouse_entered.connect(_animate_highlight.call_deferred)
	mouse_exited.connect(_animate_highlight.call_deferred)
	focus_entered.connect(_animate_highlight)
	focus_exited.connect(_animate_highlight)
	button_down.connect(_animate_highlight)
	button_up.connect(_animate_highlight)


func _animate_highlight() -> void:
	_highlighted = not disabled and (is_hovered() or (has_focus() and highlight_focus) or button_pressed)


func set_external_focus(focused: bool) -> void:
	_highlighted = focused and not disabled


func _process(delta: float) -> void:
	_tick_remainder += delta
	while _tick_remainder >= 1.0 / 60.0:
		_tick_remainder -= 1.0 / 60.0
		_tick_highlight()


func _tick_highlight() -> void:
	if disabled:
		feedback.progress = 0
		highlight_opacity = 0.0
		return
	# The PC button's sine table spans 64 ticks. Focus fades its strength in
	# over eight ticks, then the highlight keeps pulsing until focus is lost.
	feedback.tick(_highlighted)
	highlight_opacity = feedback.progress / 8.0 if steady_highlight else feedback.strength()


func _draw() -> void:
	self_modulate = Color.WHITE
	if base_texture != null:
		draw_texture(base_texture, Vector2.ZERO)
	var selected := _states[0]
	if not active and _states[1] >= 0:
		selected = _states[1]
	_atlas.draw_page(self, selected, -_bounds.position, 1.0)
	if highlight_opacity <= 0.0:
		return
	if _additive_highlight != null:
		return
	if _states[2] >= 0:
		_atlas.draw_page(self, _states[2], -_bounds.position, highlight_opacity)
	elif not active and _states[1] >= 0:
		_atlas.draw_page(self, _states[0], -_bounds.position, highlight_opacity)
