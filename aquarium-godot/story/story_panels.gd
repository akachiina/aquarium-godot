extends Control
## Edge UI uses the PC's 1920×1080 button tables and SPM artwork.

signal control_pressed(sequence: int)
signal slot_requested(slot: int, save: bool)
signal slot_lock_requested(slot: int)
signal speed_closed

const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Table := preload("res://config/button_table.gd")
const Settings := preload("res://config/settings.gd")
const SaveCards := preload("res://story/story_save_cards.gd")
const Feedback := preload("res://presentation/button_feedback.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const QuickConfig := preload("res://presentation/quick_config_art.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const Localized := preload("res://presentation/localized_paths.gd")
enum PanelButton { NONE, CONTROL, SAVE, QUICK }
const SCREEN := Vector2(1920, 1080)
const CONTROL_ROWS := [4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 17, 18]
const CONTROL_Y := 1043.0
const CONTROL_EDGE := 1028.0
const QUICK_AREA := QuickConfig.AREA
const QUICK_KEYS := QuickConfig.KEYS
const QUICK_VALUES := QuickConfig.OPTIONS
const QUICK_DEFAULTS := QuickConfig.DEFAULTS
const SAVE_X := 1875.0
const SAVE_ROWS := 12
const SAVE_PAGES := 10
const SPEED_ORIGIN := Vector2(1245, 1044)

var _rows: Array
var _settings: Settings
var _font: Font
var _control: Pages
var _quick: QuickConfig
var _slider: Pages
var _speed: Pages
var _save: Pages
var _pointer := Vector2(-1, -1)
var _control_progress := 0.0
var _control_locked := false
var _control_focus := -1
var _prevent_hover := false
var _quick_progress := 0.0
var _quick_focus := -1
var _save_progress := 0.0
var _save_focus := -1
var _save_page := 0
var _save_locked := false
var _slider_drag := -1
var _speed_key := ""
var _speed_drag := false
var _speed_locked := true
var _help := PcHelp.new()
var _glow := Control.new()
var _button := Vector2i.ZERO
var _glow_button := Vector2i.ZERO
var _glow_feedback := Feedback.new()
var _motion_ticks := 8
var save_cards: SaveCards


func setup(root: String, language: String, settings: Settings, font: Font) -> bool:
	var table := Table.new().load_table(Localized.table(root, language, "button.dat"))
	if not table.ok or table.rows.size() <= 89:
		return false
	_settings = settings
	_font = font
	_rows = table.rows
	_control = load_atlas(root, "controlbar", language)
	var quick_art := load_atlas(root, "quickconfigbar", language)
	_slider = load_atlas(root, "slider", language)
	if quick_art == null or _slider == null:
		return false
	_quick = QuickConfig.new(_rows, quick_art, _slider)
	_speed = load_atlas(root, "speedcontrolbar", language)
	_save = load_atlas(root, "save", language)
	_help.setup(root, font)
	queue_redraw()
	return _control != null and _quick != null and _slider != null and _save != null and _speed != null


func _ready() -> void:
	_glow.mouse_filter = MOUSE_FILTER_IGNORE
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_help.name = "Help"
	add_child(_help)


static func load_atlas(root: String, name: String, language: String) -> Pages:
	var atlas := Pages.new()
	if not atlas.open(root.path_join("system/%s.spm" % name)):
		return null
	for entry: String in atlas.image_names():
		var texture := Assets.ui_image(Localized.image(root, language, entry))
		if texture == null:
			return null
		atlas.set_texture(entry, texture)
	return atlas


## The pictures load_atlas takes.
static func atlas_pictures(root: String, name: String, language: String) -> Array:
	var atlas := Pages.new()
	if not atlas.open(root.path_join("system/%s.spm" % name)):
		return []
	return atlas.image_names().map(func(entry: String) -> String: return Localized.image(root, language, entry))


func set_obscured(obscured: bool) -> void:
	set_process(not obscured)
	if obscured:
		_help.hide()


func _process(delta: float) -> void:
	_motion_ticks = BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	var duration := _motion_ticks / 60.0
	var step := minf(delta, duration / 4.0) / duration
	var hovered := _pointer.x >= 817.0 and _pointer.x < 1920.0 and _pointer.y < SCREEN.y \
		and _pointer.y >= CONTROL_EDGE \
		and not (_save_enabled() and _pointer.x >= SAVE_X)
	if not hovered:
		_prevent_hover = false
	var target := 1.0 if (_control_locked or _control_focus >= 0 or (hovered and not _prevent_hover)) \
		else 0.0
	if not _speed_key.is_empty():
		target = 0.0
	var control_next := move_toward(_control_progress, target, step)
	var quick_hover := QUICK_AREA.has_point(_pointer) and (_quick_progress > 0 or _pointer.x < 18)
	var quick_open := _quick_enabled() and (quick_hover or _quick_focus >= 0 or _slider_drag >= 0)
	var quick_next := move_toward(_quick_progress, float(quick_open), step)
	var save_hover := _pointer.x < SCREEN.x and _pointer.x >= SAVE_X
	var save_open := _save_enabled() and (save_hover or _save_focus >= 0 or _save_locked)
	var save_next := move_toward(_save_progress, float(save_open), step)
	if control_next != _control_progress or quick_next != _quick_progress or save_next != _save_progress:
		_control_progress = control_next
		_quick_progress = quick_next
		_save_progress = save_next
		queue_redraw()
	_update_feedback(delta)


func handle_event(event: InputEvent) -> bool:
	if not _quick_enabled():
		_quick_focus = -1
		_slider_drag = -1
	if not _save_enabled():
		_save_focus = -1
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		_pointer = make_input_local(event).position * SCREEN / size
		if _slider_drag >= 0:
			_set_slider(_slider_drag, _pointer.x)
		if _speed_drag:
			_change_speed(_pointer.x)
		queue_redraw()
		return _slider_drag >= 0 or _speed_drag
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		var point: Vector2 = make_input_local(event).position * SCREEN / size
		var preview := preview_slot()
		if event.pressed and preview > 0 and _preview_rect(preview).has_point(point):
			return true
		_pointer = point
		if not event.pressed:
			var was_dragging := _slider_drag >= 0 or _speed_drag
			_slider_drag = -1
			_speed_drag = false
			return was_dragging
		if not Rect2(Vector2.ZERO, SCREEN).has_point(point):
			return false
		if _speed_visible() and Rect2(SPEED_ORIGIN, Vector2(440, 36)).has_point(point):
			if _is_primary(event):
				var x := point.x - SPEED_ORIGIN.x
				if x >= 390:
					speed_closed.emit()
				elif x >= 336:
					_speed_locked = not _speed_locked
				elif x >= 68 and x <= 266:
					_speed_drag = true
					_change_speed(point.x)
				queue_redraw()
			return true
		if _save_enabled() and point.x >= SAVE_X:
			if _save_progress >= 0.8:
				_save_clicked(event, point.y)
			elif event is InputEventScreenTouch:
				_focus_side(1)
			queue_redraw()
			return true
		if _quick_enabled() and QUICK_AREA.has_point(point) and (_quick_progress > 0 or point.x < 18):
			if _quick_progress >= 0.8 and _is_primary(event):
				_quick_clicked(point)
			elif event is InputEventScreenTouch:
				_focus_side(-1)
			queue_redraw()
			return true
		var in_panel := point.x >= 817 and point.y >= CONTROL_EDGE and point.y < SCREEN.y
		if in_panel and _speed_key.is_empty():
			if _control_progress >= 0.8 and _is_primary(event):
				for index in CONTROL_ROWS.size():
					if _control_bounds(index).has_point(point):
						_activate(index)
						break
			elif event is InputEventScreenTouch:
				_control_focus = 0
			queue_redraw()
			return true
		return false
	if _quick_focus >= 0 or _save_focus >= 0:
		return _side_key(event)
	if _control_focus == -1 and event.is_action_pressed("ui_left") and _quick_enabled():
		_focus_side(-1)
		return true
	if _control_focus == -1 and event.is_action_pressed("ui_right") and _save_enabled():
		_focus_side(1)
		return true
	if event.is_action_pressed("ui_down") and _control_focus == -1 and _speed_key.is_empty():
		_control_focus = 0
	elif _control_focus == -1:
		return false
	elif event.is_action_pressed("ui_left", true):
		_control_focus = posmod(_control_focus - 1, CONTROL_ROWS.size())
	elif event.is_action_pressed("ui_right", true):
		_control_focus = posmod(_control_focus + 1, CONTROL_ROWS.size())
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_up"):
		_control_focus = -1
	elif event.is_action_pressed("ui_accept"):
		_activate(_control_focus)
	else:
		return false
	queue_redraw()
	return true


func _is_primary(event: InputEvent) -> bool:
	return event is InputEventScreenTouch or event.button_index == MOUSE_BUTTON_LEFT


func _quick_enabled() -> bool:
	return _settings != null and _settings.value("quick_config_panel", 148) == 148


func _save_enabled() -> bool:
	return _settings != null and _settings.value("save_panel", 146) == 146


func _focus_side(direction: int) -> void:
	_quick_focus = 0 if direction < 0 else -1
	_save_focus = 1 if direction > 0 else -1
	_control_focus = -1
	queue_redraw()


func _side_key(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_cancel"):
		_quick_focus = -1
		_save_focus = -1
	elif _quick_focus >= 0:
		if event.is_action_pressed("ui_up", true):
			_quick_focus = posmod(_quick_focus - 1, QUICK_KEYS.size())
		elif event.is_action_pressed("ui_down", true):
			_quick_focus = posmod(_quick_focus + 1, QUICK_KEYS.size())
		elif _quick_focus in [5, 6, 7, 8] and (event.is_action_pressed("ui_left", true) \
				or event.is_action_pressed("ui_right", true)):
			var amount := 5 if event.is_action_pressed("ui_right", true) else -5
			var key: String = QUICK_KEYS[_quick_focus]
			_settings.set_value(key, clampi(int(_settings.value(key, QUICK_DEFAULTS[_quick_focus])) + amount, 0, 100))
		elif event.is_action_pressed("ui_accept"):
			_quick_activate(_quick_focus)
		else:
			return false
	elif event.is_action_pressed("ui_up", true):
		_save_focus = posmod(_save_focus - 1, SAVE_ROWS + 3)
	elif event.is_action_pressed("ui_down", true):
		_save_focus = posmod(_save_focus + 1, SAVE_ROWS + 3)
	elif event.is_action_pressed("ui_accept"):
		_save_activate(_save_focus)
	else:
		return false
	queue_redraw()
	return true


func _quick_origin() -> Vector2:
	return Vector2(lerpf(-QUICK_AREA.size.x, 0.0, _travel(_quick_progress)), QUICK_AREA.position.y)


func _quick_clicked(point: Vector2) -> void:
	var origin := _quick_origin()
	for index in QUICK_KEYS.size():
		if _quick.bounds(index, origin).has_point(point):
			if index in [5, 6, 7, 8]:
				_slider_drag = index
				_set_slider(index, point.x)
			else:
				_quick_activate(index)
			break


func _quick_activate(index: int) -> void:
	if index < QUICK_VALUES.size():
		_settings.set_value(QUICK_KEYS[index], QUICK_VALUES[index])
	elif index == 9:
		_settings.set_value("quick_config_panel", 149)
		_quick_focus = -1


func _set_slider(index: int, x: float) -> void:
	var row: Array = _rows[80 + index]
	var value := 100.0 * (x - _quick_origin().x - float(row[0])) / float(row[2])
	_settings.set_value(QUICK_KEYS[index], clampi(roundi(value), 0, 100))


## True while keys and controller are moving inside one of the panels.
func has_key_focus() -> bool:
	return _control_focus >= 0 or _quick_focus >= 0 or _save_focus >= 0


func set_speed_mode(key: String) -> void:
	_speed_key = key
	_speed_drag = false
	_dismiss_controls()
	queue_redraw()


func _speed_visible() -> bool:
	return not _speed_key.is_empty() and (_speed_locked or _speed_drag or _pointer.y >= SPEED_ORIGIN.y)


func _change_speed(x: float) -> void:
	var value := 100.0 * (x - SPEED_ORIGIN.x - 80.0) / 173.0
	_settings.set_value(_speed_key, clampi(roundi(value), 0, 100))


func _save_clicked(event: InputEvent, y: float) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_scroll_save(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			return
		if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			var slot := _save_item(y)
			if slot > 0 and slot <= SAVE_ROWS:
				var absolute := _save_page * SAVE_ROWS + slot
				if event.button_index == MOUSE_BUTTON_MIDDLE:
					slot_lock_requested.emit(absolute)
				else:
					slot_requested.emit(absolute, false)
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	_save_activate(_save_item(y))


func _save_item(y: float) -> int:
	var slot := floori((y - 59) / 77)
	if slot >= 0 and slot < SAVE_ROWS and y - (59 + slot * 77) < 68:
		return slot + 1
	if y >= 10 and y < 50:
		return 0
	if y >= 983 and y < 1023:
		return SAVE_ROWS + 1
	if y >= 1040 and y < 1080:
		return SAVE_ROWS + 2
	return -1


func _save_activate(item: int) -> void:
	match item:
		0:
			_scroll_save(-1)
		SAVE_ROWS + 1:
			_scroll_save(1)
		SAVE_ROWS + 2:
			_save_locked = not _save_locked
		_:
			if item > 0 and item <= SAVE_ROWS:
				slot_requested.emit(_save_page * SAVE_ROWS + item, true)


func _scroll_save(direction: int) -> void:
	_save_page = clampi(_save_page + direction, 0, SAVE_PAGES - 1)


func preview_slot() -> int:
	if not _save_enabled() or _save_progress < 0.8:
		return -1
	var slot := _save_item(_pointer.y) if _pointer.x >= SAVE_X else _save_focus
	return _save_page * SAVE_ROWS + slot if slot > 0 and slot <= SAVE_ROWS else -1


func _save_x() -> float:
	return lerpf(SCREEN.x, SAVE_X, _travel(_save_progress))


func _preview_rect(slot: int) -> Rect2:
	var y := float(_rows[21 + (slot - 1) % SAVE_ROWS][1])
	var card := SaveCards.CARD_SIZE
	return Rect2(Vector2(_save_x() - card.x - 1, clampf(y - 53, 0, SCREEN.y - card.y)), card)


func _activate(index: int) -> void:
	var sequence: int = _rows[CONTROL_ROWS[index]][3]
	match sequence:
		1:
			_control_locked = not _control_locked
			if not _control_locked:
				_dismiss_controls()
		3:
			_dismiss_controls()
			_quick_focus = -1
			_save_focus = -1
			control_pressed.emit(sequence)
		_:
			control_pressed.emit(sequence)


func _dismiss_controls() -> void:
	_control_focus = -1
	_prevent_hover = true


func _control_origin() -> Vector2:
	return Vector2(0, lerpf(1080.0, CONTROL_Y, _travel(_control_progress)))


func _travel(progress: float) -> float:
	return BarMotion.travel(progress * _motion_ticks, _motion_ticks)


func _control_bounds(index: int) -> Rect2:
	var row: Array = _rows[CONTROL_ROWS[index]]
	var rect := _control.bounds(_control.first_page(row[3]))
	rect.position += _control_origin() + Vector2(row[0], row[1])
	return rect


func _draw() -> void:
	if _control == null:
		return
	draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	if _quick_progress > 0:
		_draw_quick()
	if _control_progress > 0:
		_draw_control()
	if _speed_visible():
		_draw_speed()
	if _save_progress > 0:
		_draw_save()


func _draw_control() -> void:
	var scale := size / SCREEN
	var origin := _control_origin()
	draw_set_transform((origin + Vector2(817, 15)) * scale, 0, scale * Vector2(1103.0 / 660.0, 1))
	_control.draw_page(self, _control.first_page(0), Vector2.ZERO, 1)
	draw_set_transform(Vector2.ZERO, 0, scale)
	for index in CONTROL_ROWS.size():
		var row: Array = _rows[CONTROL_ROWS[index]]
		var sequence: int = row[4] if row[3] == 1 and _control_locked else row[3]
		var point := origin + Vector2(row[0], row[1])
		_control.draw_page(self, _control.first_page(sequence), point, 1)


func _draw_quick() -> void:
	_quick.draw_panel(self, _quick_origin(), _settings)


func _draw_speed() -> void:
	var skip := _speed_key == "skip_speed"
	var option := 5 if skip else 2
	var value := float(_settings.value(_speed_key, 50))
	_speed.draw_page(self, _speed.first_page(int(skip)), SPEED_ORIGIN, 1)
	_speed.draw_page(self, _speed.first_page(option if _speed_locked else option + 1),
		SPEED_ORIGIN + Vector2(336, 0), 1)
	_speed.draw_page(self, _speed.first_page(option + 2), SPEED_ORIGIN + Vector2(390, 0), 1)
	_slider.draw_page(self, _slider.first_page(0), SPEED_ORIGIN + Vector2(80 + 173 * value / 100, 19), 1)


func _draw_save() -> void:
	var origin := Vector2(_save_x(), 0)
	_save.draw_page(self, _save.first_page(0), origin + Vector2(0, 45), 1)
	_save.draw_page(self, _save.first_page(40), origin + Vector2(5, 10), 1)
	_save.draw_page(self, _save.first_page(41), origin + Vector2(5, 983), 1)
	_save.draw_page(self, _save.first_page(42 if _save_locked else 43), origin + Vector2(5, 1040), 1)
	var preview := preview_slot()
	for index in SAVE_ROWS:
		var slot := _save_page * SAVE_ROWS + index + 1
		var y: float = _rows[21 + index][1]
		var point := origin + Vector2(5, y)
		_save.draw_page(self, _save.first_page(1), point, 1)
		var label := str(slot)
		var width := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		draw_string(_font, point + Vector2(20 - width / 2, 44), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("#f383a6"))
	if preview > 0:
		save_cards.draw_card(self, preview, _preview_rect(preview).position, true, false, 1.0, false,
			Transform2D(0.0, size / SCREEN, 0.0, Vector2.ZERO))


func save_atlas() -> Pages:
	return _save


func _update_feedback(delta: float) -> void:
	var choice := _focused_button()
	if choice != _button:
		_button = choice
		if choice.x != PanelButton.NONE:
			_glow_button = choice
			_glow_feedback.progress = 0
	if _button.x in [PanelButton.CONTROL, PanelButton.QUICK] and PcHelp.enabled(_settings):
		var control := _button.x == PanelButton.CONTROL
		var bounds := _control_bounds(_button.y) if control else _quick.bounds(_button.y, _quick_origin())
		var row: int = CONTROL_ROWS[_button.y] if control else 80 + _button.y
		var scale := size / SCREEN
		_help.present(_rows[row][6], Rect2(bounds.position * scale, bounds.size * scale), size)
	else:
		_help.hide()
	_glow_feedback.advance(delta, _button.x != PanelButton.NONE)
	_glow.queue_redraw()


func _focused_button() -> Vector2i:
	if _slider_drag >= 0:
		return Vector2i(PanelButton.QUICK, _slider_drag)
	var slot := preview_slot()
	if slot > 0:
		return Vector2i(PanelButton.SAVE, (slot - 1) % SAVE_ROWS)
	if _quick_progress > 0.8:
		var origin := _quick_origin()
		for index in QUICK_KEYS.size():
			if _quick.bounds(index, origin).has_point(_pointer):
				return Vector2i(PanelButton.QUICK, index)
		if _quick_focus >= 0:
			return Vector2i(PanelButton.QUICK, _quick_focus)
	if _control_progress > 0.8:
		for index in CONTROL_ROWS.size():
			if _control_bounds(index).has_point(_pointer):
				return Vector2i(PanelButton.CONTROL, index)
		if _control_focus >= 0:
			return Vector2i(PanelButton.CONTROL, _control_focus)
	return Vector2i.ZERO


func _draw_glow() -> void:
	var strength := _glow_feedback.strength()
	if strength <= 0.0:
		return
	_glow.modulate = Feedback.additive(strength)
	_glow.draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	var index := _glow_button.y
	match _glow_button.x:
		PanelButton.QUICK:
			if _quick_progress > 0.8:
				_quick.draw_button(_glow, index, _quick_origin(), _settings)
		PanelButton.CONTROL:
			if _control_progress <= 0.8:
				return
			var row: Array = _rows[CONTROL_ROWS[index]]
			var sequence: int = row[4] if row[3] == 1 and _control_locked else row[3]
			_control.draw_page(_glow, _control.first_page(sequence), _control_origin() + Vector2(row[0], row[1]), 1)
		PanelButton.SAVE:
			if _save_progress <= 0.8:
				return
			var label := str(_save_page * SAVE_ROWS + index + 1)
			var point := Vector2(_save_x() + 5, float(_rows[21 + index][1]))
			var width := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
			_glow.draw_string(_font, point + Vector2(20 - width / 2, 44), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
