extends Control

signal config_requested
signal start_requested
signal continue_requested
signal extra_requested
signal bonus_requested

const Pages := preload("res://presentation/sprite_pages.gd")
const TitleButton := preload("res://title/title_button.gd")
const Settings := preload("res://config/settings.gd")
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
@onready var _message: AcceptDialog = %Message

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
## The ending was reached before (system flag 13): the title shows the extra episode.
var cleared := false


func setup(assets: RefCounted, settings: Settings) -> bool:
	_assets = assets
	_settings = settings
	_logo_image = assets.texture("title.logo")
	_overlay_image = assets.texture("title.overlay")
	var normal: Texture2D = assets.texture("title.buttons.normal")
	var active: Texture2D = assets.texture("title.buttons.highlighted")
	if _logo_image == null or _overlay_image == null or normal == null or active == null:
		return false
	if not _catalog.open_catalog(assets.path("title.buttons")):
		return false
	if not %Video.prepare(assets.path("title.background")):
		return false
	_catalog.set_texture("TitleButton_Off.png", normal)
	_catalog.set_texture("TitleButton_On.png", active)
	for entry: Array in _menu():
		if not _catalog.bounds(entry[1]).has_area() or not _catalog.bounds(entry[1] + 9).has_area():
			return false
	return true


func _ready() -> void:
	_logo.texture = _logo_image
	_overlay.texture = _overlay_image
	_cursor_sound.stream = AudioStreamOggVorbis.load_from_file(_assets.path("audio.cursor"))
	_select_sound.stream = AudioStreamOggVorbis.load_from_file(_assets.path("audio.select"))
	var voice: AudioStreamPlayer = %TitleVoice
	voice.stream = AudioStreamOggVorbis.load_from_file(_assets.path("title.voice"))
	_cursor_sound.bus = &"SystemSound"
	_select_sound.bus = &"SystemSound"
	voice.bus = &"SystemVoice"
	for item: Array in _menu():
		var button := TitleButton.new()
		button.name = item[0].capitalize()
		button.setup(_catalog, item[1], item[0])
		button.mouse_entered.connect(_mouse_entered.bind(button))
		button.mouse_exited.connect(_mouse_exited.bind(button))
		button.focus_entered.connect(_focus_entered.bind(button))
		button.pressed.connect(_pressed.bind(button))
		_buttons.add_child(button)
		_buttons_by_order.append(button)

	# Native Godot choreography: black reveal, then staggered button entrances.
	var animation_speed := float(_settings.value("menu_animation_speed", 50))
	var entrance := create_tween().set_parallel().set_speed_scale(0.25 + 1.5 * animation_speed / 100.0)
	entrance.tween_property(_curtain, "modulate:a", 0.0, 1.0)
	for i in _buttons_by_order.size():
		var button := _buttons_by_order[i]
		entrance.tween_method(button.set_entry_tick, 0.0, 30.0, 0.5).set_delay(1.0 + i / 60.0)
	entrance.finished.connect(_enable_menu)
	if int(_settings.value("system_voice_enabled")) == 545:
		entrance.finished.connect(voice.play)


func _menu() -> Array:
	return CLEARED_MENU if cleared else MENU


func _enable_menu() -> void:
	for i in _buttons_by_order.size():
		var button := _buttons_by_order[i]
		button.disabled = false
		button.focus_neighbor_top = button.get_path_to(_buttons_by_order[posmod(i - 1, _buttons_by_order.size())])
		button.focus_neighbor_bottom = button.get_path_to(_buttons_by_order[(i + 1) % _buttons_by_order.size()])


func set_save_menu_overlay(_active: bool) -> void:
	pass


func set_config_overlay(open: bool) -> void:
	set_process_input(not open)
	_buttons.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if open \
		else Control.FOCUS_BEHAVIOR_INHERITED
	_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE if open else Control.MOUSE_FILTER_PASS
	for button: TitleButton in _buttons_by_order:
		button.disabled = open
		button.focus_mode = Control.FOCUS_NONE if open else Control.FOCUS_ALL
	if not open:
		_select(null, false)
		_mouse_navigation = false


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and \
			int(event.physical_keycode) == int(_settings.value("keyboard_344", 0)) \
			and event.physical_keycode != 0 and not _buttons_by_order[0].disabled:
		get_viewport().set_input_as_handled()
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


func _pressed(button: TitleButton) -> void:
	if _opening_config or _leaving:
		return
	button.flash_selection()
	_select_sound.play()
	if button.action == "END":
		if int(_settings.value("confirm_exit")) == 243:
			var confirmation := ConfirmationDialog.new()
			confirmation.title = "AQUARIUM"
			confirmation.dialog_text = "Exit the game?"
			confirmation.confirmed.connect(get_tree().quit)
			confirmation.canceled.connect(confirmation.queue_free)
			add_child(confirmation)
			confirmation.popup_centered()
		else:
			get_tree().quit()
		return
	if button.action == "CONFIG":
		_open_config()
		return
	if button.action == "START" or button.action == "EXTRA":
		_leaving = true
		set_config_overlay(true)
		# The original darkens for about 1.2 s (recorded) before the story; the story screen is then
		# built while all is black. Scaled by the menu speed like the entrance.
		var speed := float(_settings.value("menu_animation_speed", 50))
		var fade := create_tween().set_speed_scale(0.25 + 1.5 * speed / 100.0)
		fade.tween_property(_curtain, "modulate:a", 1.0, 1.2)
		await fade.finished
		if button.action == "EXTRA":
			extra_requested.emit()
		else:
			start_requested.emit()
		return
	if button.action == "CONTINUE":
		continue_requested.emit()
		return
	if button.action == "BONUS":
		bonus_requested.emit()
		return
	show_message("This menu action is not handled yet.\nThe programmer has a nap. Hold out! Programmer!")


func cancel_start() -> void:
	if _leaving:
		_leaving = false
		_curtain.modulate.a = 0.0
		set_config_overlay(false)


func show_message(message: String) -> void:
	_message.dialog_text = message
	_message.popup_centered()


func _open_config() -> void:
	if _opening_config:
		return
	_opening_config = true
	if _select_sound.playing:
		await _select_sound.finished
	_opening_config = false
	config_requested.emit()
