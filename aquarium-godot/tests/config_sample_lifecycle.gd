extends SceneTree
## Sound samples must leave the user's buses alone after closing or reusing CONFIG.
const Assets := preload("res://presentation/game_assets.gd")
const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Screen := preload("res://config/config_screen.tscn")
const Driver := preload("res://tests/ui_driver.gd")

class TeardownLog extends Logger:
	var errors := 0

	func _log_error(_method: String, _file: String, _line: int, _code: String,
			_reason: String, _notify: bool, kind: int, _traces: Array[ScriptBacktrace]) -> void:
		if kind in [Logger.ERROR_TYPE_ERROR, Logger.ERROR_TYPE_SCRIPT]:
			errors += 1


var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: " + message)
		_failures += 1


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("An installed profile and a display are required")
		quit(2)
		return
	root.size = Vector2i(1920, 1080)
	var layout := Layout.new()
	if not layout.load_assets("user://game", "en"):
		quit(2)
		return
	var options := Settings.new("user://config-sample-lifecycle.cfg")
	options.set_values({"voice_speed": 35, "duck_music_for_voice": true, "duck_effects_for_voice": true,
		"music_volume": 44, "effects_volume": 73, "menu_animation_speed": 100})
	var config := Screen.instantiate()
	config.setup(layout, Assets.new("user://game"), options, false)
	var driver := Driver.new(self)
	var bus_count := AudioServer.bus_count
	var music := AudioServer.get_bus_index("Music")
	var effects := AudioServer.get_bus_index("Effects")
	var music_db := AudioServer.get_bus_volume_db(music)
	var effects_db := AudioServer.get_bus_volume_db(effects)
	root.add_child(config)
	await driver.seconds(0.25)
	await driver.press((config.get_node("Tabs/Row111") as Control).get_global_rect().get_center())
	for reuse in [true, false]:
		var button := config.get_node("Controls/Row309") as Control
		await driver.press(button.get_global_rect().get_center())
		_check((config.get_node("Sample") as AudioStreamPlayer).playing, "Character sample is playing")
		_check(AudioServer.bus_count == bus_count + 1, "Voice preview uses its own temporary tempo bus")
		_check(AudioServer.get_bus_volume_db(music) < music_db - 5.9 and
			AudioServer.get_bus_volume_db(effects) < effects_db - 5.9, "Sample ducks both requested buses")
		var log := TeardownLog.new()
		OS.add_logger(log)
		if reuse:
			root.remove_child(config)
		else:
			config.queue_free() # the pointer still hovers over the playing sample
		await driver.frames(2)
		OS.remove_logger(log)
		_check(log.errors == 0, "CONFIG teardown emitted %d runtime errors" % log.errors)
		_check(AudioServer.bus_count == bus_count and is_equal_approx(AudioServer.get_bus_volume_db(music), music_db)
			and is_equal_approx(AudioServer.get_bus_volume_db(effects), effects_db), "After exit the original mix is restored")
		if reuse:
			root.add_child(config)
			config.reopen(false, false, false)
			await driver.seconds(0.25)
	print("CONFIG sample lifecycle: %d failures" % _failures)
	quit(int(_failures != 0))
