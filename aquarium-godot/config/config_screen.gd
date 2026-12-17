extends Control

signal save_menu_requested(save: bool)
const BarMotion := preload("res://presentation/bar_motion.gd")


signal closed

const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Assets := preload("res://presentation/game_assets.gd")
const AtlasButton := preload("res://presentation/atlas_button.gd")
const TabGroup := preload("res://presentation/pc_tab_group.gd")
const SystemBar := preload("res://presentation/pc_system_bar.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const UiSounds := preload("res://presentation/ui_sounds.gd")
const ConfigSlider := preload("res://config/config_slider.gd")
const AssignmentPanel := preload("res://config/assignment_panel.gd")
const FontColorDropdown := preload("res://config/font_color_dropdown.gd")
const ORIGIN := Vector2(0, 94)
const TEXT_TAB := 3
const SOUND_TAB := 4
const TEXT_CHANNELS := ["text_red", "text_green", "text_blue"]
const VOICE_SAMPLES := ["system/02081.ogg", "voice/10553.ogg", "voice/20454.ogg", "voice/30001.ogg"]

var _layout: Layout
var _settings: Settings
var _assets: Assets
var _tab := -1
var _bindings: Array[Dictionary] = []
var _tab_buttons: Array[AtlasButton] = []
var _sounds := {}
var _assignments: AssignmentPanel
var _color_picker: FontColorDropdown
var _ducked: Array[int] = []
var _pitch_effect: AudioEffectPitchShift
var _speaker_index := -1
var _closing := false
var _speak_on_entry := true
## Set while the screen is only being built and drawn ahead of its use: it makes no sound.
var silent := false
var _can_save := false
var _shared_bars_visible := false
var _opening: Tween
var _opening_duration: float
var _confirmation_action: Callable
var _confirmation_preference: String
var _confirmation_disabled_option: int
var _footer_home: Array[Vector2] = []


func setup(layout: Layout, assets: Assets, settings: Settings, speak_on_entry: bool = true,
		can_save := false, shared_bars_visible := false) -> void:
	_layout = layout
	_assets = assets
	_settings = settings
	_speak_on_entry = speak_on_entry
	_can_save = can_save
	_shared_bars_visible = shared_bars_visible


func _ready() -> void:
	%Backdrop.texture = _layout.backdrop if _layout.backdrop != null else _assets.texture("config.background")
	SystemBar.setup_button(%Back, _layout.atlases.systembar, _layout.rows[70])
	%Back.pressed.connect(_back)
	_connect_focus(%Back, _layout.rows[70][6])
	_build_footer()
	%TextPreview.setup(_settings, _assets.root)
	%Help.setup(_assets.root, %TextPreview.sample_font())
	%GameSample.setup(_layout, _settings, _assets.root,
		%TextPreview.sample_font(), %TextPreview.sample_text())
	%Confirmation.setup(_layout.atlases.checkwindow, _layout.rows.slice(142, 145))
	%Confirmation.answered.connect(_answer_confirmation)
	%Confirmation.feedback.connect(_play_ui)
	%Sample.finished.connect(_clear_sample_effects)
	_sounds = UiSounds.load_streams(_assets.root)
	for tab in Layout.RANGES.size():
		var row: Array = _layout.rows[107 + tab]
		var button := TabGroup.create_button(_layout.atlases.tabbar, row, ORIGIN, 107 + tab)
		if button != null:
			button.pressed.connect(_open_tab.bind(tab))
			%Tabs.add_child(button)
			_connect_focus(button, row[6])
		_tab_buttons.append(button)
	_make_button(116, "tabbar", %Tabs, _request_reset)
	_open_tab(0)
	_start_entry()


## Work for a worker thread, done before CONFIG is first used: the interface font lacks the letters of
## the game font's name, and finding a system font with them costs tens of milliseconds, once.
func warm_text() -> Callable:
	var font: Font = %FontName.get_theme_font("font")
	var size: int = %FontName.get_theme_font_size("font_size")
	var shown: String = %TextPreview.font_name()
	return func() -> void: font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size)


## Shows or hides the game font's name as the text tab does, to draw its letters ahead.
func show_font_name(shown: bool) -> void:
	%FontName.text = %TextPreview.font_name()
	%FontName.visible = shown


