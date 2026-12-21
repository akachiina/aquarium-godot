extends Control

signal exit_requested
signal save_menu_requested(save: bool, play_select: bool)
const Feedback := preload("res://presentation/feedback_events.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")


signal closed
signal mod_preview_changed(data: Dictionary)

const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Assets := preload("res://presentation/game_assets.gd")
const AtlasButton := preload("res://presentation/atlas_button.gd")
const TabGroup := preload("res://presentation/pc_tab_group.gd")
const SystemBar := preload("res://presentation/pc_system_bar.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const VoiceTempo := preload("res://presentation/voice_tempo.gd")
const UiSounds := preload("res://presentation/ui_sounds.gd")
const Notice := preload("res://presentation/system_notice.gd")
const ConfigSlider := preload("res://config/config_slider.gd")
const AssignmentPanel := preload("res://config/assignment_panel.gd")
const FontColorDropdown := preload("res://config/font_color_dropdown.gd")
const FontDialog := preload("res://config/config_font_dialog.gd")
const ModSurfaces := preload("res://mods/mod_surfaces.gd")
const ModUi := preload("res://mods/ui/mod_ui.gd")
const ModUiLocale := preload("res://presentation/ui_locale.gd")
const EXTENSION_TAB := 9
const MOD_PREVIEW_TARGET := "config/game_preview"
const ORIGIN := Vector2(0, 94)
const TEXT_TAB := 3
const SOUND_TAB := 4
const TEXT_CHANNELS := ["text_red", "text_green", "text_blue"]
const VOICE_SAMPLES := ["system/02081.ogg", "voice/10553.ogg", "voice/20454.ogg", "voice/30001.ogg"]

var _layout: Layout
var _settings: Settings
var _notice: Notice
var _assets: Assets
var _tab := -1
var _bindings: Array[Dictionary] = []
var _tab_buttons: Array[AtlasButton] = []
var _sounds := {}
var _assignments: AssignmentPanel
var _color_picker: FontColorDropdown
var _font_picker: FontDialog
var _ducked: Array[int] = []
var _speaker_index := -1
var _closing := false
var _speak_on_entry := true
## Set while the screen is only being built and drawn ahead of its use: it makes no sound.
var silent := false
var _can_save := false
var _shared_footer_visible := false
var _opening: Tween
var _instant_tabs := false
var _previous_wallpaper: TextureRect
var _confirmation_action: Callable
var _confirmation_preference: String
var _confirmation_disabled_option: int
var _footer_home: Array[Vector2] = []
var mod_locale_factory := Callable()
var mod_surfaces: ModSurfaces
var mod_config_pages: Array[Dictionary] = []
var mod_config_page_factory := Callable()
var _extension_tab: Button
var _native_reset: AtlasButton
var _extension_ui: ModUi
var _extension_body: VBoxContainer
var _extension_id := ""
var _mod_preview_initialized := false
var _mod_preview_host: Control
var _mod_preview_override := {}
var _mod_preview_snapshot := {}
var _sample_music_track := 0


func setup(layout: Layout, assets: Assets, settings: Settings, speak_on_entry: bool = true,
		can_save := false, shared_bars_visible := false, notice: Notice = null) -> void:
	_layout = layout
	_assets = assets
	_instant_tabs = TabGroup.instant_native_entrance(assets.root)
	_settings = settings
	_notice = notice
	_speak_on_entry = speak_on_entry
	_can_save = can_save
	_shared_footer_visible = shared_bars_visible


func _ready() -> void:
	%Backdrop.texture = _layout.backdrop if _layout.backdrop != null else _assets.texture("config.background")
	SystemBar.setup_button(%Back, _layout.atlases.systembar, _layout.rows[70])
	%Back.pressed.connect(_back)
	_connect_focus(%Back, _layout.rows[70][6], 70)
	_build_footer()
	%TextPreview.setup(_settings, _assets.root)
	%Help.setup(_assets.root, %TextPreview.sample_font(), _settings)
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
			_connect_focus(button, row[6], 107 + tab)
		_tab_buttons.append(button)
	_native_reset = _make_button(116, "tabbar", %Tabs, _request_reset)
	if not mod_config_pages.is_empty() and mod_config_page_factory.is_valid():
		_build_extension_tab()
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
	_shared_footer_visible = shared_bars_visible
	_closing = false
	modulate.a = 1.0
	for control: Control in _body_controls():
		control.modulate.a = 1.0
	%Back.disabled = false
	%Help.hide()
	%Tabs.position = Vector2.ZERO
	%Tabs.modulate.a = 1.0
	for index in _footer_home.size():
		_footer_controls()[index].position = _footer_home[index]
		_footer_controls()[index].modulate.a = 1.0
	if _opening != null and _opening.is_valid():
		_opening.kill()
	_refresh_tab()
	_sync_mod_locale()
	_start_entry()


func _start_entry() -> void:
	_mount_mod_preview()
	set_process(_speak_on_entry)
	if _speak_on_entry:
		_open_bars()
		if int(_settings.value("system_voice_enabled")) == 545:
			%EntryVoice.stream = _load_audio("system/02073.ogg")
			%EntryVoice.play()
	elif not silent:
		_play_ui("select")


func set_sample_music(track: int) -> void:
	%GameSample.set_sample_music(track)
	_sample_music_track = maxi(0, track)
	_refresh_mod_preview()


func _mount_mod_preview() -> void:
	if silent or mod_surfaces == null or _mod_preview_initialized:
		return
	_mod_preview_initialized = true
	var sample := %GameSample as Control
	var opacity: float = mod_surfaces.property_value(MOD_PREVIEW_TARGET, "opacity_scale")
	if mod_surfaces.has_replacement(MOD_PREVIEW_TARGET):
		var data := _mod_preview_data()
		var view := mod_surfaces.make_passive_replacement(MOD_PREVIEW_TARGET, {
			"data": data, "view_changed": mod_preview_changed,
		})
		if view != null:
			_mod_preview_snapshot = data
			_mod_preview_host = Control.new()
			_mod_preview_host.name = "ModGamePreview"
			_mod_preview_host.clip_contents = true
			_mod_preview_host.position = sample.position
			_mod_preview_host.size = sample.size
			_mod_preview_host.modulate.a = sample.modulate.a
			_mod_preview_host.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
			_mod_preview_host.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
			add_child(_mod_preview_host)
			move_child(_mod_preview_host, sample.get_index())
			# Compose the patch with the screen fade without owning the mod's animation.
			var opacity_layer := Control.new()
			opacity_layer.name = "PreviewOpacity"
			opacity_layer.modulate.a = opacity
			_mod_preview_host.add_child(opacity_layer)
			opacity_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			opacity_layer.add_child(view)
			view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			_sync_game_preview_visibility()
			return
	# Keep the same canvas draw and fade when no replacement is mounted.
	sample.self_modulate.a *= opacity


func _sync_game_preview_visibility() -> void:
	%GameSample.visible = _tab == 0 and _mod_preview_host == null
	if _mod_preview_host != null:
		_mod_preview_host.visible = _tab == 0
		_mod_preview_host.process_mode = Node.PROCESS_MODE_INHERIT if _tab == 0 else Node.PROCESS_MODE_DISABLED
		_refresh_mod_preview()


func _preview_game_option(key := "", value: Variant = null) -> void:
	%GameSample.preview_option(key, value)
	if _mod_preview_host != null:
		_mod_preview_override = {} if key.is_empty() else {key: value}
		_refresh_mod_preview()


func _preview_setting(key: String, fallback: Variant) -> Variant:
	return _mod_preview_override.get(key, _settings.value(key, fallback))


func _mod_preview_data() -> Dictionary:
	return {
		"text": %TextPreview.sample_text(),
		"ui_language": str(_settings.value("ui_language", "en")),
		"music_track": _sample_music_track,
		"textbox_opacity": clampf(float(_settings.value("textbox_opacity", 75)) / 100.0, 0.0, 1.0),
		"save_panel": _preview_setting("save_panel", 146) == 146,
		"quick_config_panel": _mod_preview_override.get("quick_config_panel") == 148,
		"new_save_badge": _preview_setting("save_panel", 146) == 146 \
			and _settings.value("option_150", 150) == 150 and _mod_preview_override.get("option_150") != 151,
		"voice_progress": _preview_setting("option_152", 153) == 152,
		"auto_progress": _preview_setting("option_154", 155) == 154,
		"show_music_name": _preview_setting("option_156", 157) == 156,
		"viewed_icon": _preview_setting("option_167", 168) == 167,
		"standby_icon": _preview_setting("option_169", 170) == 169,
		"underline": _preview_setting("option_171", 172) == 171,
	}


func _refresh_mod_preview() -> void:
	if _mod_preview_host == null or _tab != 0:
		return
	var data := _mod_preview_data()
	if data != _mod_preview_snapshot:
		_mod_preview_snapshot = data
		mod_preview_changed.emit(data.duplicate(true))


func set_previous_wallpaper(texture: Texture2D) -> void:
	if _previous_wallpaper == null:
		if texture == null:
			return
		_previous_wallpaper = TextureRect.new()
		_previous_wallpaper.name = "PreviousWallpaper"
		_previous_wallpaper.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_previous_wallpaper.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_previous_wallpaper)
		move_child(_previous_wallpaper, %Backdrop.get_index())
		_previous_wallpaper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_previous_wallpaper.texture = texture
	_previous_wallpaper.modulate.a = 1.0
	_previous_wallpaper.visible = texture != null


