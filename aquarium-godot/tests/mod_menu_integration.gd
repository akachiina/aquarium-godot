extends SceneTree
## Uses a disposable profile with the licensed game's files installed.
const Main := preload("res://app/main.tscn")
const Title := preload("res://title/title_screen.tscn")
const Menu := preload("res://mods/ui/mod_menu.tscn")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not FileAccess.file_exists("user://game/manifest.json"):
		printerr("Install the original game into a disposable profile first.")
		quit(2)
		return
	var app := Main.instantiate()
	root.add_child(app)
	await process_frame
	app._title("bonus_return")
	if not await _wait(func() -> bool:
			return _screen(app, Title) and app._screen._mod_button != null and not app._screen._mod_button.disabled):
		check(false, "the validated installation should open TITLE with the Mods button")
		quit(1)
		return
	app._screen._mod_button.pressed.emit()
	if not await _wait(func() -> bool: return _screen(app, Menu)):
		check(false, "MOD on TITLE opens the actual MOD MENU")
		quit(1)
		return
	app._screen.title_button_visibility_requested.emit(false)
	check(not app._mods.title_button_visible(), "hide is persisted without touching package activation")
	app._screen.back_requested.emit()
	check(await _wait(func() -> bool: return _screen(app, Title) and app._screen._menu_ready), "Back returns to TITLE")
	if _screen(app, Title):
		check(app._screen.get_node("%Buttons").get_node_or_null("Mod") == null, "hidden MOD has no control or focus slot")
		var shortcut := InputEventKey.new()
		shortcut.pressed = true
		shortcut.ctrl_pressed = true
		shortcut.physical_keycode = KEY_M
		root.push_input(shortcut, true)
		await process_frame
		check(app._mods.title_button_visible() and app._screen._mod_button != null, "accessible restore restores immediately")
	print("MOD menu integration: %d failures" % failures)
	app.queue_free()
	await process_frame
	quit(1 if failures else 0)

func _screen(app: Node, kind: PackedScene) -> bool:
	return is_instance_valid(app._screen) and app._screen.scene_file_path == kind.resource_path

func _wait(until: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline and not until.call():
		await process_frame
	return until.call()

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)
