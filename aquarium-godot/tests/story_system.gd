extends SceneTree
## The CONFIG commands about skipping, the window and the machine, in a running story, through real key events:
## Skip All / Skip Viewed held, Skip All Mode, Fast Mode held, Panic Mode, the screenshot and the display switch.
## Needs the isolated profile and a display.

const AssignmentPanel := preload("res://config/assignment_panel.gd")
const Driver := preload("res://tests/ui_driver.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")

var _failures := 0
var _ui: Driver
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
	if _failures == 0:
		print("Story system checks passed")
	quit(1 if _failures else 0)


func _key_of(story: Control, command: int) -> int:
	for keycode in AssignmentPanel.KEYBOARD_KEYS:
		var event := InputEventKey.new()
		event.keycode = keycode
		if story.call("_command_of", event) == command:
			return keycode
	return 0


func _run() -> void:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://system-app-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await _ui.frames(10)
	var settings = app.get("_settings")
	settings.set_value("ui_language", "en")
	var keys: Array[String] = []
	for page in [5]:
		for slot in 60:
			keys.append("input_%d_%d" % [page, slot])
	settings.reset(keys)
	app.call("_start_story", {}, "")
	await _ui.seconds(1.5)
	var story: Control = app.get("_screen")
	check(story.scene_file_path == "res://story/story_screen.tscn", "A story is running")
	var layout = load("res://config/config_layout.gd").new() # the app builds it while loading, which this test skips
	check(layout.load_assets("user://game", "en"), "CONFIG's layout loads")
	story.key_defaults = layout.keyboard_defaults

	for pair in [[KEY_F9, 8], [KEY_F10, 6], [KEY_F11, 9]]: # keys the defaults do not give these commands
		settings.set_value("input_5_%d" % AssignmentPanel.KEYBOARD_KEYS.find(pair[0]), pair[1])
	# Skip All (8): the key held skips, and letting go stops
	var skip_all := _key_of(story, 8)
	check(skip_all != 0, "Skip All has a key by default")
	if skip_all != 0:
		await _ui.key_event(skip_all, true)
		check(story.get("_speed_mode") == "skip_speed" and story.get("_skip_scope") == "all", "Skip All held starts skipping everything")
		await _ui.key_event(skip_all, false)
		check(story.get("_speed_mode") == "", "...and letting go stops it")
	var skip_viewed := _key_of(story, 6)
	if skip_viewed != 0:
		await _ui.key_event(skip_viewed, true)
		check(story.get("_speed_mode") == "" or story.get("_skip_scope") == "viewed", "Skip Viewed held never skips unread text")
		await _ui.key_event(skip_viewed, false)
		check(story.get("_speed_mode") == "", "...and letting go stops it")
	var skip_all_mode := _key_of(story, 9)
	if skip_all_mode != 0:
		await _ui.key(skip_all_mode)
		check(story.get("_speed_mode") == "skip_speed" and story.get("_skip_scope") == "all", "Skip All Mode starts skipping")
		await _ui.key(KEY_ESCAPE)
		story.call("_set_speed_mode", "")

	# Fast Mode (27) lasts while held
	var fast := _key_of(story, 27)
	check(fast != 0, "Fast Mode has a key by default")
	if fast != 0:
		await _ui.key_event(fast, true)
		check(Engine.time_scale > 1.0, "Fast Mode held speeds time up")
		await _ui.key_event(fast, false)
		check(is_equal_approx(Engine.time_scale, 1.0), "...and letting go brings it back")

	# CONFIG takes input from the story, so the release goes to a different screen.
	for held in [fast, skip_all]:
		if held == 0:
			continue
		await _ui.key_event(held, true)
		app.call("_config", false)
		await _ui.key_event(held, false)
		app.call("_close_config")
		check(is_equal_approx(Engine.time_scale, 1.0) and story.get("_speed_mode") == "",
			"A release in CONFIG must not leave Fast Mode or held Skip running in the story")
		story.call("release_command", 27)
		story.call("release_command", 8)

	# Panic Mode (18): a cover and no sound, until a click
	var panic := _key_of(story, 18)
	check(panic != 0, "Panic Mode has a key by default")
	if panic != 0:
		if fast != 0:
			await _ui.key_event(fast, true)
		var old_title := root.title
		await _ui.key(panic)
		if fast != 0:
			await _ui.key_event(fast, false)
			check(is_equal_approx(Engine.time_scale, 1.0), "Panic takes input without stranding global Fast Mode")
		check(root.title == "New Text Document.txt", "Panic uses the original localized Notepad window title")
		var cover := app.get_node_or_null("PanicCover") as Control
		check(cover != null and cover.size.is_equal_approx(Vector2(1920, 1080)), "Panic Mode covers the screen")
		check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "...and mutes the sound")
		check(not app.get_node("GameCursor").visible, "the game cursor does not give away Panic Mode")
		app._on_focus(false)
		app._on_focus(true)
		check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")),
			"refocusing the window does not leak game audio under Panic Mode")
		var image := Image.load_from_file("user://game/system/panicmode.bmp")
		var art: Texture2D = cover.get("_art") if cover != null else null
		check(art != null and image != null and art.get_size() == Vector2(1920, 1080)
			and art.get_image().get_data() == image.get_data(), "Panic draws the installed original notepad image")
		if art != null and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			var frame := root.get_texture().get_image()
			var mismatches := 0
			var dark := 0
			for y in range(5, frame.get_height() - 2, 7):
				for x in range(5, frame.get_width() - 2, 7):
					var sample := (Vector2(x, y) + Vector2(0.5, 0.5)) * Vector2(image.get_size()) \
						/ Vector2(frame.get_size()) - Vector2(0.5, 0.5)
					var at := Vector2i(sample.floor())
					var frac := sample - Vector2(at)
					var top := image.get_pixelv(at).lerp(image.get_pixelv(at + Vector2i.RIGHT), frac.x)
					var bottom := image.get_pixelv(at + Vector2i.DOWN).lerp(image.get_pixelv(at + Vector2i.ONE), frac.x)
					var target := top.lerp(bottom, frac.y)
					var observed := frame.get_pixel(x, y)
					if target.r < 0.75:
						dark += 1
					if maxf(absf(target.r - observed.r), maxf(absf(target.g - observed.g),
							absf(target.b - observed.b))) > 2.0 / 255.0:
						mismatches += 1
			check(dark > 0 and mismatches == 0,
				"the scaled viewport shows the original notepad art (%d mismatches)" % mismatches)
		await _ui.key(KEY_SPACE)
		check(app.get_node_or_null("PanicCover") != null, "Keys do not leave it")
		await _ui.press(Vector2(900, 500))
		check(app.get_node_or_null("PanicCover") == null, "A click returns to the game")
		check(root.title == old_title, "leaving Panic restores the original window title")
		check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "...with the sound back")
		await _ui.key(panic)
		var line_before: int = story._last_advance_msec
		var segment_before: int = story._segment
		# Feed actual touch events from the viewport without relying on an emulated click.
		var touch := InputEventScreenTouch.new()
		touch.position = Vector2(900, 500)
		touch.pressed = true
		root.push_input(touch, true)
		await process_frame
		check(app.get_node_or_null("PanicCover") == null, "Touch dismisses Panic without mouse emulation")
		touch.pressed = false
		root.push_input(touch, true)
		await process_frame
		check(story._last_advance_msec == line_before and story._segment == segment_before,
			"The dismissing touch does not advance the hidden story")
		if app.get_node_or_null("PanicCover") != null:
			await _ui.press(Vector2(900, 500)) # allow the other system command checks to continue

	# Display switch (21): the setting follows
	var switch := _key_of(story, 21)
	if switch != 0:
		var mode := int(settings.value("window_mode"))
		await _ui.key(switch)
		check(int(settings.value("window_mode")) != mode, "Switch Display Mode changes CONFIG's display mode")
		await _ui.key(switch)
		check(int(settings.value("window_mode")) == mode, "...and back")
	_finished = true
	settings.reset(keys)
	app.queue_free()
	await _ui.frames(2)