func _body_controls() -> Array[Control]:
	var preview: Control = _mod_preview_host if _mod_preview_host != null else %GameSample
	return [%Backdrop, %Page, preview, %Speaker, %TextPreview, %FontName, %Controls]


func _open_bars() -> void:
	# CBar starts at zero opacity and reaches 256 in speed-dependent ticks.
	var ticks := BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	var bars := _body_controls()
	for bar: Control in bars:
		bar.modulate.a = 1.0 / 256.0
	if _previous_wallpaper != null and _previous_wallpaper.texture != null:
		%Backdrop.modulate.a = 0.0
	var footer: Array[Control] = [%Back, $Save, $Load, $Config, $Title, $Exit]
	var positions: Array[Vector2] = []
	for control: Control in footer:
		positions.append(control.position)
	_set_entry_motion(0.0, ticks, footer, positions)
	var duration := ticks / 60.0
	_opening = create_tween().set_parallel()
	_opening.pause()
	_opening.tween_method(_set_bar_opening.bind(bars, ticks), 0.0, float(ticks), duration)
	_opening.tween_method(_set_entry_motion.bind(ticks, footer, positions),
		0.0, float(ticks), duration)


func _process(delta: float) -> void:
	# Keep the same discrete clock even when opening the menu took a slow frame.
	if not _opening.custom_step(minf(delta, 1.0 / 30.0)):
		set_process(false)


