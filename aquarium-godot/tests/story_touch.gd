extends SceneTree
## Touch gestures (the recogniser alone, with its own clock) and the controller page in a running story, through
## real events. Needs the isolated profile and a display for the second part.

const Driver := preload("res://tests/ui_driver.gd")
const Gestures := preload("res://story/touch_gestures.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")

var _failures := 0
var _ui: Driver
var _finished := false


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _touch(index: int, position: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	return event


func _drag(index: int, position: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = position
	return event


func _recognise() -> void:
	var g := Gestures.new()
	var o := Vector2(500, 500)
	# one finger: flicks and a tap
	for case in [[Vector2(0, -150), Gestures.SLOT_UP], [Vector2(0, 150), Gestures.SLOT_DOWN],
			[Vector2(-150, 0), Gestures.SLOT_LEFT], [Vector2(150, 0), Gestures.SLOT_RIGHT], [Vector2(5, 3), -1]]:
		g.feed(_touch(0, o, true), 0.0)
		g.feed(_drag(0, o + case[0]), 0.1)
		check(g.feed(_touch(0, o + case[0], false), 0.2) == case[1], "One finger moving %s gives slot %d" % [case[0], case[1]])
	# two fingers: pinch, rotate, multi-tap
	g.feed(_touch(0, o + Vector2(-100, 0), true), 0.0)
	g.feed(_touch(1, o + Vector2(100, 0), true), 0.01)
	g.feed(_drag(0, o + Vector2(-30, 0)), 0.1)
	g.feed(_drag(1, o + Vector2(30, 0)), 0.1)
	g.feed(_touch(0, o + Vector2(-30, 0), false), 0.2)
	check(g.feed(_touch(1, o + Vector2(30, 0), false), 0.2) == Gestures.SLOT_PINCH_IN, "Two fingers closing pinch in")
	g.feed(_touch(0, o + Vector2(-50, 0), true), 0.0)
	g.feed(_touch(1, o + Vector2(50, 0), true), 0.0)
	g.feed(_drag(0, o + Vector2(-150, 0)), 0.1)
	g.feed(_drag(1, o + Vector2(150, 0)), 0.1)
	g.feed(_touch(0, o + Vector2(-150, 0), false), 0.2)
	check(g.feed(_touch(1, o + Vector2(150, 0), false), 0.2) == Gestures.SLOT_PINCH_OUT, "Two fingers opening pinch out")
	g.feed(_touch(0, o + Vector2(-100, 0), true), 0.0)
	g.feed(_touch(1, o + Vector2(100, 0), true), 0.0)
	g.feed(_drag(0, o + Vector2(0, -100)), 0.1) # the left finger goes up, the right one down: clockwise
	g.feed(_drag(1, o + Vector2(0, 100)), 0.1)
	g.feed(_touch(0, o + Vector2(0, -100), false), 0.2)
	check(g.feed(_touch(1, o + Vector2(0, 100), false), 0.2) == Gestures.SLOT_ROTATE_RIGHT, "Two fingers turning clockwise rotate right")
	g.feed(_touch(0, o + Vector2(-100, 0), true), 0.0)
	g.feed(_touch(1, o + Vector2(100, 0), true), 0.0)
	g.feed(_drag(0, o + Vector2(0, 100)), 0.1)
	g.feed(_drag(1, o + Vector2(0, -100)), 0.1)
	g.feed(_touch(0, o + Vector2(0, 100), false), 0.2)
	check(g.feed(_touch(1, o + Vector2(0, -100), false), 0.2) == Gestures.SLOT_ROTATE_LEFT, "...and anticlockwise rotate left")
	g.feed(_touch(0, o + Vector2(-100, 0), true), 0.0)
	g.feed(_touch(1, o + Vector2(100, 0), true), 0.02)
	g.feed(_touch(0, o + Vector2(-100, 0), false), 0.1)
	check(g.feed(_touch(1, o + Vector2(100, 0), false), 0.11) == Gestures.SLOT_MULTI_TAP, "A quick tap with two fingers is a multi-tap")
	# press and tap: one finger held, another taps
	g.feed(_touch(0, o, true), 0.0)
	g.feed(_touch(1, o + Vector2(200, 0), true), 1.0)
	g.feed(_touch(1, o + Vector2(200, 0), false), 1.1)
	check(g.feed(_touch(0, o, false), 1.5) == Gestures.SLOT_PRESS_AND_TAP, "A held finger and a quick tap are press and tap")


func _initialize() -> void:
	_recognise()
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped the story part: no installed game)")
		quit(1 if _failures else 0)
		return
	root.size = Vector2i(1920, 1080)
	_ui = Driver.new(self)
	await _story()
	check(_finished, "The run stopped before its end (a script error above)")
	if _failures == 0:
		print("Story touch and controller checks passed")
	quit(1 if _failures else 0)


func _story() -> void:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://touch-app-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await _ui.frames(10)
	var settings = app.get("_settings")
	var keys: Array[String] = []
	for page in [7, 8]:
		for slot in 16:
			keys.append("input_%d_%d" % [page, slot])
	settings.reset(keys)
	settings.set_value("disable_touch_gestures", false)
	settings.set_value("disable_controller", false)
	app.call("_start_story", {}, "")
	await _ui.seconds(1.5)
	var story: Control = app.get("_screen")
	var asked: Array[String] = []
	story.config_requested.connect(func() -> void: asked.append("config"))
	story.quick_requested.connect(func(save: bool) -> void: asked.append("quick_save" if save else "quick_load"))
	# the controller: button 4 (Back) has nothing by default; give it Quick Save
	settings.set_value("input_8_4", 13)
	await _ui.joy(JOY_BUTTON_BACK)
	check(asked == ["quick_save"], "A controller button runs the command CONFIG gave it (%s)" % [asked])
	asked.clear()
	settings.set_value("disable_controller", true)
	await _ui.joy(JOY_BUTTON_BACK)
	check(asked.is_empty(), "Disable controller support mutes the buttons")
	settings.set_value("disable_controller", false)
	# a flick up runs the touch page's command for it
	settings.set_value("input_7_0", 14)
	await _flick(Vector2(960, 700), Vector2(960, 450))
	check(asked == ["quick_load"], "A flick up runs its assigned command (%s)" % [asked])
	asked.clear()
	settings.set_value("disable_touch_gestures", true)
	await _flick(Vector2(960, 700), Vector2(960, 450))
	check(asked.is_empty(), "Turn off gestures stops them")
	_finished = true
	settings.reset(keys)
	var flags: Array[String] = ["disable_controller", "disable_touch_gestures"]
	settings.reset(flags)
	app.queue_free()
	await _ui.frames(2)


func _flick(from: Vector2, to: Vector2) -> void:
	root.push_input(_touch(0, from, true), true)
	await _ui.frames(1)
	root.push_input(_drag(0, to), true)
	await _ui.frames(1)
	root.push_input(_touch(0, to, false), true)
	await _ui.frames(3)
