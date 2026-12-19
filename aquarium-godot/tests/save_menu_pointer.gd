extends SceneTree
## Exercise the native touch stream and Godot's synthesized mouse events on each SAVE/LOAD route.
const Main := preload("res://app/main.tscn")
const Settings := preload("res://config/settings.gd")
const Saves := preload("res://story/story_saves.gd")
const SCREEN := Vector2(1920, 1080)
var failures := 0
var app: Control


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)


func until(condition: Callable, timeout := 15000) -> bool:
	var end := Time.get_ticks_msec() + timeout
	while not condition.call() and Time.get_ticks_msec() < end:
		await process_frame
	return condition.call()


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/manifest.json"):
		printerr("Requires X11 and a disposable installed profile")
		quit(2)
		return
	var language := OS.get_environment("AQUA_TEST_LANG")
	if language != "en":
		language = "jp"
	Settings.new().set_values({"ui_language": language, "tooltips": 192,
		"autosave_at_events": 0, "menu_animation_speed": 50})
	app = Main.instantiate()
	app._saves = Saves.new("user://pointer-" + str(OS.get_process_id()))
	root.add_child(app)
	if not await until(func() -> bool: return app._screen != null and app._screen.name == "BootScreen"):
		check(false, "Boot screen did not open")
	else:
		app._screen._leave()
		if await until(func() -> bool: return app._screen != null and app._screen.name == "TitleScreen"):
			app._open_save_menu(false)
			await exercise(app._save_menu, language + "/title/LOAD")
			app._close_save_menu()
		else:
			check(false, "Title did not open")
		if app._start_story({}, "aqu_01_01", language):
			for save: bool in [true, false]:
				app._screen._on_control_pressed(11 if save else 12)
				var menu: Control = app._screen.get_node("SaveMenu")
				await exercise(menu, language + ("/story/SAVE" if save else "/story/LOAD"))
				menu.hide()
				await interrupted_back(menu, save)
		else:
			check(false, "Playable story did not open")
	app.queue_free()
	await process_frame
	print("SAVE/LOAD pointer (%s): %d failures" % [language, failures])
	quit(int(failures != 0))


func center(menu: Control, index: int) -> Vector2:
	var b: Control = menu._tab_buttons[index]
	return b.get_global_transform_with_canvas() * (b.size * 0.5)


func motion(point: Vector2, device := 0) -> void:
	var event := InputEventMouseMotion.new()
	event.device = device
	event.position = point
	event.global_position = point
	root.push_input(event, true)


func touch(point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.pressed = pressed
	root.push_input(event, true)


func drag(point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = point
	root.push_input(event, true)


func interrupted_back(menu: Control, save: bool) -> void:
	menu.open(save)
	var scale_x := menu.size.x / SCREEN.x
	check(is_equal_approx(menu._tab_bar.position.x, -45 * scale_x)
		and menu._tab_bar.modulate.a == 0, "stock fresh tabs start at -45px, transparent")
	# Return before the very first frame rather than manually setting the motion fields.
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	root.push_input(cancel, true)
	if not menu._closing:
		check(false, "the embedded menu receives Back during its first frame")
		menu.hide()
		return
	menu._fade.pause()
	menu._fade.custom_step(1.0/60.0)
	check(is_zero_approx(menu._tab_bar.position.x), "stock interrupted tabs return to x=0 on first BACK tick")
	menu._fade.play()
	check(await until(func() -> bool: return not menu.visible), "BACK finishes without reopening")


func lit(button: Control) -> bool:
	return button._highlighted and button.highlight_opacity > 0.25


func exercise(menu: Control, route: String) -> void:
	if menu == null or not menu.visible or not await until(func() -> bool: return menu._grid_entry == 1.0):
		check(false, route + ": menu didn't appear")
		return
	menu._select_page(0)
	var b: Control = menu._tab_buttons[2]
	motion(center(menu, 2))
	check(await until(lit.bind(b), 1500), route + ": physical mouse illuminates third tab")
	motion(Vector2.ZERO)
	await until(func() -> bool: return b.highlight_opacity == 0.0, 1200)
	motion(center(menu, 2), InputEvent.DEVICE_ID_EMULATION)
	check(await until(lit.bind(b), 1500) and menu._page == 0, route + ": emulated motion highlights without activating")
	motion(Vector2.ZERO)
	await until(func() -> bool: return b.highlight_opacity == 0.0, 1200)
	touch(center(menu, 1), true)
	check(menu._page == 1, route + ": native press selects second page")
	drag(center(menu, 2))
	var highlighted := await until(lit.bind(b), 1500)
	check(highlighted and menu._page == 1, route + ": dragging highlights without activating another page")
	if highlighted:
		# Compare actual pixels from the same settled tab with and without its additive artwork.
		b.set_process(false)
		var bright := await crop(b)
		b._additive_highlight.hide()
		var unlit := await crop(b)
		b._additive_highlight.show()
		b.set_process(true)
		var warm_pixels := 0
		for i in range(0, bright.size(), 3):
			if bright[i + 1] > unlit[i + 1] and bright[i + 2] == unlit[i + 2]:
				warm_pixels += 1
		print("%s: %d pixels of additive tab feedback" % [route, warm_pixels])
		check(warm_pixels > 12, "%s: rendered yellow artwork (%d pixels)" % [route, warm_pixels])
	touch(center(menu, 2), false)
	check(menu._page == 1, route + ": lifting does not trigger a second tab")
	# Explicitly replay a device-generated mouse duplicate, as Godot does on touch devices.
	# A second press on the Move toggle would immediately cancel that operation.
	var op := center(menu, 13)
	touch(op, true)
	var emulated := InputEventMouseButton.new()
	emulated.device = InputEvent.DEVICE_ID_EMULATION
	emulated.button_index = MOUSE_BUTTON_LEFT
	emulated.pressed = true
	emulated.position = op
	emulated.global_position = op
	root.push_input(emulated, true)
	touch(op, false)
	check(menu._operation == 0, route + ": one contact toggles Move only once")
	menu._set_operation(-1)


func crop(button: Control) -> PackedByteArray:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var factor := Vector2(image.get_size()) / root.get_visible_rect().size
	var rect := button.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, button.size)
	var tile := image.get_region(Rect2i(rect.position * factor, rect.size * factor))
	tile.convert(Image.FORMAT_RGB8)
	return tile.get_data()
