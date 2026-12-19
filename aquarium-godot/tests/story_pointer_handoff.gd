extends SceneTree
## Dispatch touch, mouse and directional input through the live story viewport.
const Main := preload("res://app/main.tscn")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func emit_event(event: InputEvent) -> void:
	root.push_input(event, true)
	await process_frame


func touch(point: Vector2, pressed: bool, index := 0) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	await emit_event(event)


func drag(point: Vector2, index := 0) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = point
	await emit_event(event)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + message)


func wait_for(condition: Callable, timeout := 18000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return condition.call()


func _run() -> void:
	var lang := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	Settings.new().set_values({"ui_language":lang, "tooltips":191, "quick_config_panel":148,
		"disable_touch_gestures":true, "option_205":206, "autosave_at_events":0})
	var app := Main.instantiate()
	app._saves = Saves.new("user://test-input-handoff")
	root.add_child(app)
	if not await wait_for(func() -> bool: return app._screen != null and app._screen.name == "BootScreen"):
		check(false, "boot screen")
	else:
		await title_touch(app)
		var runner := Runner.new(lang)
		runner.start("aqu_01_01")
		runner.advance()
		app._start_story(runner.snapshot(true))
		if await wait_for(func() -> bool: return app._screen != null and app._screen.name == "StoryScreen" and app._screen.settled() and not app._screen.presenting()):
			await exercise(app._screen)
		else:
			check(false, "story did not reach input")
	app.queue_free()
	await process_frame
	print("Pointer ownership ", lang, ": ", failures, " failures")
	quit(int(failures > 0))


func physical_tap(point: Vector2) -> void:
	for down: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = root.get_final_transform() * point
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await process_frame
		await create_timer(0.04).timeout


func title_touch(app: Control) -> void:
	root.size = Vector2i(1440, 648) # The physical tap is transformed through the 20:9 letterbox.
	await process_frame
	await physical_tap(Vector2(970, 525))
	var title_ready := func() -> bool:
		return app._screen.name == "TitleScreen" and not app._screen._buttons_by_order[0].disabled
	if not await wait_for(title_ready):
		check(false, "title accepts input after cold boot")
		return
	for attempt in 2:
		if attempt:
			root.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
			root.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		var button: Control = app._screen.find_child("Config", true, false)
		await physical_tap(button.get_global_rect().get_center())
		if not await wait_for(func() -> bool: return app._screen.name == "ConfigScreen", 5000):
			check(false, "physical touch opens CONFIG from title at 20:9")
			return
		app._close_config()
		check(await wait_for(title_ready), "title accepts another tap after CONFIG")
	# Story fixture sends viewport-local events; no simulated mouse warps are needed.


func exercise(story: Control) -> void:
	var panel := story.get_node("Panels") as Control
	var help := panel.get_node("Help") as Label
	for edge: Vector2 in [Vector2(840, 1065), Vector2(4, 865)]:
		await touch(edge, true)
		await touch(edge, false)
		await create_timer(0.45).timeout
		check(not panel.has_key_focus(), "edge tap does not invent navigation focus")
		check(not help.visible, "no tooltip from a lifted finger")
		# Re-enter the open rail: the real contact gets feedback, unlike a stale focus.
		await touch(edge, true)
		await drag(Vector2(1300, 430))
		await create_timer(0.35).timeout
		check(not panel.has_key_focus() and not help.visible, "drag to the picture leaves neither focus nor tooltip")
		await touch(Vector2(1300, 430), false)
	# A second finger cannot drag or release another contact's slider.
	await touch(Vector2(4, 865), true)
	await touch(Vector2(4, 865), false)
	await create_timer(0.45).timeout
	var slider: Rect2 = panel._quick.bounds(5, panel._quick_origin())
	var center := slider.get_center()
	var triggered: Array = []
	story.quick_requested.connect(func(save: bool) -> void: triggered.append(save))
	story._settings.set_values({"disable_touch_gestures":false, "input_7_3":14})
	await touch(center, true)
	var initial: int = story._settings.value("text_speed")
	await drag(center + Vector2(75, 0))
	await touch(center + Vector2(75, 0), false)
	check(story._settings.value("text_speed") != initial, "dragging the Quick Config slider changes text speed")
	check(triggered.is_empty(), "the slider drag does not also execute a story flick")
	await touch(center, true)
	var first: int = story._settings.value("text_speed")
	await touch(center + Vector2(45, 0), true, 1)
	await drag(center + Vector2(64, 0), 1)
	await touch(center + Vector2(64, 0), false, 1)
	check(story._settings.value("text_speed") == first, "a second finger cannot change the slider")
	await drag(center + Vector2(40, 0))
	check(story._settings.value("text_speed") != first, "first finger retains the slider after second finger lifts")
	await touch(center + Vector2(40, 0), false)
	await touch(Vector2(1900, 94), true)
	var canceled := InputEventScreenTouch.new()
	canceled.position = Vector2(1900, 94)
	canceled.canceled = true
	await emit_event(canceled)
	await create_timer(0.45).timeout
	check(panel._save_progress == 0 and panel.preview_slot() == -1, "cancel without focus change releases the raised touch rail")
	var key := InputEventKey.new()
	key.keycode = KEY_DOWN
	key.physical_keycode = KEY_DOWN
	key.pressed = true
	await emit_event(key)
	key.pressed = false
	await emit_event(key)
	check(await wait_for(func() -> bool: return help.visible, 1500) and panel.has_key_focus(),
		"keyboard navigation owns a real tooltip without a pointer")
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(1250, 405)
	motion.global_position = motion.position
	motion.relative = Vector2(20, 1)
	await emit_event(motion)
	await create_timer(0.25).timeout
	check(not panel.has_key_focus() and not help.visible, "real mouse motion takes ownership from navigation focus")

	await touch(Vector2(1200, 640), true)
	await drag(Vector2(1275, 640))
	await touch(Vector2(1275, 640), false)
	check(triggered == [false], "the same horizontal drag on the stage still fires once")
	triggered.clear()
	story._settings.set_value("input_7_0", 14)
	story._stage.play([{"c":"input", "locked":true}])
	check(story._stage.input_locked, "script lock engaged")
	await touch(Vector2(1200, 640), true)
	await drag(Vector2(1200, 450))
	await touch(Vector2(1200, 450), false)
	check(triggered.is_empty(), "script-locked flick cannot quick-load")
	story._stage.play([{"c":"input", "locked":false}])
	await touch(Vector2(1200, 640), true)
	await drag(Vector2(1200, 450))
	await touch(Vector2(1200, 450), false)
	check(triggered == [false], "same flick works once after the script releases input")
