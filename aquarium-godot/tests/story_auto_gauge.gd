extends SceneTree
## CONFIG 154/155 through the installed CONFIG and a live story viewport.

const Driver := preload("res://tests/ui_driver.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")
const Runner := preload("res://story/story_runner.gd")
const CENTER := Vector2(960, 400)
const START := "aqu_01_01:0001"
const VOICED := "aqu_01_01:0002"
const BEFORE_CHOICE := "aqu_01_02:0064"
const FILL_PIXELS := Rect2(947, 1058, 58, 8)

var ui: Driver
var app: Control
var story: Control
var settings: RefCounted
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		printerr("Installed game assets are required")
		quit(1)
		return
	root.size = Vector2i(1920, 1080)
	ui = Driver.new(self)
	check(await exercise(), "Reached the end of the Auto gauge scenarios")
	if is_instance_valid(app):
		app.queue_free()
		await ui.frames(3)
	print("Story Auto gauge: %d failures" % failures)
	quit(int(failures != 0))


func exercise() -> bool:
	var language := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	app = (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://auto-gauge-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await ui.frames(10)
	settings = app.get("_settings")
	settings.set_values({"ui_language": language, "option_154": 155, "option_152": 153,
		"text_speed": 100, "auto_speed": 0, "menu_animation_speed": 100, "option_258": 100,
		"option_297": false, "option_295": false, "character_voice_enabled_533": 324,
		"character_voice_volume": 100, "input_5_0": 2, "input_5_1": 9, "input_5_2": 5})
	var runner := Runner.new(language)
	var step := runner.start("aqu_01_01")
	while step.kind == "line" and step.line.id != START:
		step = runner.advance()
	if step.kind != "line":
		return false
	app.call("_start_story", runner.snapshot(true), "")
	story = app.get_node_or_null("StoryScreen") as Control
	if story == null or not await until(func() -> bool: return beat() == START and story.call("settled")):
		return false
	await ui.key(KEY_F3)
	check(await until(func() -> bool: return float(story.get("_wait_seconds")) > 0.08),
		"Auto advances its clock with CONFIG's gauge OFF")
	check(gauge() == null, "OFF mounts no Auto gauge and schedules no gauge processing")
	await ui.press(CENTER, MOUSE_BUTTON_RIGHT)

	# Open true CONFIG over the story, then select row 154 while Auto itself is off.
	app.call("_config", false)
	if not await until(func() -> bool: return app.has_node("ConfigScreen/Controls/Row154")):
		return false
	var config := app.get_node("ConfigScreen")
	await ui.seconds(0.35)
	await ui.press((config.get_node("Controls/Row154") as Control).get_global_rect().get_center())
	var installed_settings: RefCounted = load("res://config/settings.gd").new()
	check(settings.value("option_154") == 154 and installed_settings.value("option_154") == 154,
		"Selecting CONFIG row 154 writes the setting")
	await ui.press((config.get_node("%Back") as Control).get_global_rect().get_center())
	if not await until(func() -> bool: return app.get("_screen") == story):
		return false
	check(gauge() == null, "ON alone in a manual line does not mount a gauge")
	await ui.key(KEY_F3)
	if not await until(func() -> bool: return gauge() != null and gauge().visible, 750):
		check(false, "The real Auto countdown mounts its gauge")
		return false
	var meter := gauge()
	var fill: Rect2 = meter.get("_fill_rect")
	var origin: Vector2 = meter.get("_origin")
	check(origin == Vector2(829, 1044) and fill.position + origin == FILL_PIXELS.position and fill.size == Vector2(184, 8),
		"Original Auto pages are drawn at the coordinates in System.dat")
	var atlas: RefCounted = meter.get("_atlas")
	check(meter.get("_base_page") == atlas.first_page(2) and meter.get("_fill").region == atlas.region_texture(atlas.first_page(3)).region,
		"The gauge uses the real Auto base and fill, not the voice art")
	var first := ui.look(FILL_PIXELS)
	var early: int = meter.get("_fill_pixels")
	await ui.seconds(0.28)
	check(beat() == START and not story.get_node("Audio").voice_playing() and meter.get("_fill_pixels") > early
		and ui.look(FILL_PIXELS) != first, "A silent line fills the drawn gauge without input")
	var ratio: float = float(story.get("_wait_seconds")) * 60.0 / float(story.call("mode_wait_frames", "auto_speed"))
	check(absf(meter.get("_fill_pixels") - minf(ratio, 1) * fill.size.x) <= 3.0,
		"Fill is the real Auto wait clock, not an independent timer")
	await ui.wheel(CENTER, true)
	var backlog := story.get_node("Backlog") as Control
	var covered_clock: float = story.get("_wait_seconds")
	await ui.seconds(0.15)
	check(backlog.visible and not meter.visible and is_equal_approx(covered_clock, story.get("_wait_seconds")),
		"Backlog fades the gauge and freezes Auto's clock")
	await ui.press(CENTER, MOUSE_BUTTON_RIGHT)
	check(await until(func() -> bool: return not backlog.visible and meter.visible), "Closing backlog resumes its original wait")
	app.call("_config", false)
	await ui.seconds(0.38)
	config = app.get_node_or_null("ConfigScreen")
	if config == null:
		return false
	check(not meter.visible and story.get("_speed_mode") == "auto_speed", "CONFIG covers the gauge without cancelling Auto")
	await ui.press((config.get_node("Controls/Row155") as Control).get_global_rect().get_center())
	check(settings.value("option_154") == 155 and not meter.is_processing(), "Selecting OFF retires the live gauge")
	await ui.press((config.get_node("%Back") as Control).get_global_rect().get_center())
	if not await until(func() -> bool: return app.get("_screen") == story):
		return false
	check(not meter.visible and not meter.is_processing(), "The disabled gauge stays idle after returning to story")

	settings.set_values({"option_154": 154, "option_297": true})
	await ui.press(CENTER)
	var audio := story.get_node("Audio")
	if not await until(func() -> bool: return beat() == VOICED and audio.voice_playing()):
		return false
	# Real playback continues; the injected mark and readable cursor arrange a deterministic held @t.
	var dialogue: Variant = story.get("_dialogue")
	var real_clock: Callable = dialogue.voice_clock
	var cursor := [0]
	var line: Dictionary = story.call("_line")
	var original_marks: Array = line.get("voice_marks", [])
	line.voice_marks = [{"glyph": 1, "ms": 1800}]
	dialogue.voice_clock = func() -> int: return cursor[0]
	story.set("_wait_seconds", 0.0)
	story.call("_begin_reveal")
	await ui.seconds(0.18)
	check(audio.voice_playing() and not dialogue.complete() and not meter.visible
		and float(story.get("_wait_seconds")) == 0.0, "A pending @t does not start the wait or gauge")
	cursor[0] = 1800
	settings.set_value("auto_speed", 94)
	check(await until(func() -> bool: return meter.visible and meter.get("_fill_pixels") == int(fill.size.x), 1100),
		"The countdown resumes after @t and saturates at the full atlas page")
	check(beat() == VOICED and audio.voice_playing() and not story.call("_message_wanted"),
		"Voice-only Auto hides the dialog, not the 154 gauge; full gauge does not bypass voice")
	line.voice_marks = original_marks
	dialogue.voice_clock = real_clock
	await ui.press(CENTER, MOUSE_BUTTON_RIGHT)
	await ui.seconds(0.1)
	check(not meter.visible and not meter.is_processing(), "Cancelling Auto removes the display and leaves no ticking gauge")

	runner = Runner.new(language)
	step = runner.start("aqu_01_02")
	while step.kind == "line" and step.line.id != BEFORE_CHOICE:
		step = runner.advance()
	if step.kind != "line" or not story.call("restore", runner.snapshot(true)):
		return false
	if not await until(func() -> bool: return beat() == BEFORE_CHOICE and story.call("settled")):
		return false
	settings.set_value("auto_speed", 100)
	await ui.key(KEY_F3)
	if not await until(func() -> bool: return story.get("_choice").visible):
		return false
	await ui.seconds(0.12)
	check(story.get("_speed_mode") == "auto_speed" and not meter.visible and not meter.is_processing(),
		"No gauge or countdown runs while the player is choosing, even when Auto remains selected")
	var former_meter := weakref(meter) as WeakRef
	app.call("_title")
	return await until(func() -> bool: return former_meter.get_ref() == null)


func gauge() -> Control:
	return story.get_node_or_null("AutoGauge") as Control


func beat() -> String:
	return story.call("_line").get("id", "")


func until(test: Callable, timeout := 6500) -> bool:
	var deadline := Time.get_ticks_msec() + timeout
	while not test.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return test.call()


func check(result: bool, why: String) -> void:
	if not result:
		failures += 1
		printerr("FAIL: ", why)
