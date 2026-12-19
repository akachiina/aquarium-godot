extends SceneTree
## Run on an installed disposable profile, with a display. --jp selects Japanese.
const Runner := preload("res://story/story_runner.gd")
const Driver := preload("res://tests/ui_driver.gd")
const CENTER := Vector2(960, 400)
const FIRST := "aqu_01_01:0002"
const BEFORE_CHOICE := "aqu_01_02:0064"
var ui: Driver
var settings: RefCounted
var story: Control
var app: Control
var samples := {}
var failures := 0
var milestone := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	ui = Driver.new(self)
	var done := await _exercise()
	check(done, "Reached the end of the Voice-only Auto checks (last: %s)" % milestone)
	if is_instance_valid(app):
		app.queue_free()
		await ui.frames(3)
	print("Voice-only Auto: %d failures" % failures)
	quit(int(failures > 0))


func _exercise() -> bool:
	var language := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	app = (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(app)
	settings = app.get("_settings")
	settings.set_values({"ui_language": language, "text_speed": 100, "auto_speed": 0,
		"skip_speed": 0, "keep_voice": true, "input_5_0": 2, "input_5_1": 9, "input_5_2": 5,
		"character_voice_enabled_533": 324, "character_voice_volume": 100, "option_297": false})
	milestone = "boot screen"
	if not await until(func() -> bool: return app.has_node("BootScreen"), 55000):
		return false
	milestone = "title"
	await ui.key(KEY_ENTER)
	if not await until(func() -> bool: return app.has_node("TitleScreen/Buttons/Config")):
		return false
	var config: BaseButton = app.get_node("TitleScreen/Buttons/Config")
	if not await until(func() -> bool: return not config.disabled):
		return false
	milestone = "open CONFIG"
	await ui.press(config.get_global_rect().get_center())
	if not await until(func() -> bool: return app.has_node("ConfigScreen")):
		return false
	var screen := app.get_node("ConfigScreen")
	await ui.seconds(0.5)
	screen.call("_open_tab", 3)
	await ui.frames(4)
	var toggle: Control = screen.get_node("Controls/Row297")
	await ui.press(toggle.get_global_rect().get_center())
	var reopened: RefCounted = load("res://config/settings.gd").new()
	check(settings.value("option_297") == true and reopened.value("option_297") == true,
		"The real CONFIG switch persists in settings")
	milestone = "close CONFIG"
	var back: Control = screen.get_node("%Back")
	await ui.press(back.get_global_rect().get_center())
	if not await until(func() -> bool: return not app.has_node("ConfigScreen")):
		return false

	milestone = "start story"
	app.call("_start_story")
	story = app.get("_screen")
	var runner := Runner.new(language)
	var step := runner.start()
	while step.kind == "line" and samples.size() < 4:
		if step.line.id in ["aqu_01_01:0001", FIRST, "aqu_01_01:0060", BEFORE_CHOICE]:
			samples[step.line.id] = runner.snapshot(true)
		step = runner.advance()
	milestone = "load first unvoiced beat"
	if samples.size() != 4 or not await load_scene("aqu_01_01:0001"):
		return false
	milestone = "advance to first voiced beat"
	await ui.press(CENTER)
	if not await until(func() -> bool: return _id() == FIRST and _voice()):
		return false
	check(story.call("_message_wanted"), "CONFIG on, Auto off: the voiced text remains shown")
	await ui.key(KEY_F3)
	check(story.get("_speed_mode") == "auto_speed" and not story.call("_message_wanted"),
		"Starting Auto hides the text whose own voice has begun")
	check(story.get_node("Panels").visible, "Voice-only Auto does not hide its controls")
	milestone = "hide under Auto"
	if not await until(func() -> bool: return _alpha() < 0.01, 1000):
		check(false, "The actual drawn message fades away")
		return false
	milestone = "open backlog"
	await ui.wheel(CENTER, true)
	var backlog: Control = story.get_node("Backlog")
	check(backlog.visible, "Mouse wheel opens the backlog while the voiced text is hidden")
	milestone = "wait for natural end of voice"
	if not await until(func() -> bool: return not _voice()):
		return false
	check(_id() == FIRST and not story.call("_message_wanted"),
		"The beat remains hidden after its own short clip finishes while Auto waits")
	milestone = "close backlog"
	await ui.press(CENTER, MOUSE_BUTTON_RIGHT)
	if not await until(func() -> bool: return not backlog.visible):
		return false
	check(story.get("_speed_mode") == "auto_speed", "Closing the backlog resumes Auto")
	await ui.press(CENTER, MOUSE_BUTTON_RIGHT)
	check(story.get("_speed_mode") == "" and story.call("_message_wanted"),
		"Right click cancels Auto and shows the current text")
	check(await until(func() -> bool: return _alpha() > 0.99), "The actual drawn message returns")

	# Auto is already on when a new voiced beat starts, followed by unvoiced narration while 321 keeps the clip.
	milestone = "load later unvoiced beat"
	if not await load_scene("aqu_01_01:0060"):
		return false
	await ui.key(KEY_F3)
	await ui.press(CENTER)
	milestone = "advance to a long voice with Auto on"
	if not await until(func() -> bool: return _id() == "aqu_01_01:0061" and _voice()):
		return false
	check(not story.call("_message_wanted"), "Auto already on also hides a newly voiced beat")
	await ui.press(CENTER)
	milestone = "show narration over held audio"
	if not await until(func() -> bool: return _id() == "aqu_01_01:0062" and not story.call("presenting")):
		return false
	check(_voice() and story.call("_message_wanted"), "The kept voice does not hide the next unvoiced narration")

	# A silent load does not inherit the preceding marker even if the new beat normally has a voice.
	milestone = "silent load of a voiced beat"
	if not await load_scene(FIRST):
		return false
	check(not _voice() and story.call("_message_wanted") and story.get("_speed_mode") == "",
		"Loading a voiced beat restores its text silently and exits Auto")
	milestone = "prepare muted beat"
	if not await load_scene("aqu_01_01:0001"):
		return false
	settings.set_value("character_voice_enabled_533", 325)
	await ui.key(KEY_F3)
	await ui.press(CENTER)
	milestone = "enter muted beat"
	if not await until(func() -> bool: return _id() == FIRST and not story.call("presenting")):
		return false
	check(not _voice() and story.call("_message_wanted"), "A muted character still has visible text in Auto")
	settings.set_value("character_voice_enabled_533", 324)
	await ui.key(KEY_F1) # Replay the current line, not a backlog clip.
	check(_voice() and not story.call("_message_wanted"), "Replaying the current voice counts for this beat")
	settings.set_value("option_297", false)
	check(story.call("_message_wanted"), "CONFIG off, Auto on: the current beat is shown")
	settings.set_value("option_297", true)
	await ui.key(KEY_F2)
	check(story.get("_speed_mode") != "auto_speed" and story.call("_message_wanted"),
		"Skip leaves Voice-only Auto without inheriting its hidden state")

	milestone = "reach first real choice in Auto"
	if not await load_scene(BEFORE_CHOICE):
		return false
	settings.set_value("option_295", false)
	await ui.key(KEY_F3)
	await ui.press(CENTER)
	if not await until(func() -> bool: return story.get("_choice").visible):
		return false
	check(story.get("_speed_mode") == "auto_speed", "Choice remains visible when the player keeps Auto active")
	return true


func _id() -> String:
	return story.call("_line").get("id", "")


func _voice() -> bool:
	return story.get_node("Audio").voice_playing()


func _alpha() -> float:
	return story.get("_message").modulate.a


func load_scene(id: String) -> bool:
	if not story.call("restore", samples[id]):
		return false
	return await until(func() -> bool: return _id() == id and story.call("settled"))


func until(test: Callable, timeout := 8000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout
	while not test.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return test.call()


func check(result: bool, why: String) -> void:
	if not result:
		failures += 1
		printerr("FAIL: ", why)