func _set_bar_opening(elapsed: float, bars: Array[Control], ticks: int) -> void:
	var level := floori(clampf(elapsed, 0.0, ticks) * 256.0 / ticks)
	for bar: Control in bars:
		bar.modulate.a = maxi(1, level) / 256.0
	if _previous_wallpaper != null and _previous_wallpaper.texture != null:
		# CMenuWallPaper draws the old image first, then the new one with the opposite weight.
		var frame := clampi(floori(elapsed), 0, ticks)
		var wallpaper_level := 256 * frame / ticks
		_previous_wallpaper.modulate.a = mini(255, 256 - wallpaper_level) / 255.0
		%Backdrop.modulate.a = mini(255, wallpaper_level) / 255.0
		if wallpaper_level == 256:
			set_previous_wallpaper(null)


func _set_entry_motion(elapsed: float, ticks: int,
		footer: Array[Control], positions: Array[Vector2]) -> void:
	%Tabs.position.x = TabGroup.native_entrance_offset(elapsed, 1 if _instant_tabs else ticks)
	var alpha := SystemBar.opacity_at(elapsed, ticks, true)
	%Tabs.modulate.a = alpha
	if _shared_footer_visible:
		return
	for index in footer.size():
		footer[index].position = positions[index] + Vector2(0, SystemBar.entrance_offset(elapsed, ticks))
		footer[index].modulate.a = alpha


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
	_extension_body = null
	_help("")
	for child: Node in %Controls.get_children():
		%Controls.remove_child(child)
		child.queue_free()
	_bindings.clear()
	TabGroup.select(_tab_buttons, tab)
	if _extension_tab != null:
		_extension_ui.set_tab_selected(_extension_tab, tab == EXTENSION_TAB)
		if _native_reset != null:
			_native_reset.visible = tab != EXTENSION_TAB
	%Page.visible = tab != EXTENSION_TAB
	if tab == EXTENSION_TAB:
		_sync_game_preview_visibility()
		%Speaker.hide()
		%TextPreview.hide()
		%FontName.hide()
		_layout.tab_page(-1)
		_mount_extension_panel()
		_extension_tab.grab_focus()
		_help("")
		return
	_layout.tab_page(tab)
	var body: Variant = _layout.atlases.config
	%Page.texture = body.region_texture(body.first_page(tab))
	_sync_game_preview_visibility()
	%Speaker.visible = tab == SOUND_TAB
	%TextPreview.visible = tab == TEXT_TAB
	%FontName.visible = tab == TEXT_TAB
	if tab == TEXT_TAB:
		_make_sample_switch()
		if not _layout.swatches.is_empty():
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
			_connect_focus(slider, row[6], index)
		else:
			control = _make_button(index, binding.atlas, %Controls, _activate.bind(binding))
		if control != null:
			var displayed := binding.duplicate()
			displayed.control = control
			_bindings.append(displayed)
	_refresh_tab()
	_sync_mod_locale()
	if tab == TEXT_TAB:
		%TextPreview.preview()
	if _tab_buttons[tab] != null:
		_tab_buttons[tab].grab_focus()
	_help("")


