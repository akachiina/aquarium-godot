extends SceneTree
## CONFIG's mouse page in a running story, through the real input path: the right button, the gestures made with
## it, the middle and side buttons, and "Disable mouse gestures". Needs the isolated profile and a display.

const Driver := preload("res://tests/ui_driver.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")

var _failures := 0
var _ui: Driver
var _events: Array[String] = []
var _finished := false


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	root.size = Vector2i(1920, 1080)
	_ui = Driver.new(self)
	await _run()
	check(_finished, "The run stopped before its end (a script error above)")
	DirAccess.remove_absolute("user://story-mouse-check.cfg")
	if _failures == 0:
		print("Story mouse checks passed")
	quit(1 if _failures else 0)


func _story() -> Array:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://mouse-app-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await _ui.frames(10)
	var keys: Array[String] = []
	for slot in 8:
		keys.append("input_6_%d" % slot)
	var settings = app.get("_settings")
	settings.reset(keys)
	settings.set_value("option_477", false)
	app.call("_start_story", {}, "")
	await _ui.seconds(1.5)
	var story: Control = app.get("_screen")
	_events.clear()
	story.quick_requested.connect(func(save: bool) -> void: _events.append("quick_save" if save else "quick_load"))
	story.config_requested.connect(func() -> void: _events.append("config"))
	return [app, story, settings]


func _gesture(offset: Vector2) -> Array:
	var made := await _story()
	check(made[1].scene_file_path == "res://story/story_screen.tscn", "A story is running")
	await _ui.drag(Vector2(960, 400), Vector2(960, 400) + offset, MOUSE_BUTTON_RIGHT)
	made[0].queue_free()
	await _ui.frames(2)
	return _events.duplicate()


func _run() -> void:
	var made := await _story()
	var app: Control = made[0]
	var story: Control = made[1]
	var settings = made[2]
	check(Driver.unsized(story).is_empty(), "No clickable control without an area")
	var middle := Vector2(960, 400)
	await _ui.press(middle, MOUSE_BUTTON_RIGHT)
	check(story.get("_interface_hidden"), "Right click hides the interface")
	await _ui.press(middle)
	check(not story.get("_interface_hidden"), "...and a click brings it back")
	await _ui.drag(middle, middle + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
	check(story.get_node("Backlog").visible, "Right + up opens the backlog")
	await _ui.seconds(0.35)
	await _ui.press(middle, MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.35)
	check(not story.get_node("Backlog").visible, "...and a right click closes it")
	settings.set_value("input_6_1", 4)
	await _ui.press(middle, MOUSE_BUTTON_MIDDLE)
	check(story.get_node("Backlog").visible, "A reassigned middle button follows CONFIG")
	await _ui.seconds(0.35)
	await _ui.press(middle, MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.35)
	for pair in [[MOUSE_BUTTON_XBUTTON1, 2], [MOUSE_BUTTON_XBUTTON2, 3]]:
		settings.set_value("input_6_%d" % pair[1], 27)
		var side := InputEventMouseButton.new()
		side.position = middle
		side.global_position = middle
		side.button_index = pair[0]
		side.pressed = true
		root.push_input(side, true)
		check(Engine.time_scale > 1.0, "Side button %d starts assigned Fast Mode" % pair[1])
		side.pressed = false
		root.push_input(side, true)
		check(is_equal_approx(Engine.time_scale, 1.0), "Releasing side button %d ends Fast Mode" % pair[1])
		Engine.time_scale = 1.0 # isolate the second button even on failure
	settings.set_value("option_477", true)
	await _ui.drag(middle, middle + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
	check(not story.get_node("Backlog").visible and story.get("_interface_hidden"), "With gestures disabled the drag is a plain right click")
	app.queue_free()
	await _ui.frames(2)
	# the rest leave the story (a confirmation, CONFIG), so each gets its own
	check(await _gesture(Vector2(200, 0)) == ["quick_save"], "Right + right is Quicksave")
	check(await _gesture(Vector2(-200, 0)) == ["quick_load"], "Right + left is Quickload")
	check(await _gesture(Vector2(0, 200)) == ["config"], "Right + down opens CONFIG")
	await _ui.frames(30)
	_finished = true