func reopen(speak_on_entry: bool, can_save: bool, shared_bars_visible: bool) -> void:
	silent = false
	_speak_on_entry = speak_on_entry
	_can_save = can_save
	_shared_bars_visible = shared_bars_visible
	_closing = false
	modulate.a = 1.0
	%Back.disabled = false
	%Help.hide()
	%Tabs.position = Vector2.ZERO
	for index in _footer_home.size():
		_footer_controls()[index].position = _footer_home[index]
		_footer_controls()[index].modulate.a = 1.0
	SystemBar.set_enabled($Save, _can_save)
	if _opening != null and _opening.is_valid():
		_opening.kill()
	_refresh_tab()
	_start_entry()


func _start_entry() -> void:
	set_process(_speak_on_entry)
	if _speak_on_entry:
		_open_bars()
		if int(_settings.value("system_voice_enabled")) == 545:
			%EntryVoice.stream = _load_audio("system/02073.ogg")
			%EntryVoice.play()
	elif not silent:
		_play_ui("select")


func _open_bars() -> void:
	# CBar starts at zero opacity and reaches 256 in speed-dependent ticks.
	var ticks := BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	var bars: Array[Control] = [%Backdrop, %Page, %GameSample, %Speaker, %TextPreview, %FontName, %Controls]
	if not _shared_bars_visible:
		bars.append_array([%Tabs, %Back, $Save, $Load, $Config, $Title, $Exit])
	for bar: Control in bars:
		bar.modulate.a = 1.0 / 256.0
	var footer: Array[Control] = [%Back, $Save, $Load, $Config, $Title, $Exit]
	var positions: Array[Vector2] = []
	for control: Control in footer:
		positions.append(control.position)
	if not _shared_bars_visible:
		_set_entry_motion(0.0, ticks, footer, positions)
	_opening_duration = ticks / 60.0
	_opening = create_tween().set_parallel()
	_opening.pause()
	_opening.tween_method(_set_bar_opening.bind(bars, ticks), 0.0, float(ticks), _opening_duration)
	if not _shared_bars_visible:
		_opening.tween_method(_set_entry_motion.bind(ticks, footer, positions),
			0.0, float(ticks), _opening_duration)


func _process(delta: float) -> void:
	# A slow frame during menu creation must not consume the whole reveal.
	if not _opening.custom_step(minf(delta, _opening_duration / 4.0)):
		set_process(false)


func _set_bar_opening(elapsed: float, bars: Array[Control], ticks: int) -> void:
	var alpha := maxi(1, floori(clampf(elapsed, 0.0, ticks) * 256.0 / ticks)) / 256.0
	for bar: Control in bars:
		bar.modulate.a = alpha


func _set_entry_motion(elapsed: float, ticks: int,
		footer: Array[Control], positions: Array[Vector2]) -> void:
	var remaining := 1.0 - BarMotion.travel(floorf(elapsed), ticks)
	%Tabs.position.x = TabGroup.entrance_offset(elapsed, ticks)
	for index in footer.size():
		footer[index].position = positions[index] + Vector2(0, int(46.0 * remaining))