func _build_extension_tab() -> void:
	_extension_ui = ModUi.new(%TextPreview.sample_font())
	var japanese := str(_settings.value("ui_language")) == "jp"
	var caption: String = mod_config_pages[0].caption if mod_config_pages.size() == 1 else \
			ModUiLocale.text("aquarium.config.mod_pages", "MOD 設定" if japanese else "MODS")
	_extension_tab = _extension_ui.make_tab(caption, _open_tab.bind(EXTENSION_TAB))
	_extension_tab.name = "ModConfigTab"
	var previous: AtlasButton = _tab_buttons.back()
	var x := previous.position.x + previous.size.x + 11.0 if previous != null else 1702.0
	var y := previous.position.y if previous != null else 26.0
	const TAB_WIDTH := 148.0
	# Fit the additional tab into the existing strip without moving Restore.
	var left := x
	for button: AtlasButton in _tab_buttons:
		if button != null:
			left = minf(left, button.position.x)
	var right := _native_reset.position.x - 11.0 if _native_reset != null else 1896.0
	var fit := clampf((right - left) / (x + TAB_WIDTH - left), 0.01, 1.0)
	for button: AtlasButton in _tab_buttons:
		if button != null:
			button.position.x = left + (button.position.x - left) * fit
			button.scale.x = fit
	_extension_tab.custom_minimum_size.x = 0.0
	_extension_tab.position = Vector2(left + (x - left) * fit, y)
	_extension_tab.size = Vector2(TAB_WIDTH * fit, 94.0 - y)
	_extension_tab.clip_text = true
	%Tabs.add_child(_extension_tab)
	if previous != null:
		previous.focus_neighbor_right = previous.get_path_to(_extension_tab)
		_extension_tab.focus_neighbor_left = _extension_tab.get_path_to(previous)
	_connect_focus(_extension_tab, caption)


