extends SceneTree
## Repeat the real title's start transitions at different CONFIG menu speeds.

const Title := preload("res://title/title_screen.tscn")
const TitleScript := preload("res://title/title_screen.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")

var _failures := 0


func _initialize() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	for sample: Array in [[0, 0.0], [1.9, 2.0/256], [30, 0.25], [60, 0.5], [90, 0.75], [119, 253.0/256], [120, 1.0]]:
		_check(TitleScript.exit_fade_opacity(sample[0]) == sample[1], "Native quantized fade at tick %s" % sample[0])
	for case: Array in [["Start", 0], ["Start", 50], ["Extra", 100]]:
		await _measure(case[0], case[1])
	Assets.release()
	await create_timer(0.25).timeout
	print("Title egress: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)


func _measure(action: String, menu_speed: int) -> void:
	var title := Title.instantiate()
	title.cleared = action == "Extra"
	var settings := Settings.new("user://title-egress-test.cfg")
	settings.set_values({"menu_animation_speed": menu_speed, "system_voice_enabled": 546})
	if not _check(title.setup(Assets.new("user://game"), settings), "Licensed title assets and VLC open"):
		title.free()
		return
	root.add_child(title)
	var button := title.get_node("Buttons/" + action) as BaseButton
	var curtain: ColorRect = title.get_node("%Curtain")
	if not _check(await _until(func() -> bool: return not button.disabled), "The real title accepts after entry"):
		title.free()
		return
	var bright := 0
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		bright = _logo_level()
	var continued := [false]
	title.continue_requested.connect(func() -> void: continued[0] = true)
	title.get_node("Buttons/Continue").pressed.emit()
	_check(continued[0] and not title._leaving and curtain.modulate.a == 0.0,
		"CONTINUE does not run the START/EXTRA fade")
	var requested := [-1, false]
	title.opening_requested.connect(func(extra: bool, _mouse: bool) -> void:
		requested[0] = Time.get_ticks_msec()
		requested[1] = extra)
	var start := Time.get_ticks_msec()
	button.pressed.emit()
	_check(await _until(func() -> bool: return curtain.modulate.a >= 0.45), "The title darkens")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var light := _logo_level()
		var expected := float(bright) * (1.0 - curtain.modulate.a)
		_check(bright >= 210 and absf(light - expected) < 18,
			"Real logo dims with the composite: %d, expected %.1f" % [light, expected])
		_check(requested[0] < 0, "The scenario has not begun halfway through the fade")
	if not _check(await _until(func() -> bool: return title._opening_hold != null), "Title eventually enters the black hold"):
		title.free()
		return
	var black_at := Time.get_ticks_msec()
	var duration := black_at - start
	print("%s MENU=%d fade -> black: %dms" % [action, menu_speed, duration])
	_check(duration >= 1850 and duration <= 2350, "A script fade takes 120 ticks at every menu speed")
	_check(is_equal_approx(curtain.modulate.a * 256.0, roundf(curtain.modulate.a * 256.0)),
		"The rendered curtain addresses native 8-bit opacity")
	_check(curtain.modulate.a == 1.0 and requested[0] < 0, "The frame is black before the scripted wait")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		_check(_logo_level() <= 1, "No title art remains when the fully black hold starts")
	if _check(await _until(func() -> bool: return requested[0] >= 0), "One opening follows the separate hold"):
		var hold := int(requested[0]) - black_at
		print("%s MENU=%d next hold: %dms" % [action, menu_speed, hold])
		_check(hold >= 900 and hold <= 1250 and absf(duration - hold * 2.0) < 250.0,
			"The fade and black hold preserve the script's 120:60 ratio")
		_check(requested[1] == (action == "Extra"), "The egress retains the intended story entry")
	title.free()
	await process_frame


func _logo_level() -> int:
	var image := root.get_texture().get_image()
	var brightness: Array[int] = []
	for y in range(30, 164, 4):
		for x in range(965, 1232, 4):
			var pixel := image.get_pixel(x * image.get_width() / 1280, y * image.get_height() / 720)
			brightness.append(maxi(maxi(pixel.r8, pixel.g8), pixel.b8))
	brightness.sort()
	return brightness[int(brightness.size() * 0.95)]


func _until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 13000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return condition.call()


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		push_error(message)
	return condition
