extends Control
## The installer's questions and errors in the original confirmation window (system*/checkwindow01.png, text
## painted out): white box, pink border, soft glow, a pink title, a message and pills. It fades in and out
## as CCheckWindow does (ConfigConfirmation: n, n-1, ..., 1 over n ticks, n from the menu speed), takes all
## input while shown, and gives focus back to what had it. Cancel (Esc, right click, B) answers `cancel_id`.

signal answered(id: String)

const Art := preload("res://installation/ui/installer_art.gd")
const Theme_ := preload("res://installation/ui/port_theme.gd")
const ConfigText := preload("res://installation/ui/config_text.gd")
const Widgets := preload("res://installation/ui/widgets.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")

## The box inside checkwindow.png: (80, 52) to (759, 327); the rest is the glow.
const FRAME_MARGIN := Vector2(80, 52)
const MENU_SPEED := 50.0 # the original's default menu animation speed
const PADDING := Vector2(48, 34) ## inside the frame
const SEPARATION := 22.0
const TEXT_WIDTH := 720.0

var audio: Node
var cancel_id := ""
var buttons: Array = []

var _frame := NinePatchRect.new()
var _title := ConfigText.new()
var _message := ConfigText.new()
var _row := HBoxContainer.new()
var _previous: Control
var _fade: Tween
var _ticks := BarMotion.ticks(MENU_SPEED)
var _closing := false


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_frame.texture = Art.texture("checkwindow")
	for side: int in [SIDE_LEFT, SIDE_RIGHT]:
		_frame.set_patch_margin(side, int(FRAME_MARGIN.x) + 24)
	for side: int in [SIDE_TOP, SIDE_BOTTOM]:
		_frame.set_patch_margin(side, int(FRAME_MARGIN.y) + 24)
	if _frame.texture == null: # plain look
		var plain := Panel.new()
		var box := StyleBoxFlat.new()
		box.bg_color = Color.WHITE
		box.border_color = Theme_.PINK
		box.set_border_width_all(3)
		box.set_corner_radius_all(14)
		plain.add_theme_stylebox_override(&"panel", box)
		plain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		plain.set_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 70)
		_frame.add_child(plain)
	add_child(_frame)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override(&"separation", int(SEPARATION))
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = FRAME_MARGIN.x + PADDING.x
	inner.offset_right = -FRAME_MARGIN.x - PADDING.x
	inner.offset_top = FRAME_MARGIN.y + PADDING.y
	inner.offset_bottom = -FRAME_MARGIN.y - PADDING.y
	_frame.add_child(inner)
	_title.style = "dialog"
	_title.align = HORIZONTAL_ALIGNMENT_CENTER
	_title.wrap = true
	inner.add_child(_title)
	_message.style = "label"
	_message.wrap = true
	_message.align = HORIZONTAL_ALIGNMENT_CENTER
	inner.add_child(_message)
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.add_theme_constant_override(&"separation", 24)
	inner.add_child(_row)


## `choices`: [{id, text, kind ("big" or "small")}]; the first focused is `focus_id`.
func ask(title: String, message: String, choices: Array, focus_id: String, cancel: String, language: String) -> void:
	_closing = false
	cancel_id = cancel
	_title.language = language
	_message.language = language
	_title.text = title
	_message.text = message
	_message.visible = not message.is_empty()
	for old in buttons:
		_row.remove_child(old)
		old.queue_free()
	buttons.clear()
	var focus: Control
	for choice: Dictionary in choices:
		var button: Control = Widgets.big(choice.text) if choice.get("kind", "big") == "big" else Widgets.small(choice.text)
		button.language = language
		button.name = choice.id
		button.pressed.connect(_choose.bind(choice.id))
		if audio != null:
			button.focus_entered.connect(func() -> void: if visible and not _closing: audio.cursor())
		_row.add_child(button)
		buttons.append(button)
		if choice.id == focus_id:
			focus = button
	for i in buttons.size(): # left and right, and Tab, go round the row
		var here: Control = buttons[i]
		var next: Control = buttons[(i + 1) % buttons.size()]
		var previous: Control = buttons[posmod(i - 1, buttons.size())]
		here.focus_neighbor_right = here.get_path_to(next)
		here.focus_neighbor_left = here.get_path_to(previous)
		here.focus_next = here.get_path_to(next)
		here.focus_previous = here.get_path_to(previous)
		here.focus_neighbor_top = here.get_path_to(here)
		here.focus_neighbor_bottom = here.get_path_to(here)
	_previous = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	_place.call_deferred()
	modulate.a = 1.0 / 256.0
	show()
	if focus == null and not buttons.is_empty():
		focus = buttons[0]
	if focus != null:
		focus.grab_focus.call_deferred()
	_fade_to(1.0)


func set_title(title: String) -> void:
	_title.text = title


## The box fits its content: text wrapped at a comfortable width (wider when the pills need it), plus the
## frame's glow and padding.
func _place() -> void:
	var pad := Vector2(FRAME_MARGIN.x + PADDING.x, FRAME_MARGIN.y + PADDING.y)
	var width := maxf(TEXT_WIDTH, _row.get_combined_minimum_size().x)
	width = minf(width, maxf(320.0, size.x - pad.x * 2.0))
	var height := _title.height_for(width) + SEPARATION + _row.get_combined_minimum_size().y
	if _message.visible:
		height += _message.height_for(width) + SEPARATION
	var box := Vector2(width, height) + pad * 2.0
	_frame.size = box.ceil()
	_frame.position = ((size - box) / 2.0).round()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible:
		_place()


func _choose(id: String) -> void:
	if _closing:
		return
	_closing = true
	if audio != null:
		audio.play("cancel" if id == cancel_id else "select")
	_fade_to(0.0)
	await _fade.finished
	hide()
	if is_instance_valid(_previous) and _previous.is_visible_in_tree() and _previous.focus_mode != Control.FOCUS_NONE:
		_previous.grab_focus()
	answered.emit(id)


func _gui_input(event: InputEvent) -> void:
	accept_event() # nothing below is reachable while the window is up


func _input(event: InputEvent) -> void:
	if visible and not _closing and not cancel_id.is_empty() and InputEvents.is_cancel(event):
		get_viewport().set_input_as_handled()
		_choose(cancel_id)


func _fade_to(alpha: float) -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	var start := modulate.a
	_fade = create_tween()
	_fade.tween_method(func(elapsed: float) -> void:
		var remaining := _ticks - clampi(floori(elapsed), 0, _ticks)
		var progress := 1.0 - float(remaining * (remaining + 1)) / (_ticks * (_ticks + 1))
		modulate.a = maxf(1.0 / 256.0, start + int((alpha - start) * progress * 256.0) / 256.0),
		0.0, float(_ticks), _ticks / 60.0)