func _mount_extension_panel() -> void:
	var panel := _extension_ui.make_panel()
	panel.name = "ModConfigPanel"
	panel.position = Vector2(24, 94)
	panel.size = Vector2(1872, 924)
	%Controls.add_child(panel)
	var margins := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margins.add_theme_constant_override("margin_" + side, 52 if side in ["left", "right"] else 41)
	panel.add_child(margins)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 22)
	margins.add_child(column)
	if mod_config_pages.size() > 1:
		var picker := _extension_ui.make_selector()
		picker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		picker.custom_minimum_size.x = 320
		column.add_child(picker)
		for index in mod_config_pages.size():
			var page: Dictionary = mod_config_pages[index]
			picker.add_item(page.caption)
			if page.id == _extension_id:
				picker.select(index)
		picker.item_selected.connect(func(index: int) -> void: _mount_extension_page(mod_config_pages[index].id))
		if picker.selected < 0:
			picker.select(0)
		_extension_id = mod_config_pages[picker.selected].id
	_extension_body = VBoxContainer.new()
	_extension_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_extension_body)
	_mount_extension_page(mod_config_pages[0].id if _extension_id.is_empty() else _extension_id)


func _mount_extension_page(id: String) -> void:
	_extension_id = id
	if _native_reset != null:
		_native_reset.visible = _extension_restore().is_valid()
	for child: Node in _extension_body.get_children():
		_extension_body.remove_child(child)
		child.queue_free()
	var page := mod_config_page_factory.call(id) as Control
	if page == null:
		page = _extension_ui.make_label(ModUiLocale.text("aquarium.config.mod_page_unavailable", "This mod's settings could not be opened."))
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_extension_body.add_child(page)


func _sync_mod_locale() -> void:
	var previous := %Controls.get_node_or_null("ModInterfaceLanguage")
	if previous != null:
		%Controls.remove_child(previous)
		previous.queue_free()
	if _tab != 0 or not mod_locale_factory.is_valid():
		return
	var picker := mod_locale_factory.call() as Control
	if picker != null:
		picker.name = "ModInterfaceLanguage"
		picker.position = Vector2(95, 910)
		picker.size = Vector2(720, 54)
		%Controls.add_child(picker)


## Row 292 has a hit area but no button sprite. Its original centre is the sample itself.
func _make_sample_switch() -> void:
	var target := TextureButton.new()
	target.name = "Row292"
	target.size = %TextPreview.size
	var row: Array = _layout.rows[292]
	target.position = ORIGIN + Vector2(row[0], row[1]) - target.size * 0.5
	%Controls.add_child(target)
	_connect_focus(target, row[6], 292)
	target.pressed.connect(func() -> void:
		if _closing or %Confirmation.visible:
			return
		_play_ui("select")
		_settings.set_value("text_sample_shown", not bool(_settings.value("text_sample_shown", true)))
		%TextPreview.preview())


func _make_button(index: int, atlas: String, parent: Control, action: Callable) -> AtlasButton:
	var row: Array = _layout.rows[index]
	var button := TabGroup.create_button(_layout.atlases[atlas], row, ORIGIN, index)
	if button == null:
		return null
	button.pressed.connect(action)
	parent.add_child(button)
	_connect_focus(button, row[6], index)
	return button


func _connect_focus(control: Control, text: String, row := -1) -> void:
	var key := "aquarium.native.config.help.%d" % row if row >= 0 else ""
	control.mouse_entered.connect(_mouse_hover.bind(control))
	control.mouse_entered.connect(_show_control_help.bind(control, text, key))
	control.mouse_exited.connect(_help.bind(""))
	control.focus_entered.connect(_keyboard_focus.bind(control, text, key))


func _focus_sound(_control: Control) -> void:
	_play_ui("cursor")


func _mouse_hover(control: Control) -> void:
	if control is AtlasButton:
		control.highlight_focus = false
	_focus_sound(control)


func _keyboard_focus(control: Control, text: String, key := "") -> void:
	var from_keyboard := not control.get_global_rect().has_point(get_global_mouse_position())
	if control is AtlasButton:
		control.highlight_focus = from_keyboard
	if from_keyboard:
		_focus_sound(control)
		_show_control_help(control, text, key)


