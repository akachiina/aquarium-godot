extends SceneTree
## The original's cold title, mouse skip (bank 1), and BONUS return (bank 5).
const Main := preload("res://app/main.tscn")
const Title := preload("res://title/title_screen.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const TITLE := "res://title/title_screen.tscn"
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not FileAccess.file_exists("user://game/script/title.bin"):
		print("Title entrance: skipped (no installed game)")
		quit()
		return
	check(Title.startup_flash_level(-1.0) == 256 and Title.startup_flash_level(0.0) == 256,
		"bank 1 finishes the rising Flash immediately")
	check(Title.startup_flash_level(1.0) == 248 and Title.startup_flash_level(15.8) == 128
		and Title.startup_flash_level(29.0) == 9 and Title.startup_flash_level(30.0) == 0,
		"30-tick descending native level and integer truncation")
	check(Title.cold_lead_frames(0) == 60 and Title.cold_lead_frames(50) == 30
		and Title.cold_lead_frames(100) == 0, "cold curtain follows native CONFIG effect speed")
	var settings := Settings.new()
	settings.set_values({"system_voice_enabled": 545, "option_189": 190, "option_256": 50, "menu_animation_speed": 0})
	var app := Main.instantiate()
	app._saves = Saves.new("user://test-title-entrance")
	root.add_child(app)
	if not check(await _until(func() -> bool: return app._screen != null and app._screen.name == "BootScreen"), "App boots"):
		await _done(app)
		return
	var boot: Control = app._screen
	var publisher := boot.get_node("%PublisherVoice") as AudioStreamPlayer
	check(await _until(func() -> bool: return publisher.playing), "publisher played before the skip")
	var publisher_clip := publisher.stream
	boot._leave()
	check(boot._leaving and not boot._finished, "the scheduled darkening can still be skipped")
	_mouse(MOUSE_BUTTON_LEFT, true)
	_mouse(MOUSE_BUTTON_LEFT, false)
	if not check(app._screen.scene_file_path == TITLE, "mouse skip replaces the publisher immediately"):
		await _done(app)
		return
	var title: Control = app._screen
	var flash := title.get_node("%StartupFlash") as ColorRect
	check(title.entry_mode == "publisher_skip" and flash.visible and flash.modulate.a == 1.0,
		"publisher skip begins fully white")
	check(title.get_node("%Video").modulate.a == 0.0 and title.get_node("%Overlay").modulate.a == 0.0
		and title.get_node("%Logo").modulate.a == 0.0 and title.get_node("%Curtain").modulate.a == 0.0,
		"movie, fog and logo fade independently from zero; no dark curtain")
	var title_voice := title.get_node("%TitleVoice") as AudioStreamPlayer
	check(title_voice.stream == publisher_clip, "the old voice survives the screen handoff")
	if DisplayServer.get_name() != "headless":
		var visual_clock: Tween = title._entrance_tween
		visual_clock.pause()
		title._set_startup_flash(0.0)
		await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var view_size := frame.get_size()
		var white := 0
		for x: float in [0.2, 0.4, 0.6, 0.8]:
			for y: float in [0.2, 0.4, 0.6, 0.8]:
				var sample := frame.get_pixel(floori(view_size.x * x), floori(view_size.y * y))
				if minf(minf(sample.r, sample.g), sample.b) > 0.98:
					white += 1
		check(white >= 15, "X11 frame is white outside the software cursor (%d/16 samples)" % white)
		visual_clock.play()
	check(await _until(func() -> bool: return not title.get_node("Buttons/Start").disabled),
		"buttons become ready independently of minimum menu animation preference")
	check(title_voice.stream != publisher_clip, "the native title call replaces the publisher clip")
	check(await _until(func() -> bool: return not flash.visible), "white filter ends")
	check(title.get_node("%Video").modulate.a == 1.0 and title.get_node("%Logo").modulate.a == 1.0,
		"the title layers also reach their own opaque endpoint")
	app._first_screen(false)
	var cold: Control = app._screen
	check(cold.entry_mode == "cold" and cold.get_node("%Logo").modulate.a == 0.0,
		"cold bank 0 starts black, not with the white skip filter")
	check(not cold.get_node("%StartupFlash").visible and cold.get_node("Buttons/Start").disabled,
		"cold input is initially gated")
	_mouse(MOUSE_BUTTON_RIGHT, true)
	_mouse(MOUSE_BUTTON_RIGHT, false)
	check(app._screen != cold and app._screen.entry_mode == "publisher_skip",
		"right click can also skip the cold title entry before input registration")
	app._extra()
	check(app._screen.has_method("leave"), "BONUS opens normally")
	await _until(func() -> bool: return app._screen._entry_ticks == 0)
	app._screen.leave()
	if not check(await _until(func() -> bool: return app._screen.scene_file_path == TITLE),
			"the BONUS exit finishes on black before bank 5"):
		await _done(app)
		return
	var returned: Control = app._screen
	check(returned.entry_mode == "bonus_return" and not returned.get_node("%StartupFlash").visible,
		"bank 5 returns from BONUS without a white flash")
	check(not returned.get_node("Buttons/Start").disabled and returned.get_node("%Video").modulate.a == 0.0,
		"BONUS return registers settled buttons while its movie fades in")
	if check(app._start_story({}, "aqu_01_01", "jp"), "test setup reaches a regular story"):
		await _until(func() -> bool: return app._screen.settled())
		var story: Control = app._screen
		check(app._saves.write(1, story.snapshot(), story.card()), "a valid manual slot exists for the autoload check")
		app._settings.set_value("option_189", 189)
		story.story_ended.emit()
		if check(app._screen.name == "BootScreen", "a scripted ending runs the publisher again"):
			app._screen._skip()
			check(app._screen.scene_file_path == TITLE and app._screen.entry_mode == "publisher_skip",
				"ending returns to the title without running launch-time autoload")
		app._settings.set_value("option_189", 190)
	if check(app._start_story({}, "aqu_01_01", "jp"), "test setup reaches the manual title route"):
		app._settings.set_value("option_245", 246)
		app._return_to_title()
		check(app.has_node("TitleReturnCurtain"), "manual return starts the authored fade")
		if check(await _until(func() -> bool: return app._screen.name == "BootScreen"),
				"manual return reaches the publisher after the fade"):
			app._screen._skip()
			check(app._screen.scene_file_path == TITLE, "manual return goes to title after the publisher")
		if check(app._start_story({}, "aqu_01_01", "jp"), "test setup reaches maximum effect speed route"):
			app._settings.set_value("option_256", 100)
			app._return_to_title()
			check(not app.has_node("TitleReturnCurtain") and app._screen.name == "BootScreen",
				"maximum effect speed skips the black fade but still runs the publisher")
			app._settings.set_value("option_256", 50)
	await _done(app)


func _mouse(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = Vector2(640, 400)
	root.push_input(event, true)


func _until(condition: Callable) -> bool:
	var until := Time.get_ticks_msec() + 18000
	while not condition.call() and Time.get_ticks_msec() < until:
		await process_frame
	return condition.call()


func check(ok: bool, message: String) -> bool:
	if not ok:
		failures += 1
		push_error(message)
	return ok


func _done(app: Node) -> void:
	app.queue_free()
	await process_frame
	print("Title entrance: ", failures, " failures")
	quit(int(failures > 0))
