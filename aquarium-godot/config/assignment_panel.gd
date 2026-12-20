extends Control
## Shared command palette; each tab supplies its own original assignment positions.

const UiLocale := preload("res://presentation/ui_locale.gd")

signal hover_description(text: String, bounds: Rect2)
signal operation_feedback(sound: String)

const Tile := preload("res://config/assignment_tile.gd")
const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const ORIGIN := Vector2(0, 94)
const DEFAULTS := {
	6: [1, 6, 3, 10, 4, 15, 14, 13],
	7: [15, 4, 7, 5, 25, 11, 12, 10, 3, 24],
	8: [23, 25, 24, 22],
}
const NUMPAD_DIRECTIONS := [70, 71, 72, 73, 74, 75, 77, 78, 79]
const KEYBOARD_KEYS := [
	KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F9, KEY_F10, KEY_F11, KEY_F12,
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9, KEY_0,
	KEY_EQUAL, KEY_ASCIICIRCUM, KEY_YEN, KEY_BACKSPACE, KEY_TAB,
	KEY_Q, KEY_W, KEY_E, KEY_R, KEY_T, KEY_Y, KEY_U, KEY_I, KEY_O, KEY_P,
	KEY_AT, KEY_BRACKETLEFT, KEY_A, KEY_S, KEY_D, KEY_F, KEY_G, KEY_H, KEY_J,
	KEY_K, KEY_L, KEY_PLUS, KEY_ASTERISK, KEY_BRACKETRIGHT, KEY_SHIFT,
	KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B, KEY_N, KEY_M, KEY_LESS, KEY_GREATER,
	KEY_QUESTION, KEY_MINUS, KEY_SHIFT, KEY_CTRL, KEY_SPACE, KEY_CTRL,
	KEY_KP_DIVIDE, KEY_KP_MULTIPLY, KEY_KP_SUBTRACT, KEY_KP_7, KEY_KP_8, KEY_KP_9,
	KEY_KP_4, KEY_KP_5, KEY_KP_6, KEY_KP_ADD, KEY_KP_1, KEY_KP_2, KEY_KP_3,
	KEY_KP_0, KEY_KP_PERIOD,
]

var _page: int
var _settings: Settings
var _layout: Layout
var _slots := Control.new()
var _palette := Control.new()
var _capture := -1
var _drag_preview: Tile
var _drag_preview_offset: Vector2
var _pointer_position: Vector2


## The original bindings are physical key positions. Programmatic events may have only a keycode.
static func keyboard_command(event: InputEventKey, settings: Settings, defaults: Array) -> int:
	var code := event.physical_keycode if event.physical_keycode != 0 else event.keycode
	for index in KEYBOARD_KEYS.size():
		if KEYBOARD_KEYS[index] != code:
			continue
		var stored: Variant = settings.value("input_5_%d" % index, null)
		if stored != null:
			if int(stored) != 0:
				return int(stored)
			continue
		if index < defaults.size():
			var command := 0
			var mask := int(defaults[index])
			while mask > 0:
				mask >>= 1
				command += 1
			if command != 0:
				return command
	return 0


static func controller_command(button: int, settings: Settings) -> int:
	var defaults: Array = DEFAULTS[8]
	return int(settings.value("input_8_%d" % button, defaults[button] if button < defaults.size() else 0))


## Keep other assignments out of menus; only SAVE and LOAD also act on the footer.
static func save_load_command(event: InputEvent, settings: Settings, defaults: Array) -> int:
	var command := 0
	if event is InputEventKey and event.pressed and not event.echo:
		command = keyboard_command(event, settings, defaults)
	elif event is InputEventJoypadButton and event.pressed and not bool(settings.value("disable_controller", false)):
		command = controller_command(event.button_index, settings)
	return command if command in [11, 12] else 0


func setup(page: int, settings: Settings, layout: Layout) -> void:
	_page = page
	_settings = settings
	_layout = layout


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slots.name = "Slots"
	_slots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_slots)
	_palette.name = "Palette"
	_palette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_palette)
	var range_rows: Array = Layout.ASSIGNMENT_SLOTS[_page - 5]
	for row in range(range_rows[0], range_rows[1] + 1):
		var index := row - int(range_rows[0])
		var record: Array = _layout.rows[row]
		var keyboard: Pages = _layout.atlases.keyboardbutton if _page == 5 else null
		var tile := Tile.new()
		tile.name = "Slot%d" % index
		var command := int(_settings.value(slot_key(index), slot_default(index)))
		tile.setup(_layout.atlases.command, ORIGIN + Vector2(record[0], record[1]),
			command, true, keyboard, int(record[3]))
		tile.assigned.connect(_assign.bind(index))
		_slots.add_child(tile)
	for command in range(1, 29):
		var row: Array = _layout.rows[386 if command == 28 else 329 + command]
		var tile := Tile.new()
		tile.name = "Command%d" % command
		tile.setup(_layout.atlases.command, ORIGIN + Vector2(row[0], row[1]), command, false)
		tile.enabled = _can_pick(command)
		tile.middle_clicked.connect(_capture_command.bind(command))
		tile.mouse_entered.connect(_describe_tile.bind(tile, str(row[6]), command))
		tile.mouse_exited.connect(_describe_tile.bind(tile, ""))
		_palette.add_child(tile)
	refresh()


