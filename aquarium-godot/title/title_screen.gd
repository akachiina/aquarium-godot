extends Control

signal exit_requested
signal config_requested
signal opening_requested(extra: bool, mouse_navigation: bool)
signal continue_requested
signal bonus_voice_requested
signal bonus_requested
signal entrance_skip_requested
signal mods_requested
signal title_mods_restored
signal title_action_requested(id: String)

const Feedback := preload("res://presentation/feedback_events.gd")
const UiLocale := preload("res://presentation/ui_locale.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const TitleNotice := preload("res://title/title_notice.gd")
const TitleButton := preload("res://title/title_button.gd")
const DynamicTitleButton := preload("res://title/dynamic_title_button.gd")
const TitleActions := preload("res://mods/mod_title_actions.gd")
const ModButton := preload("res://title/mod_title_button.gd")
const Settings := preload("res://config/settings.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const Stage := preload("res://story/story_stage.gd")
const WhiteMix := preload("res://presentation/white_mix.gdshader")
# title.bin: Fade(200, 0, 1). 200 centiseconds become 120 script ticks.
const EXIT_FADE_TICKS := 120
# Alpha bounds of the installed PC title_logo.png in its 1920 × 1080 canvas.
const LOGO_ART_BOUNDS := Rect2(1368, 19, 533, 261)
const SKIP_FLASH_TICKS := 30 # title.bin bank 1: Flash(50, 0, 0)
const SKIP_MENU_READY := 8 # Eight one-tick waits, including the inactive highlight pages.
const SKIP_MENU_ORDER := ["START", "CONTINUE", "EXTRA", "CONFIG", "BONUS", "END"]
# The title atlas pages. title.src builds two variants on the clear flag (system flag 13, set by the ending):
# before it START and CONTINUE are pages 6 and 7 and there is no third button; after it they are 0, 1 and
# 2 (EXTRA: LoadScript "append"), all three one page apart in the same column. The highlight is 9 pages on.
const MENU := [
	["START", 6], ["CONTINUE", 7], ["CONFIG", 3], ["BONUS", 4], ["END", 5],
]
const CLEARED_MENU := [
	["START", 0], ["CONTINUE", 1], ["EXTRA", 2], ["CONFIG", 3], ["BONUS", 4], ["END", 5],
]

@onready var _overlay: TextureRect = %Overlay
@onready var _logo: TextureRect = %Logo
@onready var _buttons: Control = %Buttons
@onready var _curtain: ColorRect = %Curtain
@onready var _cursor_sound: AudioStreamPlayer = %CursorSound
@onready var _select_sound: AudioStreamPlayer = %SelectSound
@onready var _message: TitleNotice = %Message
@onready var _startup_flash: ColorRect = %StartupFlash

var _catalog := Pages.new()
var _assets: RefCounted
var _settings: Settings
var _logo_image: Texture2D
var _overlay_image: Texture2D
var _buttons_by_order: Array[TitleButton] = []
var _active: TitleButton
var _mouse_navigation := false
var _opening_config := false
var _leaving := false
var _opening_hold: Tween
var _opening_extra := false
## The ending was reached before (system flag 13): the title shows the extra episode.
var cleared := false
## Only the actual startup and BONUS callbacks select an authored entrance.
var entry_mode := "default"
var publisher_voice := {}
var _can_skip_entrance := false
var _entrance_tween: Tween
var mods_available := false
## Descriptors provided at construction by ModRuntime, without executable factories.
var mod_title_actions: Array[Dictionary] = []
var _title_action_buttons := {}
var show_mods_button := true:
	set(value):
		show_mods_button = value
		if is_node_ready():
			_sync_mod_button()
var _mod_button: TitleButton
var _menu_ready := false
var _overlay_open := false
var _logo_bounds := Rect2()
var _logo_taps := 0
var _last_logo_tap := -1000


func setup(assets: RefCounted, settings: Settings) -> bool:
	_assets = assets
	_settings = settings
	_logo_image = assets.texture("title.logo")
	_overlay_image = assets.texture("title.overlay")
	var normal: Texture2D = assets.texture("title.buttons.normal")
	var active: Texture2D = assets.texture("title.buttons.highlighted")
	if _logo_image == null or _overlay_image == null or normal == null or active == null:
		return false
	if not _open_button_catalog(assets):
		return false
	# CDShowTexture applies its own 0xff level and Master, not the BGM slider.
	%Video.audio_bus = &"Master"
	%Video.volume_percent = 255.0 / 256.0 * 100.0
	if not %Video.prepare(assets.path("title.background")):
		return false
	_catalog.set_texture("TitleButton_Off.png", normal)
	_catalog.set_texture("TitleButton_On.png", active)
	for entry: Array in _menu():
		if not _catalog.bounds(entry[1]).has_area() or not _catalog.bounds(entry[1] + 9).has_area():
			return false
	return true


## Older Android installs can have empty texture keys in this derived JSON.
## Reload the installed SPM in place; no archive extraction or save migration is needed.
func _open_button_catalog(assets: RefCounted) -> bool:
	var path: String = assets.path("title.buttons")
	if _catalog.open_catalog(path) and _has_button_images():
		return true
	if not _catalog.open(assets.root.path_join("system/title_button.spm")) or not _has_button_images():
		return false
	if not _catalog.save_catalog(path):
		push_warning("Could not refresh the title catalog; using the installed SPM.")
	return true


func _has_button_images() -> bool:
	var names := _catalog.image_names().map(func(image: String) -> String: return image.to_lower())
	return names.has("titlebutton_off.png") and names.has("titlebutton_on.png")


func _ready() -> void:
	_logo.texture = _logo_image
	_overlay.texture = _overlay_image
	_cursor_sound.stream = AudioStreamOggVorbis.load_from_file(_assets.path("audio.cursor"))
	_select_sound.stream = AudioStreamOggVorbis.load_from_file(_assets.path("audio.select"))
	var voice: AudioStreamPlayer = %TitleVoice
	var call := AudioStreamOggVorbis.load_from_file(_assets.path("title.voice"))
	_cursor_sound.bus = &"SystemSound"
	_select_sound.bus = &"SystemSound"
	voice.bus = &"SystemVoice"
	voice.stream = call
	if publisher_voice.has("stream"):
		voice.stream = publisher_voice.stream
		voice.play(float(publisher_voice.position))
		publisher_voice.clear()
	for item: Array in _menu():
		var button := TitleButton.new()
		button.name = item[0].capitalize()
		button.setup(_catalog, item[1], item[0])
		_connect_button(button)
	if mods_available:
		if _logo_image != null:
			_logo_bounds = Rect2(LOGO_ART_BOUNDS.position * _logo_image.get_size() / Vector2(1920, 1080),
				LOGO_ART_BOUNDS.size * _logo_image.get_size() / Vector2(1920, 1080))
		_sync_mod_button()
		_add_title_actions()
	_start_entrance(voice, call)


func _connect_button(button: TitleButton) -> void:
	var description := UiLocale.text("aquarium.native.title." + button.action.to_lower(), "")
	if not description.is_empty():
		button.accessibility_name = description
	button.mouse_entered.connect(_mouse_entered.bind(button))
	button.mouse_exited.connect(_mouse_exited.bind(button))
	button.focus_entered.connect(_focus_entered.bind(button))
	button.pressed.connect(_pressed.bind(button))
	_buttons.add_child(button)
	_buttons_by_order.append(button)


func _sync_mod_button() -> void:
	if mods_available and show_mods_button and _mod_button == null:
		if _buttons_by_order.size() < 2:
			return
		var bonus := _buttons.get_node("Bonus") as TitleButton
		var end := _buttons_by_order[-1]
		var bounds := bonus.authored_bounds()
		bounds.position.y = end.authored_bounds().position.y
		var button := ModButton.new()
		button.name = "Mod"
		button.setup_mod(bounds)
		_mod_button = button
		_connect_button(button)
		_buttons_by_order.pop_back()
		_buttons_by_order.insert(_buttons_by_order.size() - 1, button)
		_buttons.move_child(button, end.get_index())
		_layout_menu()
		if _menu_ready:
			if not _overlay_open: _enable_menu()
			else: button.focus_mode = Control.FOCUS_NONE
			var tween := button.create_tween()
			tween.tween_method(button.set_entry_tick, 0.0, 30.0, 0.5)
	elif not show_mods_button and _mod_button != null:
		if _active == _mod_button: _select(null, false)
		_buttons_by_order.erase(_mod_button)
		_buttons.remove_child(_mod_button)
		_mod_button.queue_free()
		_mod_button = null
		_layout_menu()
		if _menu_ready and not _overlay_open: _enable_menu()


func _add_title_actions() -> void:
	if mod_title_actions.is_empty():
		return
	var bonus := _buttons.get_node("Bonus") as TitleButton
	var bounds := bonus.authored_bounds()
	for i in mini(TitleActions.MAX_ACTIONS, mod_title_actions.size()):
		var row := mod_title_actions[i]
		var button := DynamicTitleButton.new()
		button.name = "ModAction%d" % i
		button.setup_caption(bounds, row.caption, row.subtitle, row.id)
		_title_action_buttons[row.id] = button
		_connect_button(button)
	_layout_menu()


func _sort_title_actions() -> void:
	var stock: Array[TitleButton] = []
	var anchors: Array[String] = []
	for button: TitleButton in _buttons_by_order:
		if not _title_action_buttons.has(button.action):
			stock.append(button)
			anchors.append(button.action)
	var groups := TitleActions.grouped(mod_title_actions, anchors)
	_buttons_by_order.clear()
	for button: TitleButton in stock:
		_buttons_by_order.append(button)
		for row: Dictionary in groups.get(button.action, []):
			if _title_action_buttons.has(row.id):
				_buttons_by_order.append(_title_action_buttons[row.id])
	for i in _buttons_by_order.size():
		_buttons.move_child(_buttons_by_order[i], i)


func _layout_menu() -> void:
	if not _title_action_buttons.is_empty():
		_sort_title_actions()
	if _mod_button == null and _title_action_buttons.is_empty():
		for button: TitleButton in _buttons_by_order:
			button.set_menu_slot(button.authored_bounds().position.y)
		return
	# Keep START and END at the original anchors in either SPM layout.
	# All entries use one pitch, including BONUS → MOD → END.
	var first: float = _buttons_by_order[0].authored_bounds().position.y
	var last: float = _buttons_by_order[-1].authored_bounds().position.y
	var pitch := (last - first) / float(_buttons_by_order.size() - 1)
	for i in _buttons_by_order.size():
		_buttons_by_order[i].set_menu_slot(roundf(first + i * pitch), maxf(1.0, floorf(pitch) - 2.0))


func _handle_restore(event: InputEvent) -> bool:
	if not mods_available or show_mods_button or not _menu_ready or _overlay_open \
			or _leaving or _opening_config or _message.visible or not is_visible_in_tree():
		_logo_taps = 0
		return false
	var shortcut: bool = event is InputEventKey and event.pressed and not event.echo \
		and event.ctrl_pressed and event.physical_keycode == KEY_M
	shortcut = shortcut or (event is InputEventJoypadButton and event.pressed \
		and event.button_index == JOY_BUTTON_BACK)
	if shortcut:
		_logo_taps = 0
		title_mods_restored.emit()
		return true
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return false
	if (event is InputEventScreenTouch and event.pressed and event.index == 0) \
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		var local: Vector2 = _logo.get_global_transform_with_canvas().affine_inverse() * event.position
		if not _logo_bounds.has_area() or _logo_image == null or not _logo_bounds.has_point(
				local / _logo.size * _logo_image.get_size()):
			_logo_taps = 0
			return false
		var now := Time.get_ticks_msec()
		_logo_taps = 1 if now - _last_logo_tap > 500 else _logo_taps + 1
		_last_logo_tap = now
		if _logo_taps == 3:
			_logo_taps = 0
			title_mods_restored.emit()
		return true
	return false

func _start_entrance(voice: AudioStreamPlayer, call: AudioStreamOggVorbis) -> void:
	if entry_mode == "mods_return":
		# The host's menu transition reveals the complete TITLE under its curtain.
		_curtain.modulate.a = 0.0
		_set_title_opacity(1.0, 1, true)
		for button: TitleButton in _buttons_by_order:
			button.set_entry_tick(30.0)
		_enable_menu()
		return
	var entrance := create_tween().set_parallel()
	_entrance_tween = entrance
	var ready_signal: Signal = entrance.finished
	var lead := 0
	match entry_mode:
		"publisher_skip":
			_curtain.modulate.a = 0.0
			_set_startup_flash(0.0)
			_set_title_opacity(0.0, SKIP_FLASH_TICKS, true)
			entrance.tween_method(_set_startup_flash, 0.0, float(SKIP_FLASH_TICKS), SKIP_FLASH_TICKS / 60.0)
			entrance.tween_method(_set_title_opacity.bind(SKIP_FLASH_TICKS, true),
				0.0, float(SKIP_FLASH_TICKS), SKIP_FLASH_TICKS / 60.0)
		"cold":
			# FadeIn(50,0) waits while the movie and fog have zero opacity.
			# Then their opacity and the logo's white *color* decay overlap with the menu entry.
			lead = cold_lead_frames(float(_settings.value("option_256", 50)))
			_curtain.modulate.a = 0.0
			_set_title_opacity(0.0, 60, false)
			_logo.modulate.a = 0.0
			var mix := ShaderMaterial.new()
			mix.shader = WhiteMix
			_logo.material = mix
			entrance.tween_method(_set_cold_title, 0.0, 60.0, 1.0).set_delay(lead / 60.0)
			_can_skip_entrance = true
		"bonus_return":
			# Bank 5 starts from an inactive white filter. The objects fade, not the menu buttons.
			_curtain.modulate.a = 0.0
			_set_title_opacity(0.0, SKIP_FLASH_TICKS, true)
			entrance.tween_method(_set_title_opacity.bind(SKIP_FLASH_TICKS, true),
				0.0, float(SKIP_FLASH_TICKS), SKIP_FLASH_TICKS / 60.0)
			for button: TitleButton in _buttons_by_order:
				button.set_entry_tick(30.0)
			_enable_menu()
			return
		_:
			var animation_speed := float(_settings.value("menu_animation_speed", 50))
			entrance.set_speed_scale(0.25 + 1.5 * animation_speed / 100.0)
			entrance.tween_property(_curtain, "modulate:a", 0.0, 1.0)
	if entry_mode in ["publisher_skip", "cold"]:
		var gate := create_tween()
		gate.tween_interval((lead + SKIP_MENU_READY + int(_mod_button != null) + _title_action_buttons.size()) / 60.0)
		ready_signal = gate.finished
	for i in _buttons_by_order.size():
		var button := _buttons_by_order[i]
		var menu_index := SKIP_MENU_ORDER.find(button.action)
		if _mod_button != null and button.action in ["MOD", "END"]:
			menu_index = SKIP_MENU_ORDER.find("END") + int(button.action == "END")
		if not _title_action_buttons.is_empty():
			menu_index = i
		var delay := (lead + menu_index) / 60.0 \
			if entry_mode in ["publisher_skip", "cold"] else 1.0 + i / 60.0
		entrance.tween_method(button.set_entry_tick, 0.0, 30.0, 0.5).set_delay(delay)
	ready_signal.connect(_enable_menu)
	if int(_settings.value("system_voice_enabled")) == 545 and call != null:
		ready_signal.connect(func() -> void:
			voice.stream = call
			voice.play())


## CFade(50cs) follows the native CONFIG effect speed, unlike layer opacity and Flash.
static func cold_lead_frames(effect_speed: float) -> int:
	return Stage.transition_frames(30, roundi(clampf(effect_speed, 0.0, 100.0) * 32.0 / 100.0))


func _set_title_opacity(ticks: float, duration: int, include_logo: bool) -> void:
	var tick := clampi(floori(ticks), 0, duration)
	var level := floorf(256.0 * tick / duration) / 256.0
	%Video.modulate.a = level
	_overlay.modulate.a = level
	if include_logo:
		_logo.modulate.a = level


func _set_cold_title(ticks: float) -> void:
	_set_title_opacity(ticks, 60, false)
	_logo.modulate.a = 1.0
	var amount := 256 - int(256.0 * clampi(floori(ticks), 0, 60) / 60.0)
	(_logo.material as ShaderMaterial).set_shader_parameter("white_level", minf(1.0, amount / 255.0))


## Bank 1's zero-time FadeIn finishes the rising filter before the title is installed.
## The next Flash goes from 256 to zero using the signed native counter.
static func startup_flash_level(ticks: float) -> int:
	var tick := clampi(floori(ticks), 0, SKIP_FLASH_TICKS)
	return 256 - int(256.0 * tick / SKIP_FLASH_TICKS)


func _set_startup_flash(ticks: float) -> void:
	var level := startup_flash_level(ticks)
	_startup_flash.visible = level > 0
	_startup_flash.modulate.a = minf(1.0, level / 255.0)


func _menu() -> Array:
	return CLEARED_MENU if cleared else MENU


func _enable_menu() -> void:
	_menu_ready = true
	if _overlay_open: return
	_can_skip_entrance = false
	for i in _buttons_by_order.size():
		var button := _buttons_by_order[i]
		button.disabled = false
		button.focus_neighbor_top = button.get_path_to(_buttons_by_order[posmod(i - 1, _buttons_by_order.size())])
		button.focus_neighbor_bottom = button.get_path_to(_buttons_by_order[(i + 1) % _buttons_by_order.size()])


func set_save_menu_overlay(_active: bool) -> void:
	pass


var _mod_overlay: Control


func _mod_action_button(action: String) -> TitleButton:
	if action.begins_with("title.shortcut:"):
		return _title_action_buttons.get(action.trim_prefix("title.shortcut:")) as TitleButton
	if not action.begins_with("title."):
		return null
	var name_upper := action.trim_prefix("title.").to_upper()
	if name_upper == "MODS":
		name_upper = "MOD"
	elif name_upper == "EXIT":
		name_upper = "END"
	for button: TitleButton in _buttons_by_order:
		if button.action == name_upper:
			return button
	return null


func _mod_action_available(action: String) -> bool:
	if not is_inside_tree() or not is_visible_in_tree() or not _menu_ready or _overlay_open \
			or _leaving or _opening_config or _message.visible:
		return false
	var button := _mod_action_button(action)
	return button != null and not button.disabled and button.is_visible_in_tree()


func _invoke_mod_action(action: String) -> bool:
	if not _mod_action_available(action):
		return false
	_pressed(_mod_action_button(action))
	return true


func set_config_overlay(open: bool) -> void:
	_overlay_open = open
	if _mod_overlay != null:
		_mod_overlay.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if open else Control.FOCUS_BEHAVIOR_INHERITED
		_mod_overlay.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if open else Control.MOUSE_BEHAVIOR_INHERITED
	_logo_taps = 0
	set_process_input(not open)
	_buttons.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if open \
		else Control.FOCUS_BEHAVIOR_INHERITED
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE if open else Control.MOUSE_FILTER_PASS
	for button: TitleButton in _buttons_by_order:
		button.disabled = open
		button.focus_mode = Control.FOCUS_NONE if open else Control.FOCUS_ALL
	if not open:
		if _menu_ready: _enable_menu()
		_select(null, false)
		_mouse_navigation = false


func _input(event: InputEvent) -> void:
	if _handle_restore(event):
		get_viewport().set_input_as_handled()
		return
	if _can_skip_entrance and ((event is InputEventScreenTouch and event.pressed) \
			or (event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT])):
		_can_skip_entrance = false
		get_viewport().set_input_as_handled()
		entrance_skip_requested.emit()
		return
	if _opening_hold != null:
		get_viewport().set_input_as_handled()
		if event is InputEventMouseMotion:
			_mouse_navigation = true
		if event.device != InputEvent.DEVICE_ID_EMULATION and InputEvents.is_advance(event) \
				and not event.is_echo() and (not event is InputEventScreenTouch or event.pressed):
			_mouse_navigation = event is InputEventMouseButton
			_finish_opening_hold()
		return
	if event is InputEventKey and event.pressed and not event.echo and \
			int(event.physical_keycode) == int(_settings.value("keyboard_344", 0)) \
			and event.physical_keycode != 0 and not _buttons_by_order[0].disabled:
		get_viewport().set_input_as_handled()
		Feedback.publish("interface", "activate")
		_select_sound.play()
		_open_config()
		return
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down") \
			or event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		_mouse_navigation = false
		if get_viewport().gui_get_focus_owner() == null and not _buttons_by_order[0].disabled:
			_buttons_by_order[0].grab_focus()
			get_viewport().set_input_as_handled()


func _mouse_entered(button: TitleButton) -> void:
	if button.disabled:
		return
	_mouse_navigation = true
	button.grab_focus()
	_select(button, true)


func _mouse_exited(button: TitleButton) -> void:
	if _mouse_navigation and _active == button:
		_select(null, false)


func _focus_entered(button: TitleButton) -> void:
	if not _mouse_navigation:
		_select(button, _active != null)


func _select(button: TitleButton, sound: bool) -> void:
	if _active == button:
		return
	if _active != null:
		_active.set_selected(false)
	_active = button
	if button != null:
		button.set_selected(true)
		if sound:
			_cursor_sound.play()


func prepare_for_exit() -> void:
	%Video.set_playback_active(false)
	%TitleVoice.stop()


func _pressed(button: TitleButton) -> void:
	if _opening_config or _leaving:
		return
	button.flash_selection()
	Feedback.publish("interface", "activate")
	_select_sound.play()
	if _title_action_buttons.has(button.action):
		title_action_requested.emit(button.action)
		return
	if button.action == "END":
		# Title.bin bank 3 calls Exit(1) directly; the footer's confirmation isn't part of this path.
		_leaving = true
		set_config_overlay(true)
		exit_requested.emit()
		return
	if button.action == "CONFIG":
		_open_config()
		return
	if button.action == "MOD":
		_leaving = true
		set_config_overlay(true)
		# MOD is a port menu; its host owns both halves of the screen fade.
		mods_requested.emit()
		return
	if button.action in ["START", "EXTRA", "BONUS"]:
		_leaving = true
		if int(_settings.value("system_voice_enabled")) == 545:
			if button.action == "START":
				_play_menu_voice("02069")
			elif button.action == "BONUS":
				%TitleVoice.stop()
				bonus_voice_requested.emit() # The bonus greeting outlives the title screen.
		set_config_overlay(true)
		# This is the script's black fade, not a menu animation. Keep its 2:1 tick ratio to Wait(100, 0).
		var ticks := 30 if button.action == "BONUS" else EXIT_FADE_TICKS
		var fade := create_tween()
		fade.tween_method(_set_exit_fade.bind(ticks), 0.0, float(ticks), ticks / 60.0)
		await fade.finished
		%Video.set_playback_active(false) # title.bin deletes the movie object before Wait(100, 0).
		if button.action == "BONUS":
			bonus_requested.emit() # Bank 4 opens the gallery directly after clearing the title.
			return
		# title.bin explicitly waits a second on black after the title transition. Mode 0 accepts advance.
		_opening_extra = button.action == "EXTRA"
		_opening_hold = create_tween()
		_opening_hold.tween_interval(1.0)
		_opening_hold.finished.connect(_finish_opening_hold)
		set_process_input(true)
		return
	if button.action == "CONTINUE":
		continue_requested.emit()
		return
	show_message("This menu action is not handled yet.\nThe programmer has a nap. Hold out! Programmer!")


## Authored calls use the same system-voice channel as the title. EXTRA has no call.
func _play_menu_voice(clip: String) -> void:
	var path: String = _assets.root.path_join("system/%s.ogg" % clip)
	if FileAccess.file_exists(path):
		var stream := AudioStreamOggVorbis.load_from_file(path)
		if stream != null:
			%TitleVoice.stream = stream
			%TitleVoice.play()


## The native visibility counter subtracts trunc(256 * tick / duration) from 256.
static func exit_fade_opacity(ticks: float, duration := EXIT_FADE_TICKS) -> float:
	var tick := clampi(floori(ticks), 0, duration)
	return floorf(tick * 256.0 / duration) / 256.0


func _set_exit_fade(ticks: float, duration: int) -> void:
	_curtain.modulate.a = exit_fade_opacity(ticks, duration)


func _finish_opening_hold() -> void:
	_opening_hold.kill()
	_opening_hold = null
	set_process_input(false)
	opening_requested.emit(_opening_extra, _mouse_navigation)


func cancel_start() -> void:
	if _leaving:
		if _opening_hold != null:
			_opening_hold.kill()
			_opening_hold = null
		_leaving = false
		%Video.set_playback_active(true)
		_curtain.modulate.a = 0.0
		set_config_overlay(false)


func show_message(message: String) -> void:
	_message.show_message(message)


func _open_config() -> void:
	if _opening_config:
		return
	_opening_config = true
	if _select_sound.playing:
		await _select_sound.finished
	_opening_config = false
	config_requested.emit()
