extends CanvasLayer
## The game keeps the stock centered 16:9 rectangle. Draw the four disjoint
## margins on their own canvas, independent of the clip on the game canvas.
const Frame := preload("res://presentation/window_frame.gd")
const GAME := Frame.GAME

var _area := Rect2()
var _painter := Frame.new()
var _window: Window
var _content: Control
var _restore := {}
var _blocked := {}
var _buttons := {}
var _current := {}


func attach(window: Window, content: Control) -> void:
	_window = window
	_content = content
	layer = 1
	add_child(_painter)
	window.add_child(self)
	set_process_input(false)
	window.size_changed.connect(_layout)
	window.focus_exited.connect(_forget_input)
	window.focus_entered.connect(_layout)
	hide()


func apply(style: Dictionary) -> void:
	_current = style
	if style.is_empty():
		if not _restore.is_empty():
			var original := _restore
			_restore = {}
			_window.content_scale_aspect = original.aspect
			_content.scale = original.scale
			_content.clip_contents = original.clip
			_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		hide()
		_area = Rect2()
		_painter.configure({})
		set_process_input(false)
		_forget_input()
		return
	if _restore.is_empty():
		_restore = {"aspect": _window.content_scale_aspect, "scale": _content.scale, "clip": _content.clip_contents}
		_content.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT, Control.PRESET_MODE_KEEP_SIZE)
	_content.clip_contents = true
	if _window.content_scale_aspect != Window.CONTENT_SCALE_ASPECT_EXPAND:
		_window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	show()
	set_process_input(true)
	_layout()


func effective_style() -> Dictionary:
	return _current


## Call after the game's display settings have just been applied.
func display_changed(style: Dictionary, stock_aspect: Window.ContentScaleAspect) -> void:
	if not _restore.is_empty():
		_restore.aspect = stock_aspect
	apply(style)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		_layout()
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		_forget_input()


func _layout() -> void:
	if _restore.is_empty() or not is_instance_valid(_content):
		return
	var outer := Rect2(Vector2.ZERO, _window.get_visible_rect().size)
	if not outer.has_area():
		return
	# The drawable window already reflects the system's insets. Safe-area
	# adjustments only affect decorations, never the picture or touch mapping.
	var decoration_area := outer
	if OS.has_feature("mobile"):
		var safe := Rect2(DisplayServer.get_display_safe_area())
		safe.position -= Vector2(_window.position)
		decoration_area = safe_bounds(outer, Vector2(_window.size), safe)
	var game := Frame.fitted(outer)
	# The stock root grows in both directions. Godot can move its origin
	# when its size changes, so set the fitted position after the size.
	if _content.size != GAME:
		_content.size = GAME
	_content.scale = Vector2.ONE * (game.size.x / GAME.x)
	if not _content.position.is_equal_approx(game.position):
		_content.position = game.position
	_area = game
	_painter.size = outer.size
	_painter.configure(_current, game, decoration_area)


static func safe_bounds(canvas: Rect2, pixels: Vector2, reported: Rect2) -> Rect2:
	if pixels.x <= 0.0 or pixels.y <= 0.0:
		return canvas
	var safe := reported.intersection(Rect2(Vector2.ZERO, pixels))
	if not safe.has_area():
		return canvas
	var factor := canvas.size / pixels
	return Rect2(canvas.position + safe.position * factor, safe.size * factor)


func _forget_input() -> void:
	_blocked.clear()
	_buttons.clear()


func _input(event: InputEvent) -> void:
	if rejects(event):
		get_viewport().set_input_as_handled()


func rejects(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		if event.pressed:
			if _area.has_point(event.position):
				_blocked.erase(event.index)
			else:
				_blocked[event.index] = true
			return _blocked.has(event.index)
		return _blocked.erase(event.index)
	if event is InputEventScreenDrag:
		return _blocked.has(event.index)
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN,
				MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			return not _area.has_point(event.position)
		if event.pressed:
			if _area.has_point(event.position):
				_buttons.erase(event.button_index)
			else:
				_buttons[event.button_index] = true
			return _buttons.has(event.button_index)
		return _buttons.erase(event.button_index)
	return false