func _describe_tile(tile: Tile, description: String, command := 0) -> void:
	if _drag_preview == null:
		hover_description.emit(command_help(command, description), tile.get_global_rect())


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_BEGIN:
		var drag: Variant = get_viewport().gui_get_drag_data()
		if not drag is Dictionary or drag.get("type") != "aquarium_command":
			return
		var source: Tile = drag.get("source")
		if not is_instance_valid(source) or not is_ancestor_of(source):
			return
		_drag_preview = Tile.new()
		_drag_preview.name = "DragPreview"
		_drag_preview.setup(_layout.atlases.command, drag.offset, int(drag.command), false)
		_drag_preview_offset = _drag_preview.position
		_drag_preview.position += _pointer_position
		_drag_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_drag_preview.z_index = 90
		# The original draws the floating tile at 192/256 alpha.
		_drag_preview.self_modulate.a = 0.75
		add_child(_drag_preview)
		for tile: Tile in _palette.get_children():
			tile.muted_during_drag = tile.command != int(drag.command)
			if tile.command == int(drag.command):
				var row: Array = _layout.rows[386 if tile.command == 28 else 329 + tile.command]
				hover_description.emit(command_help(int(tile.command), str(row[6])), tile.get_global_rect())
	elif what == NOTIFICATION_DRAG_END and _drag_preview != null:
		_drag_preview.hide()
		_drag_preview.queue_free()
		_drag_preview = null
		for tile: Tile in _palette.get_children():
			tile.muted_during_drag = false
		hover_description.emit("", Rect2())


func slot_key(index: int) -> String:
	return "input_%d_%d" % [_page, index]


func slot_default(index: int) -> int:
	if _page == 5:
		var mask := int(_layout.keyboard_defaults[index])
		var command := 0
		while mask > 0:
			mask >>= 1
			command += 1
		return command
	var defaults: Array = DEFAULTS[_page]
	return int(defaults[index]) if index < defaults.size() else 0


func _can_pick(command: int) -> bool:
	return not ((_page == 6 and command in [22, 23, 24, 25]) or (_page == 7 and command == 22))


func refresh() -> void:
	for index in _slots.get_child_count():
		var tile := _slots.get_child(index) as Tile
		var on := true
		match _page:
			5: on = not (index in NUMPAD_DIRECTIONS and bool(_settings.value("numpad_arrows")))
			6: on = index < 4 or not bool(_settings.value("option_477", false))
			7: on = not bool(_settings.value("disable_touch_gestures", false))
			8: on = not bool(_settings.value("disable_controller", false))
		tile.enabled = on
		tile.command = int(_settings.value(slot_key(index), slot_default(index)))


func set_input_enabled(enabled: bool) -> void:
	set_process_input(enabled)
	for tile: Tile in _slots.get_children() + _palette.get_children():
		tile.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE


func is_capturing() -> bool:
	return _capture >= 0


func cancel_drag() -> void:
	if get_viewport().gui_get_drag_data() == null:
		return
	for tile: Tile in _slots.get_children():
		tile.cancel_drag()
	get_viewport().gui_cancel_drag()


func reset() -> void:
	_capture = -1
	var keys: Array[String] = []
	for index in _slots.get_child_count():
		keys.append(slot_key(index))
	_settings.reset(keys)
	refresh()


func _assign(command: int, moved_from: Control, index: int) -> void:
	var updates := {slot_key(index): command}
	if moved_from != null and moved_from.get_parent() == _slots:
		updates[slot_key(moved_from.get_index())] = 0
	_settings.set_values(updates)
	operation_feedback.emit("select")
	refresh()


func _capture_command(command: int) -> void:
	if _page == 7:
		return
	_capture = 0 if command == 28 else command
	operation_feedback.emit("select")


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_pointer_position = get_global_transform_with_canvas().affine_inverse() * event.position
		if _drag_preview != null:
			_drag_preview.position = _pointer_position + _drag_preview_offset
	if _capture < 0:
		return
	var index := -1
	if InputEvents.is_cancel(event):
		_capture = -1
		get_viewport().set_input_as_handled()
		return
	if _page == 5 and event is InputEventKey and event.pressed and not event.echo:
		index = KEYBOARD_KEYS.find(event.physical_keycode)
	elif _page == 6 and event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_MIDDLE: index = 1
			MOUSE_BUTTON_XBUTTON1: index = 2
			MOUSE_BUTTON_XBUTTON2: index = 3
	elif _page == 8 and event is InputEventJoypadButton and event.pressed:
		index = event.button_index
	if index >= 0 and index < _slots.get_child_count() and _slots.get_child(index).get("enabled"):
		_assign(_capture, null, index)
		_capture = -1
		get_viewport().set_input_as_handled()

## The original shared command numbers are identical across device pages and locales.
static func command_help(command: int, source: String) -> String:
	return UiLocale.text("config.assignment.help.%d" % command, source) if command > 0 and not source.is_empty() else source