func _open_tab(tab: int) -> void:
	if _tab == tab or _closing or %Confirmation.visible:
		return
	if _tab >= 0:
		_play_ui("select")
		%Sample.stop()
		_clear_sample_effects()
	_tab = tab
	_assignments = null
	_color_picker = null
	_help("")
	for child: Node in %Controls.get_children():
		%Controls.remove_child(child)
		child.queue_free()
	_bindings.clear()
	TabGroup.select(_tab_buttons, tab)
	_layout.tab_page(tab)
	var body: Variant = _layout.atlases.config
	%Page.texture = body.region_texture(body.first_page(tab))
	%GameSample.visible = tab == 0
	%Speaker.visible = tab == SOUND_TAB
	%TextPreview.visible = tab == TEXT_TAB
	%FontName.visible = tab == TEXT_TAB
	if tab == TEXT_TAB and not _layout.swatches.is_empty():
		_build_color_picker()
	if tab >= 5:
		_assignments = AssignmentPanel.new()
		_assignments.name = "Assignments"
		_assignments.setup(tab, _settings, _layout)
		_assignments.hover_description.connect(_help)
		_assignments.operation_feedback.connect(_play_ui)
		%Controls.add_child(_assignments)
	for binding: Dictionary in _layout.controls(tab):
		var index := int(binding.row)
		var row: Array = _layout.rows[index]
		var control: Control
		if binding.kind == "slider":
			var slider := ConfigSlider.new()
			control = slider
			slider.setup(_layout.atlases.slider, ORIGIN + Vector2(row[0], row[1]), row[2])
			slider.name = "Row%d" % index
			%Controls.add_child(slider)
			slider.value_changed.connect(_slider_changed.bind(binding))
			_connect_focus(slider, row[6])
		else:
			control = _make_button(index, binding.atlas, %Controls, _activate.bind(binding))
		if control != null:
			var displayed := binding.duplicate()
			displayed.control = control
			_bindings.append(displayed)
	_refresh_tab()
	if tab == TEXT_TAB:
		%TextPreview.preview()
	if _tab_buttons[tab] != null:
		_tab_buttons[tab].grab_focus()
	_help("")


func _make_button(index: int, atlas: String, parent: Control, action: Callable) -> AtlasButton:
	var row: Array = _layout.rows[index]
	var button := TabGroup.create_button(_layout.atlases[atlas], row, ORIGIN, index)
	if button == null:
		return null
	button.pressed.connect(action)
	parent.add_child(button)
	_connect_focus(button, row[6])
	return button


func _connect_focus(control: Control, text: String) -> void:
	control.mouse_entered.connect(_mouse_hover.bind(control))
	control.mouse_entered.connect(_show_control_help.bind(control, text))
	control.mouse_exited.connect(_help.bind(""))
	control.focus_entered.connect(_keyboard_focus.bind(control, text))


func _focus_sound(_control: Control) -> void:
	_play_ui("cursor")


func _mouse_hover(control: Control) -> void:
	if control is AtlasButton:
		control.highlight_focus = false
	_focus_sound(control)


func _keyboard_focus(control: Control, text: String) -> void:
	var from_keyboard := not control.get_global_rect().has_point(get_global_mouse_position())
	if control is AtlasButton:
		control.highlight_focus = from_keyboard
	if from_keyboard:
		_focus_sound(control)
		_show_control_help(control, text)


func _show_control_help(control: Control, text: String) -> void:
	_help(text, control.get_global_rect())
	if _tab == 0:
		for binding: Dictionary in _bindings:
			if binding.control == control and binding.kind == "option":
				%GameSample.preview_option(_key(binding), binding.get("option", binding.row))
				break


func _help(text: String, bounds := Rect2()) -> void:
	if text.is_empty() and _tab == 0:
		%GameSample.preview_option()
	if %Confirmation.visible:
		return
	%Help.present(text if PcHelp.enabled(_settings) else "",
		get_global_transform().affine_inverse() * bounds, size)


func _footer_controls() -> Array[Control]:
	return [$Save, $Load, $Config, $Title, $Exit, %Back]


func _build_footer() -> void:
	var names := ["Save", "Load", "Config", "Title", "Exit"]
	_footer_home.clear()
	for i in names.size():
		var button := AtlasButton.new()
		button.name = names[i]
		SystemBar.setup_button(button, _layout.atlases.systembar, _layout.rows[65 + i])
		SystemBar.set_enabled(button, i != 2 and (i != 0 or _can_save))
		if i < 2:
			button.pressed.connect(save_menu_requested.emit.bind(i == 0))
		if i == 3:
			button.pressed.connect(_return_to_title)
		elif i == 4:
			button.pressed.connect(_exit_game)
		add_child(button)
		_connect_focus(button, _layout.rows[65 + i][6])
	_footer_home = []
	for control in _footer_controls():
		_footer_home.append(control.position)


