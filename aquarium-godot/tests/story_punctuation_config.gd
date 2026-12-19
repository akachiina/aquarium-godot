extends SceneTree
## Select each real CONFIG control, restore the same installed opening and sample the glyph
## immediately after its comma. No synthetic string, timing-array assertion or user save.
const Main := preload("res://app/main.tscn")
const Settings := preload("res://config/settings.gd")
const Saves := preload("res://story/story_saves.gd")
const Driver := preload("res://tests/ui_driver.gd")

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/manifest.json"):
		printerr("story_punctuation_config requires X11 and a disposable installed profile")
		quit(2)
		return
	Settings.new().set_values({"ui_language": "en", "window_mode": 178, "window_size": 184,
		"text_speed": 50, "option_205": 206, "autosave_at_events": 0, "tooltips": 192})
	var app := Main.instantiate()
	app._saves = Saves.new("user://test-punctuation")
	root.add_child(app)
	if not await _wait(func() -> bool: return app.has_node("BootScreen")) or not app._start_story({}, "aqu_01_01", "jp"):
		printerr("Could not start the installed opening")
		quit(2)
		return
	var story: Control = app._screen
	if not await _wait(func() -> bool: return story.settled() and not story.presenting()) \
			or story.current_text() != "──辺りは一面、火の海だった。":
		printerr("Expected the opening narration with an internal full-width comma")
		quit(2)
		return
	var saved: Dictionary = story.snapshot()
	saved.text_complete = false
	var driver := Driver.new(self)
	var samples: Array[Image] = []
	for option in [280, 281]:
		app._config(false)
		var config: Control = app._screen
		await driver.press((config.get_node("Tabs/Row110") as BaseButton).get_global_rect().get_center())
		await driver.press((config.get_node("Controls/Row%d" % option) as BaseButton).get_global_rect().get_center())
		await driver.press((config.get_node("%Back") as BaseButton).get_global_rect().get_center())
		if not await _wait(func() -> bool: return app._screen == story) or not story.restore(saved):
			printerr("CONFIG failed to return to the same story")
			quit(1)
			return
		await _wait(story.settled)
		# Step the real screen (including its message layer) from the same reveal boundary.
		story._begin_reveal()
		samples.append(await _story_frame(story, 20))
	# The comma is character 7. At tick 20 火 is still absent with the pause
	# (onset 22), and already four ticks into its six-tick fade without it (onset 16).
	var x: int = (1920 - story.current_text().length() * 37) / 2 + 8 * 37
	var before := Rect2i(x - 36, 474, 32, 130)
	var after := Rect2i(x + 2, 474, 30, 130)
	var paused := _lit(samples[0], after)
	var immediate := _lit(samples[1], after)
	if _lit(samples[0], before) == 0 or _lit(samples[1], before) == 0 or paused != 0 or immediate < 5:
		_failed = true
		printerr("Rendered comma/next glyph: %d/%d paused, %d/%d unpaused" % [
			_lit(samples[0], before), paused, _lit(samples[1], before), immediate])
	print("Punctuation Delay: next glyph at tick 20, ON=%d lit pixels / OFF=%d" % [paused, immediate])
	# ASCII comma has its own unconditional delay in the original, unlike the period.
	if not app._start_story({}, "aqu_01_01", "en"):
		quit(2)
		return
	story = app._screen
	await _wait(story.settled)
	story._runner.advance()
	story._show_current(true)
	await _wait(story.settled)
	var first_row: String = story.rendered_text_lines()[0]
	var at := first_row.find(", ")
	if at < 0:
		printerr("Expected an authored English comma before the next word")
		quit(2)
		return
	saved = story.snapshot()
	saved.text_complete = false
	var following := Rect2i((1920 - first_row.length() * 19) / 2 + (at + 2) * 19 + 1, 477, 16, 63)
	for option in [280, 281]:
		app._settings.set_value("option_280", option)
		story.restore(saved)
		await _wait(story.settled)
		story._begin_reveal()
		var early := _lit(await _story_frame(story, at + 6), following)
		var late := _lit(await _story_frame(story, 8), following)
		print("English comma row %d: early=%d late=%d" % [option, early, late])
		if early != 0 or late < 5:
			_failed = true
			printerr("English comma must hold the following word even when the JP delay is disabled")
	root.remove_child(app)
	app.free()
	quit(1 if _failed else 0)


func _story_frame(story: Control, frames: int) -> Image:
	story.set_process(false)
	for tick in frames:
		story._process(1.0 / 60.0)
	story.set_process(false)
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _wait(predicate: Callable) -> bool:
	var until := Time.get_ticks_msec() + 45000
	while not predicate.call() and Time.get_ticks_msec() < until:
		await process_frame
	return predicate.call()


func _lit(image: Image, region: Rect2i) -> int:
	var count := 0
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			count += int(image.get_pixel(x, y).get_luminance() > 0.12)
	return count
