extends SceneTree
## CONFIG's click-while-typing setting, delivered by the viewport to a real story screen.
## Requires an installed disposable profile; the original scripts and art are not changed.
const Runner := preload("res://story/story_runner.gd")
const Library := preload("res://story/story_library.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Saves := preload("res://story/story_saves.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const STORY := preload("res://story/story_screen.tscn")
const CURRENT := "aqu_01_01:0001"
const NEXT := "aqu_01_01:0002"
const BEFORE_CHOICE := "aqu_01_02:0064"

var _story: Control
var _settings: Settings
var _samples := {}
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	var language := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	_settings = Settings.new("user://click-to-advance-test.cfg")
	_settings.reset(["option_283"])
	_settings.set_value("text_speed", 0)
	InputEvents.map_controller()
	_story = STORY.instantiate()
	var saves := Saves.new("user://click-to-advance-saves")
	if not _story.setup(Assets.new("user://game"), _settings, language, saves):
		_story.free()
		quit(1)
		return
	root.add_child(_story)
	var runner := Runner.new(language)
	var step := runner.start()
	while step.kind == "line" and _samples.size() < 2:
		if step.line.id in [CURRENT, BEFORE_CHOICE]:
			_samples[step.line.id] = runner.snapshot(false)
		step = runner.advance()
	_check(await _exercise(), "Reached the end of the CONFIG 283 checks")
	_story.queue_free()
	await process_frame
	# This fixture owns StoryScreen directly, so Main does not join its background story and picture jobs.
	Visuals.release()
	Library.finish_prefetches()
	print("Click-to-advance: %d failures" % _failures)
	quit(int(_failures > 0))


func _exercise() -> bool:
	if not await _restore(CURRENT):
		return false
	var dialogue: RefCounted = _story.get("_dialogue")
	_click()
	_check(_id() == CURRENT and dialogue.complete(), "Default off: first click completes the current text")
	_click()
	_check(await _until(func() -> bool: return _id() == NEXT), "Default off: second click advances")

	_settings.set_value("option_283", true)
	if not await _restore(CURRENT):
		return false
	_click()
	_check(await _until(func() -> bool: return _id() == NEXT, 1500), "Enabled: first click advances the partially shown text")
	if not await _restore(CURRENT):
		return false
	var accept := InputEventJoypadButton.new()
	accept.button_index = JOY_BUTTON_A
	accept.pressed = true
	root.push_input(accept, true)
	_check(await _until(func() -> bool: return _id() == NEXT, 1500), "Controller accept follows the same preference")

	if not await _restore(CURRENT):
		return false
	var stage: RefCounted = _story.get("_stage")
	stage.play([{"c": "wait", "frames": 300, "click": true}])
	_check(_story.call("presenting"), "A held stage is still presenting")
	_click()
	_check(_id() == CURRENT and not stage.busy() and not dialogue.complete(),
		"The first click releases a held cue only, without skipping its text")
	_click()
	_check(await _until(func() -> bool: return _id() == NEXT, 1500), "A separate click can now advance its reveal")

	for wait in [true, false]:
		if not await _restore(CURRENT):
			return false
		_settings.set_value("wait_for_voice", wait)
		# Supply a deterministic voice clock and one late @t mark to exercise the gate through real input.
		var clock := [0]
		var sought := [-1]
		dialogue.voice_clock = func() -> int: return clock[0]
		dialogue.voice_seek = func(ms: int) -> void: sought[0] = ms
		dialogue.set("_marks", [{"glyph": 1, "ms": 3500}])
		_click()
		if wait:
			_check(_id() == CURRENT and not dialogue.complete() and sought[0] == -1, "322 keeps a pending @t without seeking or advancing")
			clock[0] = 3500
			_click()
		else:
			_check(sought[0] == 3500, "Without 322 the reveal keeps the existing seek to @t")
		_check(await _until(func() -> bool: return _id() == NEXT, 1500), "With the @t gate resolved, the click advances")

	if not await _restore(CURRENT):
		return false
	var line: Dictionary = _story.call("_line")
	var original_stops: Array = line.stops
	line.stops = [2]
	_story.call("_begin_reveal")
	_story.set_process(false)
	_story.set("_speed_mode", "auto_speed")
	_story.set("_wait_seconds", 0.5)
	_click()
	_check(_id() == CURRENT and _story.get("_segment") == 1, "An @p pause advances one part, not a whole line")
	_check(_story.get("_wait_seconds") == 0.0, "A manual @p advance starts a new Auto wait")
	_story.set("_speed_mode", "")
	line.stops = original_stops

	if not await _restore(BEFORE_CHOICE):
		return false
	_click()
	_check(await _until(func() -> bool: return _story.get("_choice").visible, 4000),
		"A click advances to the choice without choosing for the player")
	return true


func _restore(id: String) -> bool:
	if not _samples.has(id) or not _story.call("restore", _samples[id]):
		return false
	if not await _until(func() -> bool: return _id() == id and _story.call("settled")):
		return false
	_story.set_process(false)
	_story.set("_reveal_ticks", 0.0)
	return true


func _click() -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = Vector2(960, 400)
	root.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event, true)


func _id() -> String:
	return _story.call("_line").get("id", "")


func _until(predicate: Callable, timeout := 8000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return predicate.call()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", message)
