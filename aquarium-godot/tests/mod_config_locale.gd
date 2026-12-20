extends SceneTree
const Screen := preload("res://config/config_screen.tscn")
const Picker := preload("res://mods/ui/mod_locale_picker.gd")
const Runtime := preload("res://mods/mod_runtime.gd")
const Settings := preload("res://config/settings.gd")
var errors := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var profile := "user://qa-config-locale-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var runtime := Runtime.new(profile.path_join("mods"))
	var settings := Settings.new(profile.path_join("settings.cfg"))
	settings.set_value("ui_language", "jp")
	var catalog := runtime.locales
	_check(catalog.register("org.example.test", "qaa-ui", "Synthetic", {
		"aquarium.config.mod_interface_language": "TEST INTERFACE"
	}, {}), "register mod UI text")
	var screen := Screen.instantiate()
	var controls := screen.get_node("Controls")
	screen._tab = 0
	screen._sync_mod_locale()
	_check(not controls.has_node("ModInterfaceLanguage"), "vanilla settings has no additional control")
	screen.mod_locale_factory = func() -> Control:
		var picker := Picker.new()
		picker.setup(catalog.locales("ui"), runtime.locale_preference("ui", ""),
			func(locale: String) -> bool: return runtime.set_locale_preference("ui", locale), catalog.resolve_ui)
		return picker
	screen._sync_mod_locale()
	var picker := controls.get_node_or_null("ModInterfaceLanguage") as OptionButton
	_check(picker != null, "native CONFIG first tab mounts the optional picker")
	if picker != null:
		picker.item_selected.emit(1)
		_check(runtime.locale_preference("ui", "") == "qaa-ui" and picker.text.begins_with("TEST INTERFACE"),
			"select and immediately render a synthetic caption")
		_check(runtime.locale_preference("story", "jp") == "jp" and settings.value("ui_language") == "jp",
			"the story and native CONFIG asset language remain untouched")
		screen._sync_mod_locale()
		var reopened := controls.get_node("ModInterfaceLanguage") as OptionButton
		_check(reopened.selected == 1 and reopened.text.begins_with("TEST INTERFACE"), "rebuild preserves selection")
		reopened._persist = func(_locale: String) -> bool: return false
		reopened.item_selected.emit(0)
		_check(reopened.selected == 1 and runtime.locale_preference("ui", "") == "qaa-ui", "failed writes restore the selected item")
	screen._tab = 1
	screen._sync_mod_locale()
	_check(not controls.has_node("ModInterfaceLanguage"), "other tabs have no extra control")
	screen.free()
	print("Mod CONFIG locale: %d failures" % errors)
	quit(int(errors != 0))

func _check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		printerr("FAIL: ", message)
