extends Control

signal slot_requested(slot: int, save: bool)
signal lock_requested(slot: int)
signal system_requested(sequence: int)
signal closed

const Panels := preload("res://story/story_panels.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Cards := preload("res://story/story_save_cards.gd")
const MenuAssets := preload("res://story/save_menu_assets.gd")
const Visuals := preload("res://story/story_visuals.gd")
const AtlasButton := preload("res://presentation/atlas_button.gd")
const TabGroup := preload("res://presentation/pc_tab_group.gd")
const SystemBar := preload("res://presentation/pc_system_bar.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const Settings := preload("res://config/settings.gd")
const Confirmation := preload("res://config/config_confirmation.gd")
const Saves := preload("res://story/story_saves.gd")
const PulseGlow := preload("res://presentation/pulse_glow.gd")
const PcStatus := preload("res://presentation/pc_status.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const SequentialFade := preload("res://presentation/sequential_fade.gd")
const SCREEN := Vector2(1920, 1080)
const PAGE_COUNT := 13
const SLOT_COUNT := 12
const TAB_ORIGIN := Vector2(0, 94)

var _background: Array[Texture2D]
var _shared: MenuAssets
var _tabs: Pages
var _footer: Pages
var _new_icon: Pages
var _rows: Array
var _cards: Cards
var _save := true
var _save_mix := 1.0
var _page := 0
var _selected := 0
var _keyboard_selection := false
var _pointer := Vector2(-1, -1)
var _tab_bar := Control.new()
var _tab_buttons: Array[AtlasButton] = []
var _footer_bar := Control.new()
var _footer_buttons: Array[AtlasButton] = []
var _help := PcHelp.new()
var _status := PcStatus.new()
var _language := ""
var _status_time := 0.0
var _card_glow := PulseGlow.new()
var _tab_overlay := Control.new()
var _glow_index := -1
var _settings: Settings
var _entry := 0.0
var _background_entry := 0.0
var _show_underlay := false
var _grid_entry := 1.0
var _opening_cards := false
var _opening_ticks := 0.0
var _operation := -1
var _move_source := 0
var standalone := false
var can_save := true
var _confirmation: Confirmation
var _slot_confirm: Callable
var _confirm_preference: String
var _slot_confirm_option := 0
var _font: Font
var _comment: TextEdit
var _editing_slot := 0
var _closing := false
var _fade: Tween


func setup(root: String, language: String, rows: Array, cards: Cards, settings: Settings, font: Font) -> bool:
	var bundle := MenuAssets.new()
	bundle.root = root
	bundle.language = language
	bundle.settings = settings
	bundle.font = font
	bundle.cards = cards
	bundle.rows = rows
	bundle.background = [Assets.ui_image("system/loadbase"),
		Assets.ui_image("system/savebase")]
	bundle.tabs = Panels.load_atlas(root, "tabbar", language)
	bundle.footer = Panels.load_atlas(root, "systembar", language)
	bundle.new_icon = Panels.load_atlas(root, "newicon", language)
	if bundle.tabs == null or bundle.footer == null or bundle.new_icon == null or null in bundle.background:
		return false
	return adopt_shared_assets(bundle)


func _build_buttons() -> bool:
	for button in _tab_buttons:
		_tab_bar.remove_child(button)
		button.queue_free()
	_tab_buttons.clear()
	for index in PAGE_COUNT + 3:
		var row: Array = _rows[91 + index]
		var button := TabGroup.create_button(_tabs, row, TAB_ORIGIN, 91 + index)
		if button == null:
			return false
		button.focus_mode = FOCUS_NONE
		button.mouse_filter = MOUSE_FILTER_IGNORE
		_tab_bar.add_child(button)
		_tab_buttons.append(button)
	for button in _footer_buttons:
		_footer_bar.remove_child(button)
		button.queue_free()
	_footer_buttons.clear()
	for index in 6:
		var button := AtlasButton.new()
		if not SystemBar.setup_button(button, _footer, _rows[65 + index]):
			button.free()
			return false
		button.name = "Row%d" % (65 + index)
		button.focus_mode = FOCUS_NONE
		button.mouse_filter = MOUSE_FILTER_IGNORE
		_footer_bar.add_child(button)
		_footer_buttons.append(button)
	return true


func shared_assets() -> MenuAssets:
	return _shared


func adopt_shared_assets(bundle: MenuAssets) -> bool:
	if _shared == bundle:
		return true
	var font_changed := bundle.font != _font
	_shared = bundle
	_cards = bundle.cards
	_background = bundle.background
	_tabs = bundle.tabs
	_footer = bundle.footer
	_new_icon = bundle.new_icon
	_rows = bundle.rows
	_font = bundle.font
	_settings = bundle.settings
	_language = bundle.language
	if font_changed:
		_help.remove_theme_font_override("font")
		_status.remove_theme_font_override("font")
	if not _build_buttons():
		return false
	_help.setup(bundle.root, _font)
	_status.setup(_font)
	if _confirmation != null and bundle.confirmation != null:
		_confirmation.set_message_atlas(bundle.confirmation)
	queue_redraw()
	return true


func setup_from_assets(bundle: MenuAssets) -> bool:
	if not adopt_shared_assets(bundle):
		return false
	return _setup_confirmation(bundle.confirmation)


func setup_confirmation(root: String, language: String) -> bool:
	var atlas := Panels.load_atlas(root, "checkwindow", language)
	if _shared != null:
		_shared.confirmation = atlas
	return _setup_confirmation(atlas)


func _setup_confirmation(atlas: Pages) -> bool:
	if atlas == null or _rows.size() < 145:
		return false
	if _confirmation != null:
		_confirmation.set_message_atlas(atlas)
		return true
	_confirmation = Confirmation.new()
	_confirmation.hide()
	_confirmation.z_index = 110
	add_child(_confirmation)
	_confirmation.setup(atlas, _rows.slice(142, 145))
	_confirmation.answered.connect(func(yes: bool, skip: bool):
		var action := _slot_confirm
		_slot_confirm = Callable()
		if yes:
			if skip:
				_settings.set_value(_confirm_preference, _slot_confirm_option + 1)
			action.call())
	return true


func confirmation_visible() -> bool:
	return _confirmation != null and _confirmation.visible


func cancel_confirmation() -> void:
	if confirmation_visible():
		_confirmation.answer(false)


func comment_editing() -> bool:
	return _comment != null


func set_visuals(visuals: Visuals) -> void:
	_cards.set_visuals(visuals)


func set_obscured(obscured: bool) -> void:
	set_process(not obscured)
	if obscured:
		_help.hide()
		_status.hide()


func confirm_slot(save: bool, action: Callable) -> void:
	var option := 217 if save else 219
	confirm_action(0 if save else 1, "option_%d" % option, option, action)


func confirm_action(sequence: int, preference: String, option: int, action: Callable) -> void:
	if _settings.value(preference, option) != option:
		action.call()
		return
	_slot_confirm = action
	_confirm_preference = preference
	_slot_confirm_option = option
	_confirmation.ask(sequence, float(_settings.value("menu_animation_speed", 50)))


func _init() -> void:
	_tab_bar.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_tab_bar)
	_footer_bar.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_footer_bar)
	add_child(_help)
	_status.name = "Status"
	add_child(_status)
	_card_glow.name = "CardGlow"
	_card_glow.mouse_filter = MOUSE_FILTER_IGNORE
	_card_glow.painter = _draw_card_glow
	add_child(_card_glow)
	_tab_overlay.mouse_filter = MOUSE_FILTER_IGNORE
	_tab_overlay.draw.connect(_draw_tab_overlay)
	add_child(_tab_overlay)


func fade_out(done: Callable) -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	set_process(false)
	_help.hide()
	_status.hide()
	var ticks := BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	_fade = create_tween().bind_node(self)
	_fade.tween_property(self, "modulate:a", 0.0, ticks / 60.0)
	_fade.finished.connect(done, CONNECT_ONE_SHOT)


func open(save: bool, shared_bars_visible := false) -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	_closing = false
	_cards.forget()
	modulate.a = 1.0
	set_process(true)
	_save = save
	if not visible:
		_save_mix = 1.0 if save else 0.0
		_entry = 1.0 if shared_bars_visible else 0.0
		_background_entry = 0.0
		_show_underlay = shared_bars_visible
		_grid_entry = 0.0
		_opening_cards = true
		_opening_ticks = 0.0
		_keyboard_selection = false
		_pointer = Vector2(-1, -1)
		_operation = -1
		_move_source = 0
		_status.hide()
		_tab_bar.modulate.a = _entry
		_tab_bar.position = Vector2.ZERO if shared_bars_visible else \
			Vector2(TabGroup.entrance_offset(0, 1) * size.x / SCREEN.x, 0)
		_footer_bar.modulate.a = _entry
		_footer_bar.position = Vector2.ZERO
	show()
	queue_redraw()


func _process(delta: float) -> void:
	if not visible:
		return
	if _status_time > 0.0:
		_status_time -= delta
		if _status_time <= 0.0:
			_status.hide()
	var ticks := BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	var target_mix := 1.0 if _save else 0.0
	var moving := _entry < 1.0 or _background_entry < 1.0 or _grid_entry < 1.0 \
		or not is_equal_approx(_save_mix, target_mix)
	_entry = minf(1.0, _entry + minf(delta * 60.0 / ticks, 0.25))
	_background_entry = minf(1.0, _background_entry + minf(delta * 60.0 / ticks, 0.25))
	_save_mix = move_toward(_save_mix, target_mix, minf(delta * 60.0 / ticks, 0.25))
	if _grid_entry < 1.0:
		_opening_ticks += minf(delta * 60.0, 4.0) * 8.0 / ticks
		_grid_entry = minf(1.0, _opening_ticks / 15.0)
	if moving:
		queue_redraw()
		_tab_overlay.queue_redraw()
	var scale_factor := size / SCREEN
	var focused_card := _selected if _keyboard_selection else -1
	if not _keyboard_selection:
		for index in SLOT_COUNT:
			if _grid_rect(index).has_point(_pointer):
				focused_card = index
				break
	if focused_card >= 0:
		_glow_index = focused_card
	_card_glow.update(delta, focused_card >= 0, _card_open_progress(_glow_index) if _glow_index >= 0 else 0.0)
	_tab_overlay.queue_redraw()
	_tab_bar.scale = scale_factor
	_tab_bar.position = Vector2(TabGroup.entrance_offset(_entry * ticks, ticks) * scale_factor.x, 0)
	_tab_bar.modulate.a = _entry
	_footer_bar.scale = scale_factor
	_footer_bar.position.y = 46.0 * (1.0 - _entry) * scale_factor.y
	_footer_bar.modulate.a = _entry
	var description := ""
	var help_bounds := Rect2()
	TabGroup.select(_tab_buttons, _page)
	for index in _tab_buttons.size():
		var button := _tab_buttons[index]
		var row: Array = _rows[91 + index]
		var bounds := _button_rect(_tabs, row, TAB_ORIGIN)
		var hovered := bounds.has_point(_pointer)
		if index >= PAGE_COUNT:
			button.active = index - PAGE_COUNT == _operation
		button.set_external_focus(hovered)
		if hovered and PcHelp.enabled(_settings):
			description = row[6]
			help_bounds = Rect2(bounds.position * scale_factor, bounds.size * scale_factor)
	for index in 6:
		var row: Array = _rows[65 + index]
		var bounds := _button_rect(_footer, row, SystemBar.ORIGIN)
		var disabled_button := index == (0 if _save else 1) or (index == 0 and not can_save)
		SystemBar.set_enabled(_footer_buttons[index], not disabled_button)
		_footer_buttons[index].set_external_focus(bounds.has_point(_pointer) and not disabled_button)
		if bounds.has_point(_pointer) and PcHelp.enabled(_settings):
			description = row[6]
			help_bounds = Rect2(bounds.position * scale_factor, bounds.size * scale_factor)
	_help.present(description, help_bounds, size)


func handle_event(event: InputEvent) -> void:
	if _comment != null:
		if event.is_action_pressed("ui_cancel"):
			_finish_comment(false)
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("ui_accept"):
			_finish_comment(true)
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		_close()
		return
	if event is InputEventMouseMotion:
		_keyboard_selection = false
		_pointer = make_input_local(event).position * SCREEN / size
	elif (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed:
		_keyboard_selection = false
		var point: Vector2 = make_input_local(event).position * SCREEN / size
		_click(point, event.button_index if event is InputEventMouseButton else MOUSE_BUTTON_LEFT)
	elif event.is_action_pressed("ui_focus_next"):
		_keyboard_selection = true
		_select_page(posmod(_page + 1, PAGE_COUNT))
	elif event.is_action_pressed("ui_focus_prev"):
		_keyboard_selection = true
		_select_page(posmod(_page - 1, PAGE_COUNT))
	elif event.is_action_pressed("ui_left", true):
		_step_selection(-1)
	elif event.is_action_pressed("ui_right", true):
		_step_selection(1)
	elif event.is_action_pressed("ui_up", true):
		_step_selection(-3)
	elif event.is_action_pressed("ui_down", true):
		_step_selection(3)
	elif event.is_action_pressed("ui_accept"):
		if _keyboard_selection:
			_activate_slot(_page * SLOT_COUNT + _selected + 1)
		else:
			_keyboard_selection = true
	queue_redraw()


func _step_selection(offset: int) -> void:
	_keyboard_selection = true
	_selected = posmod(_selected + offset, SLOT_COUNT)


func _click(point: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_RIGHT:
		_close()
		return
	if button in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_select_page(clampi(_page + (-1 if button == MOUSE_BUTTON_WHEEL_UP else 1), 0, PAGE_COUNT - 1))
		return
	for index in SLOT_COUNT:
		if _grid_rect(index).has_point(point):
			_selected = index
			var slot := _page * SLOT_COUNT + index + 1
			if button == MOUSE_BUTTON_MIDDLE:
				lock_requested.emit(slot)
			elif button == MOUSE_BUTTON_LEFT:
				_activate_slot(slot)
			return
	if button != MOUSE_BUTTON_LEFT:
		return
	for index in PAGE_COUNT + 3:
		if _button_rect(_tabs, _rows[91 + index], TAB_ORIGIN).has_point(point):
			if index < PAGE_COUNT:
				_select_page(index)
			else:
				var operation := index - PAGE_COUNT
				_operation = -1 if _operation == operation else operation
				_move_source = 0
			return
	for index in 6:
		if _button_rect(_footer, _rows[65 + index], SystemBar.ORIGIN).has_point(point):
			match index:
				0, 1:
					if index != 0 or can_save:
						open(index == 0)
					else:
						_status_time = 3.0
						_status.present("Cannot save on the title screen." if _language == "en" \
							else "タイトル画面ではセーブできません。", size)
				5:
					_close()
				_:
					system_requested.emit(index)
			return


func _input(event: InputEvent) -> void:
	if _closing:
		if visible:
			get_viewport().set_input_as_handled()
		return
	if standalone and visible:
		if _comment != null:
			handle_event(event)
			return
		if _confirmation.visible:
			if InputEvents.is_cancel(event):
				get_viewport().set_input_as_handled()
				_confirmation.answer(false)
			return
		get_viewport().set_input_as_handled()
		handle_event(event)


## Fades the menu away, taking no more input, then runs `then`. A second call meanwhile is ignored.
func leave(then: Callable) -> void:
	if _closing:
		return
	_closing = true
	fade_out(func() -> void:
		_closing = false
		then.call())


## The menu fades away before it goes, as the original's does.
func _close() -> void:
	if _closing:
		return
	_finish_comment(false)
	_operation = -1
	_move_source = 0
	leave(func() -> void:
		hide()
		closed.emit())


func _select_page(page: int) -> void:
	if page != _page:
		_page = page
		_opening_cards = true
		_opening_ticks = 0.0
		_grid_entry = 0.0


func _activate_slot(slot: int) -> void:
	var store := _cards.store
	var entry := store.peek(slot)
	if _operation == -1:
		if not _save or slot <= Saves.SLOT_COUNT:
			slot_requested.emit(slot, _save)
	elif _operation == 0 and _move_source > 0:
		if slot != _move_source and slot <= Saves.SLOT_COUNT and not entry.get("locked", false):
			var source := _move_source
			_confirm_operation(4, 229, func(): return store.move_slot(source, slot))
	elif entry.has("snapshot") and not entry.get("locked", false):
		match _operation:
			0:
				if slot <= Saves.SLOT_COUNT:
					_move_source = slot
			1:
				_confirm_operation(5, 231, func(): return store.delete_slot(slot))
			2:
				_edit_comment(slot)


func _edit_comment(slot: int) -> void:
	_editing_slot = slot
	_comment = TextEdit.new()
	_comment.name = "SlotComment"
	_comment.text = _cards.comment_text(slot).left(80)
	_comment.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_comment.add_theme_font_override("font", _font)
	_comment.add_theme_font_size_override("font_size", 24)
	_comment.add_theme_color_override("font_color", Color.BLACK)
	_comment.add_theme_color_override("font_selected_color", Color.WHITE)
	_comment.add_theme_color_override("selection_color", Color("#1689ef"))
	var border := StyleBoxFlat.new()
	border.bg_color = Color.WHITE
	border.border_color = Color("#888888")
	border.set_border_width_all(1)
	_comment.add_theme_stylebox_override("normal", border)
	_comment.add_theme_stylebox_override("focus", border)
	add_child(_comment)
	var rect := _grid_rect((slot - 1) % SLOT_COUNT)
	_comment.position = (rect.position + Vector2(320, 54)) * size / SCREEN
	_comment.size = Vector2(305, 110) * size / SCREEN
	_comment.grab_focus()
	_comment.select_all()
	queue_redraw()


func _finish_comment(commit: bool) -> void:
	if _comment == null:
		return
	if commit and _cards.store.edit_comment(_editing_slot, _comment.text):
		_operation = -1
	remove_child(_comment)
	_comment.queue_free()
	_comment = null
	_editing_slot = 0
	queue_redraw()


func _confirm_operation(sequence: int, option: int, operation: Callable) -> void:
	confirm_action(sequence, "option_%d" % option, option, func():
		if operation.call():
			_operation = -1
			_move_source = 0
		queue_redraw())


func _slot_rect(index: int) -> Rect2:
	var row: Array = _rows[44 + index]
	return Rect2(Vector2(_rows[44 + index % 3][0], row[1]), Cards.CARD_SIZE)


func _grid_rect(index: int) -> Rect2:
	return _slot_rect(index)


func _card_open_progress(index: int) -> float:
	return SequentialFade.alpha(_opening_ticks, (index / 3) * 3, 6)


func _button_rect(atlas: Pages, row: Array, origin: Vector2) -> Rect2:
	var rect := atlas.bounds(atlas.first_page(row[3]))
	rect.position += origin + Vector2(row[0], row[1])
	return rect


func _draw_card_glow(_canvas: Control) -> void:
	if _cards == null or _glow_index < 0:
		return
	_card_glow.draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	_cards.draw_thumbnail(_card_glow, _page * SLOT_COUNT + _glow_index + 1,
		_grid_rect(_glow_index).position, Transform2D(0.0, size / SCREEN, 0.0, Vector2.ZERO))


func _draw_tab_overlay() -> void:
	if _cards == null or _new_icon == null:
		return
	var newest := _cards.store.newest_slot()
	if newest > 0 and _settings.value("option_150", 150) == 150:
		var row: Array = _rows[91 + (newest - 1) / SLOT_COUNT]
		_tab_overlay.draw_set_transform(_tab_bar.position, 0, size / SCREEN)
		_new_icon.draw_page(_tab_overlay, _new_icon.first_page(0),
			TAB_ORIGIN + Vector2(row[0] + 42, row[1] + 16), _entry)


func _draw() -> void:
	if _cards == null:
		return
	draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	if not _show_underlay:
		draw_rect(Rect2(Vector2.ZERO, SCREEN), Color.BLACK)
	draw_texture(_background[0], Vector2.ZERO, Color(1, 1, 1, _background_entry))
	if _save_mix > 0.0:
		draw_texture(_background[1], Vector2.ZERO, Color(1, 1, 1, _background_entry * _save_mix))
	for index in SLOT_COUNT:
		var rect := _grid_rect(index)
		var slot := _page * SLOT_COUNT + index + 1
		var focused := index == _selected if _keyboard_selection else rect.has_point(_pointer)
		var opacity := _card_open_progress(index)
		_cards.draw_card(self, slot, rect.position, false, focused or slot == _move_source,
			opacity, slot == _editing_slot, Transform2D(0.0, size / SCREEN, 0.0, Vector2.ZERO))
