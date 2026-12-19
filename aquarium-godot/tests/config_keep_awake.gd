extends SceneTree
## Follow the real SYSTEM checkbox through to the display server; requires a disposable installed profile.
const Driver := preload("res://tests/ui_driver.gd")
const Settings := preload("res://config/settings.gd")
const App := preload("res://app/main.tscn")

var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: " + message)
		_errors += 1


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/config/button.dat"):
		printerr("An installed profile and a display are required")
		quit(2)
		return
	# If the display server cannot expose this state, this host cannot validate it.
	var before := DisplayServer.screen_is_kept_on()
	DisplayServer.screen_set_keep_on(not before)
	var supported := DisplayServer.screen_is_kept_on() != before
	DisplayServer.screen_set_keep_on(before)
	if not supported:
		printerr("Display server does not report changes to keep-screen-on")
		quit(2)
		return
	var prefs := Settings.new()
	var old: Variant = prefs.value("option_201")
	prefs.set_value("option_201", true)
	DisplayServer.screen_set_keep_on(false)
	var app := App.instantiate()
	root.add_child(app)
	_check(DisplayServer.screen_is_kept_on(), "Launch applies the saved screen-awake policy")
	var driver := Driver.new(self)
	var deadline := Time.get_ticks_msec() + 20000
	while not app.has_node("BootScreen") and Time.get_ticks_msec() < deadline:
		await process_frame
	if app.has_node("BootScreen"):
		app.get_node("BootScreen").call("_leave")
	while (not app.has_node("TitleScreen/Buttons/Config") or app.get_node("TitleScreen/Buttons/Config").disabled) and Time.get_ticks_msec() < deadline:
		await process_frame
	if not app.has_node("TitleScreen/Buttons/Config"):
		_check(false, "Title did not become ready")
	else:
		var title_button: Control = app.get_node("TitleScreen/Buttons/Config")
		await driver.press(title_button.get_global_rect().get_center())
		await driver.seconds(0.45)
		var tab := app.get_node_or_null("ConfigScreen/Tabs/Row108") as Control
		if tab == null:
			_check(false, "Title CONFIG must open")
		else:
			await driver.press(tab.get_global_rect().get_center())
			var toggle := app.get_node_or_null("ConfigScreen/Controls/Row201") as Control
			if toggle == null:
				_check(false, "SYSTEM must expose its keep-screen-on switch")
			else:
				for expected in [false, true]:
					await driver.press(toggle.get_global_rect().get_center())
					_check(DisplayServer.screen_is_kept_on() == expected,
						"SYSTEM checkbox should set the display policy to %s" % expected)
	app.queue_free()
	await process_frame
	prefs.set_value("option_201", old)
	DisplayServer.screen_set_keep_on(before)
	if _errors == 0:
		print("CONFIG keep-screen-on checks passed")
	quit(1 if _errors else 0)
