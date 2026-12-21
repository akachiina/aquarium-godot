extends Control
## The backlog: every line read (and every menu answered) as an entry of variable height, in the message
## window's glyph cells, with the PC system bar along the bottom. Measured against the original's recording.

signal voice_requested(voice: String, character: int)
signal jump_requested(index: int)
signal mod_entries_changed(view: Dictionary)
signal system_requested(index: int) ## SAVE, LOAD, CONFIG, TITLE, EXIT (0-4); BACK closes the backlog itself

const ModSurfaces := preload("res://mods/mod_surfaces.gd")
const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Panels := preload("res://story/story_panels.gd")
const AtlasButton := preload("res://presentation/atlas_button.gd")
const SystemBar := preload("res://presentation/pc_system_bar.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const Dialogue := preload("res://story/dialogue_view.gd")
const Settings := preload("res://config/settings.gd")
const SCREEN := Vector2(1920, 1080)
const LIST_BOTTOM := 1034.0 # the last entry ends here when scrolled to the end (separators fall on the recording's rows); the bar lies below
const LINE_STEP := 58.0 # the window's line step; an entry is its lines times this plus PADDING
const PADDING := 28.0
const FIRST_BASELINE := 58.0 # from the entry's top
const TEXT_X := 554.0 # the brief's 556 measured 1 px (1280) right of the recording
const TEXT_PANEL_X := 528.0 # the dashed separator and the highlight box begin here (box 2 px inside)
const TEXT_PANEL_WIDTH := 1302.0
const VOICE_PANEL_X := 144.0
const VOICE_PANEL_WIDTH := 344.0
const VOICE_CENTER_X := 210.0
const SCROLL_X := 1880.0
const SCROLL_WIDTH := 20.0
const MENU_INK := Color("#ffff42")
const NARRATION_INK := Color("#303030") # measured in the recording: the backlog's narration is not the window's 30
# Atlas sequences of system/backlog.spm
const SEP_VOICE := 0
const SEP_TEXT := 6
const BOX_VOICE := 3
const BOX_TEXT := 9
const VOICE_ICON := 12
const FIRST_ROW := 65 # button.dat rows 65-70 are the system bar

var _painted_portraits: Array[Texture2D] = []
var _background: Texture2D
var _atlas: Pages
var _footer: Pages
var _dialogue: Dialogue
var _rows: Array
var _settings: Settings
var _entries: Array[Dictionary] = [] # per entry: top, height, name, lines [{text, ink, x}], voice
var _total := 0.0
var _offset := 0.0
var _selected := 0
var _dragging := false
var _pointer := Vector2(-1, -1)
var _pointer_active := false # the pointer, not the keyboard, picks the lit entry
var _bar := Control.new()
var _buttons: Array[AtlasButton] = []
var _scrollbar := Control.new()
var _help := PcHelp.new()
var _obscured := false

var mod_surfaces: ModSurfaces
var mod_action_gate := Callable()
var _entry_view: Control
var _entry_view_attempted := false
var _row_padding := PADDING

var _rows_clip := Control.new()
var _rows_view := Control.new()
var _transition: Tween
var _closing := false
var _body_ticks := 8
var _text_ticks := 6
var _background_alpha := 0.0
var _text_alpha := 0.0
var _scroll_offset := 45
var _footer_offset := 37


func setup(root: String, language: String, font: Font, dialogue: Dialogue, rows: Array, settings: Settings) -> bool:
	_dialogue = dialogue
	_rows = rows
	_settings = settings
	_background = Assets.ui_image("system/backlog")
	_atlas = Panels.load_atlas(root, "backlog", language)
	_footer = Panels.load_atlas(root, "systembar", language)
	if _background == null or _atlas == null or _footer == null:
		return false
	for button in _buttons:
		_bar.remove_child(button)
		button.queue_free()
	_buttons.clear()
	for index in 6:
		var button := AtlasButton.new()
		if not SystemBar.setup_button(button, _footer, rows[FIRST_ROW + index]):
			button.free()
			return false
		button.name = "Row%d" % (FIRST_ROW + index)
		button.focus_mode = FOCUS_NONE
		button.mouse_filter = MOUSE_FILTER_IGNORE
		_bar.add_child(button)
		_buttons.append(button)
	_help.setup(root, font, settings)
	return true


func _init() -> void:
	_rows_clip.mouse_filter = MOUSE_FILTER_IGNORE
	_rows_clip.clip_contents = true
	add_child(_rows_clip)
	_rows_view.name = "HistoryRows"
	_rows_view.mouse_filter = MOUSE_FILTER_IGNORE
	_rows_view.draw.connect(_draw_entries)
	_rows_clip.add_child(_rows_view)
	visibility_changed.connect(func() -> void:
		if not visible:
			if _transition != null:
				_transition.kill()
				_transition = null
			if _entry_view != null:
				mod_entries_changed.emit({"rows": [], "selected": -1}))
	_bar.name = "SystemBar"
	_bar.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_bar)
	_scrollbar.name = "ScrollBar"
	_scrollbar.mouse_filter = MOUSE_FILTER_IGNORE
	_scrollbar.draw.connect(_draw_scrollbar)
	add_child(_scrollbar)
	add_child(_help)
	resized.connect(_redraw)