func _build_color_picker() -> void:
	var row: Array = _layout.rows[286]
	var names: Array[String] = []
	var colors: Array[Color] = []
	for index in _layout.swatches.size():
		names.append(_layout.swatches[index][0])
		colors.append(Color(
			_text_channel_value(0, index) / 100.0,
			_text_channel_value(1, index) / 100.0,
			_text_channel_value(2, index) / 100.0,
		))
	_color_picker = FontColorDropdown.new()
	_color_picker.name = "TextColor"
	_color_picker.setup_dropdown(_layout.atlases.config, ORIGIN + Vector2(row[0], row[1]),
		names, colors, %TextPreview.sample_font())
	_color_picker.item_selected.connect(_select_text_color)
	_color_picker.hover_description.connect(_help)
	_color_picker.pressed.connect(_play_ui.bind("select"))
	%Controls.add_child(_color_picker)
	_connect_focus(_color_picker, row[6])


func _select_text_color(_index: int) -> void:
	_play_ui("select")
	_refresh_tab()
	%TextPreview.preview()


func _text_color_key(channel: String, swatch: int) -> String:
	# Keep the existing preference keys for the catch-all "Other" swatch.
	return channel if swatch == _layout.swatches.size() - 1 else "%s_%d" % [channel, swatch]


func _text_channel_value(channel: int, swatch: int) -> int:
	var fallback := roundi(float(_layout.swatches[swatch][2 + channel]) * 100.0 / 16.0)
	return int(_settings.value(_text_color_key(TEXT_CHANNELS[channel], swatch), fallback))


func _exit_game() -> void:
	_confirm_action(13, "confirm_exit", 243, _quit_with_farewell)


func _quit_with_farewell() -> void:
	if int(_settings.value("exit_message")) == 0:
		get_tree().quit()
		return
	_closing = true
	_help("")
	%Sample.stop()
	_clear_sample_effects()
	%EntryVoice.stop()
	if int(_settings.value("system_voice_enabled")) == 545:
		%EntryVoice.stream = _load_audio("voice/100301d.ogg")
		if %EntryVoice.stream != null:
			%EntryVoice.play()
	%ExitShade.show()
	var farewell: TextureRect = %ExitMessage
	farewell.texture = Assets.load_image("system/exitmessage")
	farewell.show()
	# Original SYSTEM exit: 60 ticks for the message, 120 for fade, then 120 to wait.
	var exit_animation := create_tween().bind_node(self).set_parallel()
	exit_animation.tween_property(%ExitShade, "color:a", 1.0, 2.0)
	exit_animation.tween_property(farewell, "modulate:a", 1.0, 1.0)
	exit_animation.tween_property(farewell, "position:x", 1477.0, 1.0).set_ease(Tween.EASE_OUT)
	await exit_animation.finished
	await get_tree().create_timer(2.0).timeout
	if %EntryVoice.playing:
		await %EntryVoice.finished
	get_tree().quit()


func _return_to_title() -> void:
	_confirm_action(12, "option_245", 245, _back)


func _confirm_action(sequence: int, preference: String, confirm_option: int, action: Callable) -> void:
	if _closing or %Confirmation.visible:
		return
	if int(_settings.value(preference, confirm_option)) != confirm_option:
		_play_ui("select")
		action.call()
		return
	_play_ui("menu")
	_confirmation_action = action
	_confirmation_preference = preference
	_confirmation_disabled_option = confirm_option + 1
	if _assignments != null:
		_assignments.cancel_drag()
		_assignments.set_input_enabled(false)
	%Confirmation.ask(sequence, float(_settings.value("menu_animation_speed", 50)))


func _answer_confirmation(yes: bool, skip_next_time: bool) -> void:
	_help("")
	var action := _confirmation_action
	_confirmation_action = Callable()
	if _assignments != null:
		_assignments.set_input_enabled(true)
	if not yes:
		return
	action.call()
	if skip_next_time:
		_settings.set_value(_confirmation_preference, _confirmation_disabled_option)
		_refresh_tab()


