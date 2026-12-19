extends SceneTree
## Run graphically in a disposable installed profile. Observe the final presented window, not VLC's clock.
const Main := preload("res://app/main.tscn")
const Title := "res://title/title_screen.tscn"
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _until(test: Callable, seconds := 15.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not test.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return test.call()

func _check(value: bool, label: String) -> bool:
	if not value:
		failures += 1
		printerr("FAIL: ", label)
	return value

func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/script/title.bin"):
		printerr("Requires a graphical display and installed original game")
		quit(2)
		return
	var app := Main.instantiate()
	root.add_child(app)
	if not await _until(func(): return app._screen != null and app._screen.name == "BootScreen"):
		printerr("Boot screen unavailable")
		quit(2)
		return
	app._screen._skip()
	for language: String in ["jp", "en"]:
		app._settings.set_value("ui_language", language)
		for cycle in 3:
			if not _check(await _until(func(): return app._screen.scene_file_path == Title and not app._screen.get_node("Buttons/Bonus").disabled), "Bonus available"):
				break
			app._screen.get_node("Buttons/Bonus").pressed.emit()
			if not _check(await _until(func(): return app._screen.has_method("leave") and app._screen._entry_ticks == 0), "BONUS entered"):
				break
			app._screen.leave()
			if not _check(await _until(func(): return app._screen.scene_file_path == Title), "BONUS returned"):
				break
			await _presented(app._screen, "%s BONUS %d" % [language, cycle + 1])
		var retained: Control = app._screen
		app._config(false)
		if not _check(app._screen != retained and app._config_parent == retained, language + ": CONFIG opened over title"):
			break
		app._close_config()
		_check(app._screen == retained, language + ": CONFIG retained original title")
		await _presented(app._screen, language + " CONFIG")
		app._continue_story()
		if not _check(is_instance_valid(app._save_menu) and not retained.visible, language + ": LOAD obscured title"):
			break
		app._close_save_menu()
		_check(retained.visible and retained == app._screen, language + ": LOAD revealed same title")
		await _presented(app._screen, language + " LOAD")
		var scene := "aqu_01_01" if language == "jp" else "append"
		if _check(app._start_story({}, scene, language), language + ": narrative opened"):
			app._settings.set_value("option_245", 246)
			app._return_to_title()
			if _check(await _until(func(): return app._screen.name == "BootScreen"), language + ": publisher reached"):
				app._screen._skip()
				await _presented(app._screen, language + " " + scene)
	# Hide only the movie: the logo, hover pulse and vignette must not pass the same pixel oracle.
	var title: Control = app._screen
	if title.scene_file_path == Title:
		title.get_node("%Video").hide()
		_check(await _changes(1200) == 0, "negative control: live menu without movie is detected")
	app.queue_free()
	await process_frame
	print("Title movie returns: ", failures, " failures")
	quit(int(failures != 0))

func _presented(title: Control, label: String) -> void:
	var movie: Control = title.get_node("%Video")
	if not _check(await _until(func(): return movie.modulate.a == 1.0 and title.get_node("%Curtain").modulate.a == 0.0), label + ": reveal finished"):
		return
	# This part of the screen lies away from the logo, buttons and software cursor. A static vignette
	# changes no samples; successive sweeps of the movie must change many pixels for this to pass.
	var changed_frames := await _changes(7000)
	print(label, ": ", changed_frames, " changing frame intervals")
	_check(changed_frames >= 3, label + ": moving picture actually presented")

func _changes(observe_ms: int) -> int:
	var previous := PackedColorArray()
	var changed_frames := 0
	var deadline := Time.get_ticks_msec() + observe_ms
	while changed_frames < 3 and Time.get_ticks_msec() < deadline:
		await create_timer(0.15).timeout
		await RenderingServer.frame_post_draw
		var im := root.get_texture().get_image()
		var current := PackedColorArray()
		var changed := 0
		for y in 8:
			for x in 12:
				var c := im.get_pixel(int(im.get_width() * (0.33 + 0.025 * x)), int(im.get_height() * (0.32 + 0.045 * y)))
				if previous.size() == 96:
					var p := previous[current.size()]
					if maxf(absf(c.r - p.r), maxf(absf(c.g - p.g), absf(c.b - p.b))) > 0.02:
						changed += 1
				current.append(c)
		if changed >= 8:
			changed_frames += 1
		previous = current
	return changed_frames