func open(lines: Array[Dictionary], last: int) -> void:
	if lines.is_empty():
		return
	if mod_surfaces != null:
		_row_padding = mod_surfaces.property_value("backlog/entries", "row_padding")
		_mount_entry_view()
	_layout(lines.slice(0, last + 1))
	_offset = _scroll_limit()
	_selected = last
	_pointer_active = false
	var speed := roundi(clampf(float(_settings.value("menu_animation_speed", 50)), 0.0, 100.0) * 0.32)
	_body_ticks = maxi(1, (32 - speed) / 2)
	_text_ticks = maxi(1, (32 - speed) * 6 / 16)
	_closing = false
	show()
	_start_transition()


func is_ready_for_input() -> bool:
	return visible and _transition == null and not _obscured


func _close() -> void:
	if not is_ready_for_input():
		return
	_closing = true
	_help.hide()
	_dragging = false
	_start_transition()


func _start_transition() -> void:
	if _transition != null:
		_transition.kill()
	_set_transition_tick(0.0)
	_transition = create_tween().bind_node(self)
	_transition.tween_method(_set_transition_tick, 0.0, float(_body_ticks), _body_ticks / 60.0)
	_transition.finished.connect(func() -> void:
		_transition = null
		if _closing:
			hide(), CONNECT_ONE_SHOT)


func _set_transition_tick(elapsed: float) -> void:
	var body_tick := clampi(floori(elapsed), 0, _body_ticks)
	if _closing:
		body_tick = _body_ticks - body_tick
	_background_alpha = SystemBar.opacity_at(elapsed, _body_ticks, not _closing)
	_text_alpha = SystemBar.opacity_at(elapsed, _text_ticks, not _closing)
	_scroll_offset = 45 - 45 * body_tick / _body_ticks
	_footer_offset = SystemBar.entrance_offset(elapsed, _body_ticks) if not _closing else \
		floori(SystemBar.HEIGHT * BarMotion.travel(floorf(elapsed), _body_ticks))
	_layout_transition()
	_redraw()


func _layout_transition() -> void:
	var factor := size / SCREEN
	_rows_clip.size = Vector2(size.x, LIST_BOTTOM * factor.y)
	_bar.position.y = _footer_offset * factor.y
	_bar.modulate.a = _background_alpha
	_scrollbar.position.x = _scroll_offset * factor.x
	_scrollbar.modulate.a = _background_alpha


func _redraw() -> void:
	queue_redraw()
	if _entry_view != null:
		_update_entry_view()
	else:
		_rows_view.queue_redraw()


func _mount_entry_view() -> void:
	const TARGET := "backlog/entries"
	if _entry_view_attempted or not mod_surfaces.has_replacement(TARGET):
		return
	_entry_view_attempted = true
	var context := mod_surfaces.context_for(TARGET, {
		"view_changed": mod_entries_changed,
		"actions": {"available": _entry_action_available, "invoke": _invoke_entry_action},
	})
	_entry_view = mod_surfaces.make_replacement(TARGET, context)
	if _entry_view != null:
		# The host still owns scrolling, hit zones and modal navigation.
		_entry_view.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		_entry_view.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		_rows_view.hide()
		_rows_clip.add_child(_entry_view)
		_entry_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _entry_action_available(action: String, index: int) -> bool:
	if not is_ready_for_input() or index < 0 or index >= _entries.size() \
			or (mod_action_gate.is_valid() and not mod_action_gate.call()):
		return false
	return action == "backlog.jump" or (action == "backlog.replay" and not str(_entries[index].voice).is_empty())