func _refresh_tab() -> void:
	if _tab == 0:
		%GameSample.queue_redraw()
	elif _tab == TEXT_TAB:
		%FontName.text = %TextPreview.font_name()
		if _color_picker != null:
			var swatch := _color_picker.selected
			if bool(_settings.value("option_291", false)):
				swatch = _layout.swatches.size() - 1
			%TextPreview.sample_color = Color(
				_text_channel_value(0, swatch) / 100.0,
				_text_channel_value(1, swatch) / 100.0,
				_text_channel_value(2, swatch) / 100.0,
			)
			for index in _layout.swatches.size():
				_color_picker.set_item_color(index, Color(
					_text_channel_value(0, index) / 100.0,
					_text_channel_value(1, index) / 100.0,
					_text_channel_value(2, index) / 100.0,
				))
	if _tab == SOUND_TAB:
		var speaker := clampi(int(_settings.value("sound_character")) - 530, 0, 3)
		if _speaker_index != speaker:
			var cards := [171, 172, 173, 185]
			%Speaker.texture = _layout.atlases.config.region_texture(cards[speaker])
			_speaker_index = speaker
	var tint := Color(
		float(_settings.value("menu_red")) / 100.0,
		float(_settings.value("menu_green")) / 100.0,
		float(_settings.value("menu_blue")) / 100.0,
		float(_settings.value("menu_opacity")) / 100.0
	)
	%Backdrop.modulate = tint
	if _assignments != null:
		_assignments.refresh()
	for binding: Dictionary in _bindings:
		var control: Control = binding.control
		var current: Variant = _settings.value(_key(binding), binding.initial)
		match binding.kind:
			"slider":
				if _color_picker != null and binding.key in TEXT_CHANNELS:
					current = _text_channel_value(TEXT_CHANNELS.find(binding.key), _color_picker.selected)
				(control as Range).set_value_no_signal(float(current))
			"check":
				(control as AtlasButton).active = bool(current)
			"option":
				(control as AtlasButton).active = current == binding.get("option", binding.row)
			_:
				(control as AtlasButton).active = true


func _key(binding: Dictionary) -> String:
	if int(binding.row) in [324, 325, 326]:
		return "%s_%d" % [binding.key, int(_settings.value("sound_character"))]
	if _color_picker != null and binding.key in TEXT_CHANNELS:
		return _text_color_key(binding.key, _color_picker.selected)
	return binding.key


func _slider_changed(value: float, binding: Dictionary) -> void:
	if _closing or %Confirmation.visible:
		return
	if int(binding.row) == 255:
		_settings.set_values({
			"option_255": int(value), "option_256": int(value), "option_257": int(value),
			"option_258": int(value), "menu_animation_speed": int(value),
		})
	else:
		_settings.set_value(_key(binding), int(value))
	_refresh_tab()
	if _tab == TEXT_TAB:
		%TextPreview.preview(_key(binding))


func _activate(binding: Dictionary) -> void:
	if _closing or %Confirmation.visible:
		return
	var index := int(binding.row)
	var key := _key(binding)
	_play_ui("select")
	match binding.kind:
		"option":
			_settings.set_value(key, binding.get("option", index))
		"check":
			_settings.set_value(key, not bool(_settings.value(key, binding.initial)))
		"action":
			_perform_action(index)
	_refresh_tab()
	if _tab == TEXT_TAB:
		%TextPreview.preview()


func _perform_action(index: int) -> void:
	if Layout.SOUND_ACTIONS.has(index):
		var action: Array = Layout.SOUND_ACTIONS[index]
		_preview(action[0], action[1])
	elif index == 323:
		var speaker := clampi(int(_settings.value("sound_character")) - 530, 0, 3)
		var enabled := int(_settings.value("character_voice_enabled_%d" % (530 + speaker), 324)) == 324
		if enabled:
			var volume := int(_settings.value("speaker_volume_%d" % (530 + speaker), 100))
			_preview(VOICE_SAMPLES[speaker], "CharacterVoice", volume)
	elif index == 290:
		if _color_picker != null:
			var keys: Array[String] = []
			for channel: String in TEXT_CHANNELS:
				keys.append(_text_color_key(channel, _color_picker.selected))
			_settings.reset(keys)
	elif index in [263, 264]:
		%TextPreview.cycle_font(1 if index == 264 else -1)
	else:
		_play_ui("fail")


