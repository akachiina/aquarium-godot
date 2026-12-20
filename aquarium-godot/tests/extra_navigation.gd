extends SceneTree
## Feed Godot’s mobile Back signal to the gallery using installed game assets.
const Extra := preload("res://extra/extra_screen.gd")
const Driver := preload("res://tests/ui_driver.gd")
const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
const Progress := preload("res://story/story_progress.gd")
const Saves := preload("res://story/story_saves.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	if not FileAccess.file_exists("user://game/system/slideshowbar.spm"):
		print("Extra navigation: skipped (no installed game)")
		quit()
		return
	root.size = Vector2i(1920, 1080)
	var app = (load("res://app/main.tscn") as PackedScene).instantiate()
	app._saves = Saves.new("user://bonus-back-test-%d" % OS.get_process_id())
	app._progress = Progress.new()
	app._progress.apply({"kind": "cg", "index": 86, "value": 1})
	root.add_child(app)
	app._settings.set_value("input_7_4", 25)
	app._settings.set_value("disable_touch_gestures", false)
	var ui := Driver.new(self)
	await ui.seconds(1.0)
	app._title()
	await ui.seconds(2.0)
	var title = app._screen
	check(not quit_on_go_back, "Back must not terminate the process at title")
	root.go_back_requested.emit()
	await ui.frames(2)
	check(app._screen == title, "Title does not close on Back")
	var bonus = title._buttons_by_order.filter(func(b: BaseButton) -> bool: return b.action == "BONUS")
	check(bonus.size() == 1, "The normal title offers BONUS")
	if not bonus.is_empty():
		await ui.press(bonus[0].get_global_rect().get_center())
		var changing := false
		var timeout := Time.get_ticks_msec() + 3000
		while app._screen == title and Time.get_ticks_msec() < timeout:
			var alpha: float = title.get_node("%Curtain").modulate.a
			changing = changing or (alpha > 0.05 and alpha < 0.95 and bonus[0].disabled)
			await process_frame
		check(changing, "Bank 4 darkens the still-visible title and gates input before entering BONUS")
	var extra = app._screen
	if not extra is Extra:
		check(false, "A real BONUS click opened EXTRA MENU")
	else:
		var entry_mid := false
		var measured := DisplayServer.get_name() != "headless"
		var entry_sample := Vector2(1110, 90)
		var lit := 0.0
		var deadline_entry := Time.get_ticks_msec() + 15000
		while extra._entry_ticks > 0 and Time.get_ticks_msec() < deadline_entry:
			if measured:
				await RenderingServer.frame_post_draw
				var value := _pixel(entry_sample).r
				entry_mid = entry_mid or (value > 0.08 and value < 0.85)
				lit = maxf(lit, value)
			await process_frame
		check(extra._entry_ticks == 0 and (not measured or (entry_mid and lit > 0.6)), "The gallery backdrop emerges from black before controls open")
		check(not quit_on_go_back, "Back is navigation, not process termination in BONUS")
		await ui.seconds(0.25) # The eight-tick thumbnail entrance follows the backdrop fade.
		# Keep the harness alive so it can check subsequent cases.
		quit_on_go_back = false
		await _tap(Vector2(100, 180))
		await ui.seconds(0.5)
		check(not extra.viewing().is_empty(), "A touchscreen tap on an unlocked tile opens it")
		root.go_back_requested.emit()
		await ui.seconds(0.5)
		check(app._screen == extra and extra.viewing().is_empty(), "Android Back in the viewer returns to the grid only")
		if FidelityTrace.enabled:
			FidelityTrace.context("bonus:tab-switches")
		await _tap(Vector2(1700, 60))
		check(extra.tab() == 1, "A touchscreen tap selects MUSIC MODE")
		_check_voice(app._menu_voice, "02075")
		var first_stream: AudioStream = app._menu_voice.stream
		await _tap(Vector2(1700, 60))
		check(app._menu_voice.stream == first_stream, "Reselecting MUSIC does not restart the voice")
		await _check_cards(extra, ui)
		await _tap(Vector2(1450, 60))
		_check_voice(app._menu_voice, "02074")
		if FidelityTrace.enabled:
			FidelityTrace.complete_context()
		await ui.seconds(0.4)
		await _tap(Vector2(100, 180))
		await ui.seconds(0.5)
		check(not extra.viewing().is_empty(), "Touch can reopen the CG")
		# Leave the second finger over an actual tab. Neither half may also be a primary click.
		await _press_and_tap(Vector2(100, 180), Vector2(1700, 60))
		await ui.seconds(0.5)
		check(app._screen == extra and extra.viewing().is_empty() and extra.tab() == 0,
			"The default Press and Tap backs out exactly one level without selecting the tab")
		app._settings.set_value("input_7_4", 0)
		await _press_and_tap(Vector2(100, 180), Vector2(1700, 60))
		await ui.seconds(0.5)
		check(app._screen == extra and extra.viewing().is_empty() and extra.tab() == 0,
			"Clearing right-click leaves the gesture inert, not a pair of single clicks")
		app._settings.set_value("input_7_4", 25)
		app._settings.set_value("disable_touch_gestures", true)
		await _press_and_tap(Vector2(100, 180), Vector2(1700, 60))
		await ui.seconds(0.5)
		check(app._screen == extra and extra.viewing().is_empty(), "Disabled gestures do not leave BONUS")
		app._settings.set_value("option_256", 0)
		var source := _pixel(Vector2(1110, 286)) if DisplayServer.get_name() != "headless" else Color.BLACK
		root.go_back_requested.emit()
		check(app._screen == extra, "Grid cancel keeps the departing image until its fade reaches black")
		var shaded := false
		var deadline := Time.get_ticks_msec() + 4000
		while app._screen == extra and Time.get_ticks_msec() < deadline:
			if DisplayServer.get_name() != "headless":
				var live := _pixel(Vector2(1110, 286))
				shaded = shaded or (live.r > 0.03 and live.r < source.r * 0.9)
			await process_frame
		check(shaded or DisplayServer.get_name() == "headless", "A rendered frame darkens before bank 5")
		check(app._screen.scene_file_path == "res://title/title_screen.tscn", "Android Back in the grid returns to title")
		check(not quit_on_go_back, "Leaving BONUS preserves the global Back navigation policy")
		check(app._saving_sound != null and app._saving_sound.played.get("cancel", 0) == 1,
			"The grid cancel cue belongs to a live player after the screen switch")
	app.queue_free()
	await process_frame
	print("Extra navigation: ", failures, " failures")
	quit(int(failures > 0))


func _check_voice(player: AudioStreamPlayer, clip: String) -> void:
	var expected := AudioStreamOggVorbis.load_from_file("user://game/system/%s.ogg" % clip)
	var actual := player.stream as AudioStreamOggVorbis if player else null
	check(expected != null and actual != null and player.bus == &"SystemVoice"
		and actual.packet_sequence.packet_data == expected.packet_sequence.packet_data,
		"Tab selected the original SystemVoice stream %s" % clip)


func _touch(finger: int, down: bool, point: Vector2) -> void:
	var event := InputEventScreenTouch.new()
	event.index = finger
	event.position = root.get_final_transform() * point
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await process_frame


func _tap(point: Vector2) -> void:
	await _touch(0, true, point)
	await _touch(0, false, point)
	await process_frame


func _press_and_tap(first: Vector2, second: Vector2) -> void:
	await _touch(0, true, first)
	await create_timer(0.42).timeout
	await _touch(1, true, second)
	await _touch(1, false, second)
	await _touch(0, false, first)
	await process_frame


func _check_cards(extra: Extra, ui: Driver) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await ui.seconds(0.4)
	await ui.move(Vector2(950, 6))
	extra.set_process(false)
	var area := Vector2(1110, 286)
	var still := _pixel(area)
	await ui.press(Vector2(1450, 60))
	# The published PC thumbnail counter is 8 ticks at the default menu speed.
	extra._process(4.0 / 60.0)
	await ui.frames(2)
	var old_half := _pixel(area)
	extra._process(4.0 / 60.0)
	await ui.frames(2)
	var empty := _pixel(area)
	extra._process(4.0 / 60.0)
	await ui.frames(2)
	var new_half := _pixel(area)
	extra._process(4.0 / 60.0)
	await ui.frames(2)
	var full := _pixel(area)
	print("EXTRA thumbnail RGB: ", [still, old_half, empty, new_half, full])
	check(still != full and empty == Color.WHITE
		and _near_rgb(still.lerp(empty, 0.5), old_half) and _near_rgb(empty.lerp(full, 0.5), new_half),
		"Both pages render intermediate thumbnail opacity, not an instant swap")
	extra.set_process(true)


func _pixel(point: Vector2) -> Color:
	RenderingServer.force_draw()
	var image := root.get_texture().get_image()
	return image.get_pixelv(Vector2i(point * Vector2(image.get_size()) / Vector2(1920, 1080)))

func _near_rgb(expected: Color, actual: Color) -> bool:
	return absf(expected.r - actual.r) < 0.01 and absf(expected.g - actual.g) < 0.01 \
		and absf(expected.b - actual.b) < 0.01