func _invoke_entry_action(action: String, index: int) -> bool:
	if not _entry_action_available(action, index):
		return false
	if action == "backlog.jump":
		jump_requested.emit(index)
	else:
		voice_requested.emit(_entries[index].voice, _entries[index].character)
	return true


func _update_entry_view() -> void:
	if not visible or not mod_entries_changed.has_connections():
		return
	# Find the first visible row without copying or walking thousands of old lines.
	var first := 0
	var end := _entries.size()
	while first < end:
		var middle := (first + end) >> 1
		var row := _entries[middle]
		if row.top + row.height <= _offset:
			first = middle + 1
		else:
			end = middle
	var rows := []
	var scale_factor := size / SCREEN
	for index in range(first, _entries.size()):
		var row := _entries[index]
		var y: float = row.top - _offset
		if y >= LIST_BOTTOM:
			break
		rows.append({"index": index, "rect": Rect2(0, y, SCREEN.x - SCROLL_WIDTH, row.height),
			"text_rect": Rect2(TEXT_PANEL_X, y, TEXT_PANEL_WIDTH, row.height),
			"voice_rect": Rect2(VOICE_PANEL_X, y, VOICE_PANEL_WIDTH, row.height),
			"has_voice": not str(row.voice).is_empty(), "portrait": str(row.get("portrait", "")),
			"lines": row.lines.duplicate(true)})
	mod_entries_changed.emit({"rows": rows, "selected": _selected, "hovered": _lit_entry(),
		"voice_hovered": _voice_lit_entry(), "scale": scale_factor,
		"body_alpha": _background_alpha, "text_alpha": _text_alpha})


## Entries stacked from the top; each is as tall as its lines.
func _layout(rows: Array) -> void:
	_entries.clear()
	var top := 0.0
	for row: Dictionary in rows:
		var entry := {"top": top, "voice": str(row.get("voice", "")), "character": int(row.get("character", -1)), "lines": []}
		if not row.get("stage", {}).get("portraits_hidden", false):
			entry["portrait"] = str(row.get("portrait", ""))
		var lines: Array = entry.lines
		if row.has("options"):
			lines.append({"text": "[Select Item]", "ink": MENU_INK, "x": TEXT_X})
			for index in row.options.size():
				var mark := "> " if index == row.chosen else "  "
				lines.append({"text": mark + str(row.options[index]).strip_edges(), "ink": MENU_INK, "x": TEXT_X})
			lines.append({"text": "", "ink": MENU_INK, "x": TEXT_X}) # the original's entry is one line taller
		else:
			var character := int(row.get("character", -1))
			var ink := _dialogue.ink_of(character)
			if ink == Dialogue.NarrationGlyphs.NARRATION_INK:
				ink = NARRATION_INK
			if not str(row.speaker).is_empty():
				lines.append({"text": "【%s】" % row.speaker, "ink": ink, "x": TEXT_X})
			var text := str(row.text)
			var hang := Dialogue.advance_of(Dialogue.indent_of(text)) if text.begins_with("「") else 0
			var wrapped := Dialogue.wrap_lines(text, 1.0, Dialogue.DIALOGUE_WIDTH, row.get("localized_wrap", false))
			for index in wrapped.size():
				lines.append({"text": wrapped[index], "ink": ink, "x": TEXT_X + (hang if index > 0 else 0)})
		entry["height"] = lines.size() * LINE_STEP + _row_padding
		if not str(entry.get("portrait", "")).is_empty():
			# CBackLogText reserves the face height plus two margins (system.dat 441).
			entry.height = maxf(entry.height, 197 + 2 * 23)
		_entries.append(entry)
		top += entry.height
	_total = top