func _show_control_help(control: Control, text: String, key := "") -> void:
	_help(text, control.get_global_rect(), key)
	if _tab == 0:
		for binding: Dictionary in _bindings:
			if binding.control == control and binding.kind == "option":
				_preview_game_option(_key(binding), binding.get("option", binding.row))
				break


func _help(text: String, bounds := Rect2(), key := "") -> void:
	# Removing a hovered child can emit mouse_exited while this screen is being freed.
	if is_queued_for_deletion() or not has_node("%Confirmation"):
		return
	if text.is_empty() and _tab == 0:
		_preview_game_option()
	if %Confirmation.visible:
		return
	%Help.present(text if PcHelp.enabled(_settings) else "",
		get_global_transform().affine_inverse() * bounds, size, null, key)


func _footer_controls() -> Array[Control]:
	return [$Save, $Load, $Config, $Title, $Exit, %Back]


func _build_footer() -> void:
	var names := ["Save", "Load", "Config", "Title", "Exit"]
	_footer_home.clear()
	for i in names.size():
		var button := AtlasButton.new()
		button.name = names[i]
		SystemBar.setup_button(button, _layout.atlases.systembar, _layout.rows[65 + i])
		SystemBar.set_enabled(button, i != 2)
		if i == 0:
			button.pressed.connect(_save_pressed)
		elif i == 1:
			button.pressed.connect(save_menu_requested.emit.bind(false, true))
		if i == 3:
			button.pressed.connect(_return_to_title)
		elif i == 4:
			button.pressed.connect(_exit_game)
		add_child(button)
		_connect_focus(button, _layout.rows[65 + i][6], 65 + i)
	_footer_home = []
	for control in _footer_controls():
		_footer_home.append(control.position)


func _save_pressed() -> void:
	if _closing or %Confirmation.visible:
		return
	if _can_save:
		save_menu_requested.emit(true, true)
	else:
		_play_ui("fail")
		if _notice != null:
			_notice.present_key("MSG_SAVE_MESSAGE_DISABLETITLE", [], true)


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
	_closing = true
	_help("")
	%Sample.stop()
	_clear_sample_effects()
	%EntryVoice.stop()
	exit_requested.emit()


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
	%Help.hide()
	%Confirmation.ask(sequence, float(_settings.value("menu_animation_speed", 50)))


func _answer_confirmation(yes: bool, skip_next_time: bool) -> void:
	Feedback.publish("interface", "confirm" if yes else "back")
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
		if _mod_preview_host == null:
			%GameSample.queue_redraw()
		else:
			_refresh_mod_preview()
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
		%TextPreview.preview()


func _activate(binding: Dictionary) -> void:
	if _closing or %Confirmation.visible:
		return
	var index := int(binding.row)
	var key := _key(binding)
	_play_ui("select")
	if index == 262:
		_open_font_picker(%Controls.get_node_or_null("Row262"))
		return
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


func _open_font_picker(trigger: Control) -> void:
	if is_instance_valid(_font_picker):
		return
	_help("")
	var choices: PackedStringArray = %TextPreview.font_choices()
	var current: int = %TextPreview.selected_font_index(choices)
	var picker := FontDialog.new()
	picker.name = "FontPicker"
	_font_picker = picker
	picker.setup(choices, current, %TextPreview.default_font_name(),
		_settings.value("ui_language") == "jp", %TextPreview.sample_font())
	picker.family_confirmed.connect(func(family: String) -> void:
		%TextPreview.select_font(family)
		_refresh_tab()
		%TextPreview.preview())
	add_child(picker)
	picker.visibility_changed.connect(func() -> void:
		if picker.visible:
			return
		_font_picker = null
		picker.queue_free()
		if is_instance_valid(trigger) and trigger.is_visible_in_tree():
			trigger.grab_focus.call_deferred())
	picker.open()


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
		VoiceTempo.apply(%Sample, float(_settings.value("voice_speed")))
	if bus in ["CharacterVoice", "SystemVoice"]:
		for role: String in ["Music", "Effects"]:
			if bool(_settings.value("duck_%s_for_voice" % role.to_lower(), false)):
				var index := AudioServer.get_bus_index(role)
				_ducked.append(index)
				AudioServer.set_bus_volume_db(index, AudioServer.get_bus_volume_db(index) - 6.0206)
	%Sample.play()


