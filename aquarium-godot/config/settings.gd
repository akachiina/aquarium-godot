extends RefCounted
## Preferences are independent of the installer and the menu's asset layout.

signal changed(key: String, value: Variant)

const AUDIO_BUSES := {
	"master_volume": "Master",
	"music_volume": "Music",
	"effects_volume": "Effects",
	"character_voice_volume": "CharacterVoice",
	"system_sound_volume": "SystemSound",
	"system_voice_volume": "SystemVoice",
}
const DEFAULTS := {
	"master_volume": 100, "music_volume": 37, "effects_volume": 85,
	"character_voice_volume": 100, "system_sound_volume": 75, "system_voice_volume": 75,
	"window_size": 182, "window_mode": 178, "tooltips": 191, "confirm_reset": 233,
	"confirm_exit": 243, "voice_speed": 0, "system_voice_enabled": 545,
	"sound_character": 530, "menu_red": 100, "menu_green": 100, "menu_blue": 100,
	"menu_opacity": 100, "text_red": 19, "text_green": 19, "text_blue": 19,
	"text_outline": 274, "text_bold": 269, "text_shadow": 275, "text_gradient": 265,
	"text_font": 0, "skip_mode": 279, "audio_when_unfocused": true,
	"option_187": 188, "option_189": 190,
	"mouse_cursor": 478, "confine_mouse_fullscreen": true,
	"mouse_wheel_speed": 473, "numpad_arrows": true,
	"ui_language": "en", "exit_message": 1, "cg_slideshow_speed": 0,
	"save_panel": 146, "quick_config_panel": 148,
	"option_152": 153, "option_154": 155, "option_156": 157,
	"textbox_opacity": 75, "option_167": 168, "option_169": 170, "option_171": 172,
	"option_221": 222, "option_241": 242,
	"option_282": true, "option_301": true, "skip_speed": 100,
	"option_196": true, "option_199": true, "option_201": true, "option_202": true,
	"image_cache_mb": 256, # settings.cfg only: see resource_limits.gd
	"option_207": 208, "option_209": 210, "option_211": 212, "option_475": true,
}
const RESOLUTIONS := [
	Vector2i(640, 360), Vector2i(800, 450), Vector2i(1024, 576),
	Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080),
]

var _path: String
var _config := ConfigFile.new()
var _focused := true
## The original keeps the gallery bar pinned only for the current session.
var cg_slideshow_pinned := false
## A speed bar starts with its System.dat pin until the player toggles it this session.
var speed_bar_pins: Dictionary[String, bool] = {}


func _init(path := "user://settings.cfg") -> void:
	_path = path
	var readable := not FileAccess.file_exists(path) or _config.load(path) == OK
	if not readable:
		_config = ConfigFile.new()
	if _config.get_value("preferences", "ui_language", "") not in ["en", "jp"]:
		_config.set_value("preferences", "ui_language", _device_ui_language())
		if readable:
			_save()
	for key: String in AUDIO_BUSES:
		var bus_name: String = AUDIO_BUSES[key]
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus_name)
		_apply_audio(key)


static func _device_ui_language() -> String:
	return "jp" if OS.get_locale_language() == "ja" else "en"


func value(key: String, fallback: Variant = null) -> Variant:
	var default: Variant = DEFAULTS.get(key, fallback)
	if key == "window_mode" and OS.has_feature("mobile"):
		default = 177
	if not _config.has_section_key("preferences", key):
		return default
	var stored: Variant = _config.get_value("preferences", key)
	return stored if default == null or typeof(stored) == typeof(default) else default


func set_value(key: String, new_value: Variant) -> void:
	set_values({key: new_value})


func set_values(values: Dictionary) -> void:
	var updated: Array[String] = []
	for key: String in values:
		if value(key) == values[key]:
			continue
		_config.set_value("preferences", key, values[key])
		updated.append(key)
	if not updated.is_empty():
		_save()
	for key in updated:
		if AUDIO_BUSES.has(key):
			_apply_audio(key)
		elif key == "audio_when_unfocused":
			_apply_audio("master_volume")
		changed.emit(key, values[key])


func reset(keys: Array[String]) -> void:
	for key: String in keys:
		if not _config.has_section_key("preferences", key):
			continue
		if key == "ui_language":
			_config.set_value("preferences", key, _device_ui_language())
		else:
			_config.erase_section_key("preferences", key)
		if AUDIO_BUSES.has(key):
			_apply_audio(key)
		elif key == "audio_when_unfocused":
			_apply_audio("master_volume")
		changed.emit(key, value(key))
	_save()


func apply_display(window: Window) -> void:
	if DisplayServer.get_name() == "headless":
		return
	match int(value("window_mode")):
		176:
			window.mode = Window.MODE_FULLSCREEN
			window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		177:
			window.mode = Window.MODE_FULLSCREEN
			window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
		_:
			window.mode = Window.MODE_WINDOWED
			window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
			window.size = RESOLUTIONS[clampi(int(value("window_size")) - 179, 0, RESOLUTIONS.size() - 1)]
	window.unresizable = bool(value("lock_window", false))


## SYSTEM's screen-saver switch changes this application's display request, not OS power settings.
func apply_screen_awake() -> void:
	if DisplayServer.get_name() != "headless":
		DisplayServer.screen_set_keep_on(bool(value("option_201")))


func set_focused(focused: bool) -> void:
	_focused = focused
	_apply_audio("master_volume")


func _apply_audio(key: String) -> void:
	var bus := AudioServer.get_bus_index(AUDIO_BUSES[key])
	var gain := clampf(float(value(key)) / 100.0, 0.0, 1.0)
	var muted := gain == 0.0 or (key == "master_volume" and not _focused and \
		not bool(value("audio_when_unfocused")))
	AudioServer.set_bus_mute(bus, muted)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(gain, 0.0001)))


func _save() -> void:
	var temporary := _path + ".partial"
	if _config.save(temporary) != OK or DirAccess.rename_absolute(temporary, _path) != OK:
		push_warning("Could not save AQUARIUM preferences at " + _path)
