extends SceneTree
## Real gallery assets, viewport input and rendered intermediate frames; no external progress file.
const Extra := preload("res://extra/extra_screen.gd")
const Progress := preload("res://story/story_progress.gd")
const Settings := preload("res://config/settings.gd")
const Driver := preload("res://tests/ui_driver.gd")
var failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/config/button.dat"):
		print("Extra CG blend: skipped (needs a display and installed original assets)")
		quit()
		return
	root.size = Vector2i(1920, 1080)
	var ui := Driver.new(self)
	for lang: String in ["jp", "en"]:
		var progress := Progress.new()
		for id: int in [86, 88]:
			progress.apply({"kind": "cg", "index": id, "value": 1})
		var menu := Extra.new()
		var prefs := Settings.new("user://cg-blend-%s-%d.cfg" % [lang, OS.get_process_id()])
		if not menu.setup("user://game", lang, progress, prefs):
			push_error("Cannot load gallery")
			quit(1)
			return
		root.add_child(menu)
		await ui.move(Vector2(960, 540))
		await ui.seconds(0.5)
		menu.set_process(false)
		var grid := await _pixels(ui)
		menu.open_group(0)
		await ui.key(KEY_ENTER)
		_check(menu.viewing().index == 0, lang + ": cannot advance while opening")
		menu._process(6.0 / 60)
		var entering := await _pixels(ui)
		menu._process(6.0 / 60)
		var first := await _pixels(ui)
		_half(grid, entering, first, lang + " grid to CG")
		var selects: int = menu._ui.played.get("select", 0)
		await ui.key(KEY_ENTER)
		_check(menu._ui.played.get("select", 0) == selects + 1, lang + ": Accept plays Select")
		menu._process(6.0 / 60)
		var changing := await _pixels(ui)
		menu._process(6.0 / 60)
		var second := await _pixels(ui)
		_half(first, changing, second, lang + " CG to CG")
		var sounds: Dictionary = menu._ui.played.duplicate()
		await ui.wheel(Vector2(960, 540), true)
		_check(await _pixels(ui) == first and menu._ui.played == sounds, lang + ": wheel changes CG immediately and silently")
		await ui.key(KEY_RIGHT)
		_check(await _pixels(ui) == second and menu._ui.played == sounds, lang + ": directional input also skips the blend")
		menu._slideshow._slider.value = 32
		menu._tick_slideshow(31.0, false)
		_check(menu._ui.played == sounds and menu.viewing().is_empty(), lang + ": timer returns silently")
		menu._advance_view(12.0)
		menu.open_group(0)
		menu._advance_view(12.0)
		await ui.key(KEY_RIGHT)
		prefs.set_value("option_256", 0)
		await ui.key(KEY_ESCAPE)
		menu._process(12.0 / 60)
		var leaving := await _pixels(ui)
		menu._process(12.0 / 60)
		_half(second, leaving, await _pixels(ui), lang + " CG to grid at slow effects speed")
		menu.queue_free()
		await process_frame
	print("Extra CG blend: %d failures" % failed)
	quit(int(failed > 0))


func _pixels(ui: Driver) -> PackedColorArray:
	await ui.frames(2)
	var image := root.get_texture().get_image()
	var colors := PackedColorArray()
	for y in range(80, 1030, 90):
		for x in range(55, 1900, 95):
			colors.append(image.get_pixel(x, y))
	return colors


func _half(a: PackedColorArray, mid: PackedColorArray, b: PackedColorArray, label: String) -> void:
	var compared := 0
	var wrong := 0
	for i in a.size():
		for channel in 3:
			var left: float = a[i][channel]
			var right: float = b[i][channel]
			if absf(right - left) < 0.15:
				continue
			compared += 1
			if absf(mid[i][channel] - (left + right) * 0.5) > 0.04:
				wrong += 1
	print(label, ": ", compared, " distinct channels; ", wrong, " incorrect midpoints")
	_check(compared > 10 and wrong <= compared / 20, label)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failed += 1
		push_error(label)