func _clear_sample_effects() -> void:
	var player := get_node_or_null("Sample") as AudioStreamPlayer
	if player != null:
		VoiceTempo.clear(player)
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
	Feedback.ui_cue(name)
	%UiSound.stream = _sounds.get(name)
	%UiSound.play()


func _extension_restore() -> Callable:
	for page: Dictionary in mod_config_pages:
		if page.id == _extension_id:
			return page.get("restore", Callable())
	return Callable()


func _request_reset() -> void:
	if _tab == EXTENSION_TAB:
		var restore := _extension_restore()
		if restore.is_valid():
			_confirm_action(6, "confirm_reset", 233, _restore_extension.bind(_extension_id, restore))
		return
	_confirm_action(6, "confirm_reset", 233, _reset_tab)


func _restore_extension(id: String, restore: Callable) -> void:
	if _tab != EXTENSION_TAB or _extension_id != id or not restore.is_valid():
		return
	if restore.call() == true:
		_mount_extension_page(id)
	else:
		_play_ui("fail")


func _reset_tab() -> void:
	var keys: Array[String] = []
	for binding: Dictionary in _bindings:
		if binding.kind != "action":
			keys.append(_key(binding))
	if _tab == TEXT_TAB:
		keys.append("text_font")
		keys.append("text_font_family")
		keys.append("text_sample_shown")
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
	if is_instance_valid(_font_picker) and _font_picker.visible:
		if _is_back_event(event):
			get_viewport().set_input_as_handled()
			_font_picker.close_requested.emit()
		return
	if _can_save and not _closing and not is_processing() and not %Confirmation.visible \
			and (_assignments == null or not _assignments.is_capturing()) \
			and get_viewport().gui_get_drag_data() == null:
		var command := AssignmentPanel.save_load_command(event, _settings, _layout.keyboard_defaults)
		if command != 0:
			get_viewport().set_input_as_handled()
			save_menu_requested.emit(command == 11, false)
			return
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


## CONFIG and the menu above it share the greeting player.
func save_menu_feedback(save: bool, play_select: bool) -> void:
	if play_select:
		_play_ui("select")
	UiSounds.play_save_load_voice(%EntryVoice, _assets.root, int(_settings.value("system_voice_enabled")) == 545, save)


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
	if _opening != null and _opening.is_valid():
		_opening.kill()
	set_process(false)
	var ticks := BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	var closing := create_tween().set_parallel()
	for control: Control in _body_controls():
		closing.tween_property(control, "modulate:a", 0.0, ticks / 60.0)
	var footer := _footer_controls()
	var start: Array[Vector2] = []
	for control: Control in footer:
		start.append(control.position)
	closing.tween_method(_set_exit_footer.bind(ticks, footer, start, footer[0].modulate.a, %Tabs.modulate.a, %Tabs.position.x),
		0.0, float(ticks), ticks / 60.0)
	await closing.finished
	if %UiSound.playing:
		await %UiSound.finished
	closed.emit()


func _set_exit_footer(elapsed: float, ticks: int, footer: Array[Control], start: Array[Vector2],
		footer_alpha: float, tabs_alpha: float, tabs_x: float) -> void:
	var progress := BarMotion.travel(floorf(elapsed), ticks)
	var alpha := SystemBar.opacity_at(elapsed, ticks, false, footer_alpha)
	%Tabs.position.x = TabGroup.native_exit_offset(tabs_x, elapsed, ticks, _instant_tabs)
	%Tabs.modulate.a = SystemBar.opacity_at(elapsed, ticks, false, tabs_alpha)
	for index in footer.size():
		var end: float = _footer_home[index].y + SystemBar.HEIGHT
		footer[index].position.y = start[index].y + floorf((end - start[index].y) * progress)
		footer[index].modulate.a = alpha


func _exit_tree() -> void:
	set_previous_wallpaper(null)
	_clear_sample_effects()