func handle_event(event: InputEvent) -> void:
	if not is_ready_for_input():
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
	elif event.is_action_pressed("ui_up", true):
		_pointer_active = false
		_select(_selected - 1)
	elif event.is_action_pressed("ui_down", true):
		_pointer_active = false
		_select(_selected + 1)
	elif event.is_action_pressed("ui_accept"):
		jump_requested.emit(_selected)
	elif event is InputEventMouseMotion or event is InputEventScreenDrag:
		_pointer = make_input_local(event).position * SCREEN / size
		_pointer_active = true
		if _dragging:
			_scroll_pointer(_pointer.y)
	elif event is InputEventMouseButton or event is InputEventScreenTouch:
		if not event.pressed:
			_dragging = false
			return
		var point: Vector2 = make_input_local(event).position * SCREEN / size
		_pointer = point
		_click(point, event.button_index if event is InputEventMouseButton else MOUSE_BUTTON_LEFT)
	_redraw()


func _select(index: int) -> void:
	_selected = clampi(index, 0, _entries.size() - 1)
	var top: float = _entries[_selected].top
	var bottom: float = top + _entries[_selected].height
	if top < _offset:
		_offset = top
	elif bottom > _offset + LIST_BOTTOM:
		_offset = bottom - LIST_BOTTOM
	_offset = clampf(_offset, 0.0, _scroll_limit())


func _click(point: Vector2, button: int) -> void:
	match button:
		MOUSE_BUTTON_RIGHT:
			_close()
		MOUSE_BUTTON_WHEEL_UP:
			_wheel(-1)
		MOUSE_BUTTON_WHEEL_DOWN:
			_wheel(1)
		MOUSE_BUTTON_LEFT:
			for index in 6:
				if _button_rect(index).has_point(point):
					if index == 5:
						_close()
					else:
						system_requested.emit(index)
					return
			if point.x >= SCROLL_X - 10:
				_dragging = true
				_scroll_pointer(point.y)
				return
			var index := _entry_at(point.y)
			if index < 0:
				return
			if _on_voice_cell(index, point):
				voice_requested.emit(_entries[index].voice, _entries[index].character)
			elif point.x >= TEXT_PANEL_X:
				jump_requested.emit(index)


## The PC backlog scrolls 40 px times CONFIG's Slow / Normal / Fast multiplier.
func _wheel(direction: int) -> void:
	var step := 80.0
	match int(_settings.value("mouse_wheel_speed")):
		472: step = 40.0
		474: step = 160.0
	_offset = clampf(_offset + direction * step, 0.0, _scroll_limit())


func _scroll_pointer(y: float) -> void:
	_offset = clampf(y / SCREEN.y * _scroll_limit(), 0.0, _scroll_limit())


func _scroll_limit() -> float:
	return maxf(0.0, _total - LIST_BOTTOM)


## The entry under screen height `y`, or -1 (below the list, or past the last entry).
func _entry_at(y: float) -> int:
	if y < 0.0 or y >= LIST_BOTTOM:
		return -1
	var content := y + _offset
	for index in _entries.size():
		if content < _entries[index].top + _entries[index].height:
			return index if content >= _entries[index].top else -1
	return -1


func _on_voice_cell(index: int, point: Vector2) -> bool:
	return not str(_entries[index].voice).is_empty() \
		and point.x >= VOICE_PANEL_X and point.x < VOICE_PANEL_X + VOICE_PANEL_WIDTH


func _button_rect(index: int) -> Rect2:
	var row: Array = _rows[FIRST_ROW + index]
	var rect := _footer.bounds(_footer.first_page(row[3]))
	rect.position += SystemBar.ORIGIN + Vector2(row[0], row[1])
	return rect


func set_obscured(obscured: bool) -> void:
	_obscured = obscured
	if obscured:
		_help.hide()


func _process(_delta: float) -> void:
	if not visible:
		return
	var scale_factor := size / SCREEN
	_layout_transition()
	_bar.scale = scale_factor
	_scrollbar.scale = scale_factor
	_scrollbar.queue_redraw()
	var description := ""
	var bounds := Rect2()
	var owner := -1
	for index in 6:
		var rect := _button_rect(index)
		var hovered := is_ready_for_input() and _pointer_active and rect.has_point(_pointer)
		_buttons[index].set_external_focus(hovered)
		if hovered and not _obscured and PcHelp.enabled(_settings):
			description = _rows[FIRST_ROW + index][6]
			owner = index
			bounds = Rect2(rect.position * scale_factor, rect.size * scale_factor)
	_help.present(description, bounds, size, owner, PcHelp.row_key(FIRST_ROW + owner))


