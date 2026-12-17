extends BaseButton
## The OFF and ON pieces stay aligned in the same 1920×1080 design space.

const Pages := preload("res://presentation/sprite_pages.gd")

var action: String

var _pages: Pages
var _normal: int
var _highlight: int
var _bounds: Rect2
var _hover_alpha := 0.0
var _hover_animation: Tween
var _selected := false


func setup(pages: Pages, normal: int, action_id: String) -> void:
	_pages = pages
	_normal = normal
	_highlight = normal + 9
	action = action_id
	_bounds = pages.bounds(normal)
	size = _bounds.size
	set_entry_tick(0.0)
	disabled = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL


func set_entry_tick(time: float) -> void:
	# 30 frames at 60 Hz. The original fades linearly while the slide
	# advances by 30, 29, …, 1 units over those same frames.
	var tick := clampi(floori(time), 0, 30)
	var distance := tick * (61 - tick) * 0.5
	var x := -100 + int(100.0 * distance / 465.0)
	position = _bounds.position + Vector2(x, 0)
	modulate.a = floorf(tick * 256.0 / 30.0) / 256.0


func set_selected(selected: bool) -> void:
	if selected == _selected:
		return
	_selected = selected
	if _hover_animation != null and _hover_animation.is_running():
		_hover_animation.kill()
	if not selected:
		_set_hover_alpha(0.0)
		return
	# The original active ON layer is 204/256 over the OFF pieces.
	_set_hover_alpha(204.0 / 256.0)


func flash_selection() -> void:
	_set_hover_alpha(1.0)
	_hover_animation = create_tween()
	_hover_animation.tween_method(_set_hover_alpha, 1.0, 0.0, 100.0 / 60.0)


func _set_hover_alpha(alpha: float) -> void:
	_hover_alpha = alpha
	queue_redraw()


func _draw() -> void:
	if _pages == null:
		return
	_pages.draw_page(self, _normal, -_bounds.position, 1.0)
	if _hover_alpha > 0.0:
		_pages.draw_page(self, _highlight, -_bounds.position, _hover_alpha)