func _preview(path: String, bus: String, volume: int = 100) -> void:
	%Sample.stop()
	_clear_sample_effects()
	%Sample.stream = _load_audio(path)
	if %Sample.stream == null:
		_play_ui("fail")
		return
	%Sample.bus = bus
	%Sample.volume_db = linear_to_db(maxf(0.0001, volume / 100.0))
	%Sample.pitch_scale = 1.0
	if bus == "CharacterVoice":
		var speed := 1.0 + int(_settings.value("voice_speed")) * 0.02
		%Sample.pitch_scale = speed
		if speed > 1.0:
			_pitch_effect = AudioEffectPitchShift.new()
			_pitch_effect.pitch_scale = 1.0 / speed
			AudioServer.add_bus_effect(AudioServer.get_bus_index("CharacterVoice"), _pitch_effect)
	if bus in ["CharacterVoice", "SystemVoice"]:
		for role: String in ["Music", "Effects"]:
			if bool(_settings.value("duck_%s_for_voice" % role.to_lower(), false)):
				var index := AudioServer.get_bus_index(role)
				_ducked.append(index)
				AudioServer.set_bus_volume_db(index, AudioServer.get_bus_volume_db(index) - 6.0206)
	%Sample.play()


func _clear_sample_effects() -> void:
	if _pitch_effect != null:
		var index := AudioServer.get_bus_index("CharacterVoice")
		for effect_index in AudioServer.get_bus_effect_count(index):
			if AudioServer.get_bus_effect(index, effect_index) == _pitch_effect:
				AudioServer.remove_bus_effect(index, effect_index)
				break
		_pitch_effect = null
	for index: int in _ducked:
		var name := str(AudioServer.get_bus_name(index)).to_lower()
		var gain := float(_settings.value(name + "_volume")) / 100.0
		AudioServer.set_bus_volume_db(index, linear_to_db(maxf(0.0001, gain)))
	_ducked.clear()


func _load_audio(path: String) -> AudioStreamOggVorbis:
	var file := _assets.root.path_join(path)
	return AudioStreamOggVorbis.load_from_file(file) if FileAccess.file_exists(file) else null


func _play_ui(name: String) -> void:
	if _closing and name != "cancel":
		return
	%UiSound.stream = _sounds.get(name)
	%UiSound.play()


func _request_reset() -> void:
	_confirm_action(6, "confirm_reset", 233, _reset_tab)


func _reset_tab() -> void:
	var keys: Array[String] = []
	for binding: Dictionary in _bindings:
		if binding.kind != "action":
			keys.append(_key(binding))
	if _tab == TEXT_TAB:
		keys.append("text_font")
		keys.append("text_font_family")
		for swatch in _layout.swatches.size():
			for channel: String in TEXT_CHANNELS:
				keys.append(_text_color_key(channel, swatch))
	elif _tab == SOUND_TAB:
		for speaker in range(530, 534):
			keys.append("character_voice_enabled_%d" % speaker)
			keys.append("speaker_volume_%d" % speaker)
	if _assignments != null:
		_assignments.reset()
	_settings.reset(keys)
	_refresh_tab()
	if _tab == TEXT_TAB:
		%TextPreview.preview()


func _input(event: InputEvent) -> void:
	if _is_back_event(event):
		get_viewport().set_input_as_handled()
		if %Confirmation.visible:
			%Confirmation.answer(false)
		elif _assignments != null and get_viewport().gui_get_drag_data() != null:
			_assignments.cancel_drag()
		else:
			_back()
		return
	if %Confirmation.visible:
		return
	if event is InputEventMouseMotion:
		var focused := get_viewport().gui_get_focus_owner() as AtlasButton
		if focused != null and focused.highlight_focus:
			focused.highlight_focus = false


func set_save_menu_overlay(active: bool) -> void:
	if active:
		%Help.hide()


func _is_back_event(event: InputEvent) -> bool:
	return InputEvents.is_cancel(event)


func _back() -> void:
	if _closing or %Confirmation.visible:
		return
	_closing = true
	%Back.disabled = true
	%Sample.stop()
	_clear_sample_effects()
	_play_ui("cancel")
	var speed := roundi(float(_settings.value("menu_animation_speed", 50)) * 32.0 / 100.0)
	var ticks := maxi(1, (32 - speed) / 2)
	var closing := create_tween()
	closing.tween_property(self, "modulate:a", 0.0, ticks / 60.0)
	await closing.finished
	if %UiSound.playing:
		await %UiSound.finished
	closed.emit()


func _exit_tree() -> void:
	_clear_sample_effects()