func _draw() -> void:
	if _background == null:
		return
	draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	draw_texture(_background, Vector2.ZERO, Color(Color.WHITE, _background_alpha))


func _draw_entries() -> void:
	_painted_portraits.clear()
	_rows_view.draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	var lit := _lit_entry()
	var voice_lit := _voice_lit_entry()
	for index in _entries.size():
		var entry: Dictionary = _entries[index]
		var y: float = entry.top - _offset
		if y >= LIST_BOTTOM or y + entry.height <= 0.0:
			continue
		var has_voice := not str(entry.voice).is_empty()
		_atlas.draw_page(_rows_view, _atlas.first_page(SEP_TEXT), Vector2(TEXT_PANEL_X, y), _background_alpha)
		if has_voice:
			_atlas.draw_page(_rows_view, _atlas.first_page(SEP_VOICE), Vector2(VOICE_PANEL_X, y), _background_alpha)
			_atlas.draw_page(_rows_view, _atlas.first_page(VOICE_ICON), Vector2(VOICE_CENTER_X, y + entry.height / 2.0), _background_alpha)
		if index == lit:
			_box(BOX_TEXT, Rect2(TEXT_PANEL_X + 2, y + 3, 1298, entry.height - 3))
		if index == voice_lit:
			_box(BOX_VOICE, Rect2(VOICE_PANEL_X + 2, y + 3, 340, entry.height - 3))
		if not str(entry.get("portrait", "")).is_empty():
			var portrait := Visuals.portrait(entry.portrait)
			if portrait != null:
				_painted_portraits.append(portrait)
				var origin := Vector2(VOICE_PANEL_X + 222, y + entry.height / 2.0) - (portrait.get_size() / 2).floor()
				_rows_view.draw_texture(portrait, origin, Color(1, 1, 1, _background_alpha))
				if FidelityTrace.enabled and _background_alpha > 0.0:
					FidelityTrace.record("draw_submitted", "face/" + entry.portrait, {"type": "backlog_portrait"}, true)
		var text_height: float = entry.lines.size() * LINE_STEP + PADDING
		var baseline: float = y + FIRST_BASELINE + (entry.height - text_height) / 2.0
		for line: Dictionary in entry.lines:
			if not str(line.text).is_empty():
				_dialogue.draw_cells(_rows_view, line.text, Vector2(line.x, baseline), line.ink, _text_alpha, size / SCREEN)
			baseline += LINE_STEP


## The scroll bar lies over the system bar (the BACK pill is cut by it in the recording).
func _draw_scrollbar() -> void:
	_scrollbar.draw_rect(Rect2(SCROLL_X, 0, SCROLL_WIDTH, SCREEN.y), Color.WHITE)
	var thumb := LIST_BOTTOM * minf(1.0, LIST_BOTTOM / maxf(_total, 1.0)) # fits the recording's thumb length
	var top := (SCREEN.y - thumb) * _offset / maxf(1.0, _scroll_limit())
	_scrollbar.draw_rect(Rect2(SCROLL_X + 6, top, 10, thumb), Color("#f587aa"))


## The highlight box is a flat translucent white in the atlas, stretched to the entry's height.
func _box(sequence: int, rect: Rect2) -> void:
	var texture := _atlas.region_texture(_atlas.first_page(sequence))
	if texture != null:
		_rows_view.draw_texture_rect(texture, rect, false, Color(Color.WHITE, _background_alpha))


## The entry whose text is lit: the one under the pointer, or the keyboard's choice while the pointer rests.
func _lit_entry() -> int:
	if not _pointer_active:
		return _selected
	var index := _entry_at(_pointer.y)
	if index < 0 or _pointer.x < TEXT_PANEL_X or _pointer.x >= SCROLL_X - 10:
		return -1
	return index


func _voice_lit_entry() -> int:
	if not _pointer_active:
		return -1
	var index := _entry_at(_pointer.y)
	return index if index >= 0 and _on_voice_cell(index, _pointer) else -1
