extends SceneTree
## The opaque LOAD overlay should not draw the title below it. Requires a rendered installed game.
const Main := preload("res://app/main.tscn")
const Settings := preload("res://config/settings.gd")
const Saves := preload("res://story/story_saves.gd")
const Notice := preload("res://presentation/system_notice.gd")
const SystemBar := preload("res://presentation/pc_system_bar.gd")
const TITLE := "res://title/title_screen.tscn"
const BOOT := "res://boot/boot_screen.tscn"
var _failures := 0
var _app: Control

func _initialize() -> void:
	_run.call_deferred()

func check(condition: bool, reason: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: ", reason)

func _wait(test: Callable, timeout := 5000) -> bool:
	var until := Time.get_ticks_msec() + timeout
	while not test.call() and Time.get_ticks_msec() < until:
		await process_frame
	return test.call()

func _is_screen(path: String) -> bool:
	return _app._screen != null and _app._screen.scene_file_path == path

func _frame() -> PackedByteArray:
	await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image().get_data()

func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/manifest.json"):
		printerr("A live renderer and disposable installed profile are required")
		quit(2)
		return
	Settings.new().set_values({"ui_language": "jp", "menu_animation_speed": 50, "tooltips": 191, "confirm_reset": 233, "confirm_exit": 243})
	_app = Main.instantiate()
	_app._saves = Saves.new("user://test-load-occlusion")
	root.add_child(_app)
	if not await _wait(_is_screen.bind(BOOT), 15000):
		check(false, "Boot screen must open")
		quit(1)
		return
	_app._screen._leave()
	if not await _wait(_is_screen.bind(TITLE), 10000):
		check(false, "The live title must open")
		quit(1)
		return
	root.warp_mouse(Vector2.ZERO)
	var title: Control = _app._screen
	var movie: Control = title.get_node("Video")
	check(await _wait(movie.has_frame), "The original title video decoded a frame")
	if movie.get_child_count() == 0:
		quit(1)
		return
	var player := movie.get_child(0)
	var then := int(player.call("get_time"))
	_app._open_save_menu(false)
	var menu: Control = _app._save_menu
	check(menu != null and not title.visible and not title.is_processing_input(),
		"Opaque LOAD hides title drawing and keeps its input disabled")
	if menu == null:
		quit(1)
		return
	var sizes := menu.size / Vector2(1920, 1080)
	check(is_equal_approx(menu._footer_bar.position.y, 37.0 * sizes.y)
		and menu._footer_bar.modulate.a == 0.0,
		"fresh LOAD starts the transparent footer 37 px below home")
	menu._process(1.0 / 60.0)
	check(is_equal_approx(menu._footer_bar.position.y, 29.0 * sizes.y)
		and is_equal_approx(menu._footer_bar.modulate.a, 32.0 / 255.0),
		"LOAD moves and fades the footer on its separate native clocks")
	check(is_equal_approx(SystemBar.opacity_at(4.0, 8, false, menu._footer_bar.modulate.a), 16.0 / 255.0),
		"an interrupted entry fades from the current level, not full opacity")
	menu._opening_ticks = 4.0
	check(menu._card_open_progress(0) == 48.0 / 256.0
		and menu._card_open_progress(2) == 32.0 / 256.0
		and menu._card_open_progress(3) == 16.0 / 256.0
		and menu._card_open_progress(4) == 0.0, "the native entrance staggers individual cards at tick four")
	menu._opening_ticks = 17.0
	check(menu._card_open_progress(0) == 1.0 and menu._card_open_progress(11) == 96.0 / 256.0,
		"the last card is still easing in when the first reaches full opacity")
	menu._opening_ticks = 0.0
	var settled := func() -> bool: return float(menu.get("_grid_entry")) >= 1.0 and float(menu.get("_background_entry")) >= 1.0
	check(await _wait(settled), "LOAD entry animation settles")
	var first_rect: Rect2 = menu._grid_rect(0)
	menu._select_page(1)
	check(menu._grid_entry == 1.0 and menu._card_open_progress(11) == 1.0 and menu._grid_rect(0) == first_rect,
		"the next page stays opaque and fixed after the initial entry")
	menu._select_page(0)
	menu._pointer = menu._button_rect(menu._footer, menu._rows[69], SystemBar.ORIGIN).get_center()
	check(await _wait(func() -> bool: return menu._help.visible), "LOAD can show a footer tooltip")
	menu.confirm_action(13, "confirm_exit", 243, func() -> void: pass)
	await process_frame
	check(menu.confirmation_visible() and not menu._help.visible, "LOAD confirmation hides the footer tooltip")
	await _wait(menu._confirmation.is_ready_for_input)
	menu.cancel_confirmation()
	await _wait(func() -> bool: return not menu.confirmation_visible())
	menu._pointer = Vector2(-1, -1)
	# The footer children own their hover fade. Compare only once they and the tooltip are idle.
	check(await _wait(func() -> bool:
		return not menu._help.visible and menu._footer_buttons.all(
			func(button: BaseButton) -> bool: return float(button.get("highlight_opacity")) == 0.0)),
		"footer and tooltip finish their interaction before the pixel comparison")
	var clock_continues := func() -> bool:
		return bool(player.call("is_playing")) and int(player.call("get_time")) > then
	check(await _wait(clock_continues, 2000),
		"The same live movie and audio clock continued while covered")
	menu.set_process(false)
	var title_was_visible := title.visible
	title.hide()
	var covered := await _frame()
	title.show()
	var drawing_behind := await _frame()
	check(covered == drawing_behind, "An opaque LOAD frame is byte-identical with or without the title drawn behind it")
	title.visible = title_was_visible
	menu._close()
	check(title.visible and not title.is_processing_input(),
		"The title is already visible when the fade starts, but input remains in the menu")
	var back: Tween = menu._fade
	back.pause()
	back.custom_step(4.0 / 60.0)
	check(menu.visible and menu.modulate.a == 1.0
		and is_equal_approx(menu._footer_bar.position.y, 26.0 * sizes.y)
		and is_equal_approx(menu._footer_bar.modulate.a, 128.0 / 255.0)
		and is_equal_approx(menu._wallpaper_opacity(), 128.0 / 255.0),
		"Back closes the native footer independently of the wallpaper fade")
	back.play()
	check(await _wait(func() -> bool: return _app._save_menu == null), "The menu finishes its original fade")
	check(_app._screen == title and title.visible and title.is_processing_input(),
		"Closing returns input to the same visible title")
	_app._open_save_menu(false)
	check(_app._save_menu == menu and not title.visible, "Reopening the cached LOAD culls the title again")
	_app._close_save_menu()
	check(title.visible and title.is_processing_input(), "A direct close also restores the title")
	_app._config(true)
	var config: Control = _app._screen
	var footer: Array[Control] = config._footer_controls()
	var homes: Array[Vector2] = config._footer_home
	check(footer[0].position == homes[0] + Vector2(0, 37) and footer[0].modulate.a == 0.0,
		"fresh CONFIG starts its footer at tick zero")
	var tabs := config.get_node("Tabs") as Control
	check(tabs.position.x == -45 and tabs.modulate.a == 0.0, "side tabs animate opacity independently of position")
	config._set_entry_motion(1.0, 8, footer, homes)
	check(footer[0].position == homes[0] + Vector2(0, 29) and tabs.position.x == 0
		and is_equal_approx(tabs.modulate.a, 32.0 / 255.0),
		"first native tick takes tabs home while the footer continues")
	for elapsed: int in range(2, 9):
		config._set_entry_motion(float(elapsed), 8, footer, homes)
		check(footer[0].position.y == homes[0].y + [37, 29, 22, 16, 11, 7, 4, 2, 0][elapsed],
			"CONFIG footer follows the native stair at tick %d" % elapsed)
	await _wait(func() -> bool: return not config.is_processing())
	var reset := config.get_node("Tabs/Row116") as BaseButton
	var motion := InputEventMouseMotion.new()
	motion.position = reset.get_global_rect().get_center()
	root.push_input(motion, true)
	var help := config.get_node("%Help") as Label
	check(await _wait(func() -> bool: return help.visible), "CONFIG shows the Reset button's tooltip")
	reset.pressed.emit()
	var confirmation := config.get_node("%Confirmation") as Control
	check(confirmation.visible and not help.visible, "the Reset confirmation hides the underlying tooltip")
	await _wait(confirmation.is_ready_for_input)
	confirmation.answer(false)
	await _wait(func() -> bool: return not confirmation.visible)
	var ui_voice := config.get_node("%EntryVoice") as AudioStreamPlayer
	var greeting := AudioStreamOggVorbis.load_from_file("user://game/system/02073.ogg")
	var load_voice := AudioStreamOggVorbis.load_from_file("user://game/system/02072.ogg")
	_app._settings.set_value("system_voice_enabled", 545)
	ui_voice.stream = greeting
	ui_voice.play()
	(config.get_node("Load") as BaseButton).pressed.emit()
	check(config.visible and bool(menu.get("_show_underlay")), "LOAD over CONFIG preserves the intended underlay")
	check(ui_voice.playing and ui_voice.bus == &"SystemVoice" and ui_voice.stream != null
		and is_equal_approx(ui_voice.stream.get_length(), load_voice.get_length()),
		"CONFIG LOAD replaces the greeting on the same SystemVoice player")
	_app._close_save_menu()
	_app._settings.set_value("system_voice_enabled", 546)
	(config.get_node("Load") as BaseButton).pressed.emit()
	check(_app._save_menu != null and not ui_voice.playing,
		"LOAD still opens silently when System Voice is switched off")
	_app._close_save_menu()
	_app._settings.set_value("system_voice_enabled", 545)
	config._back()
	var footer_leaving := func() -> bool:
		return config.is_inside_tree() and footer[0].position.y > homes[0].y \
			and footer[0].modulate.a < 1.0 and config.modulate.a == 1.0
	check(await _wait(footer_leaving, 500), "standalone CONFIG Back slides and fades its own footer, not the root")
	check(await _wait(_is_screen.bind(TITLE)), "closing CONFIG returns to the title")
	_app._config(false)
	var reopened_config_body := _app._screen.get_node("%Backdrop") as Control
	check(reopened_config_body.modulate.a == 1.0 and _app._screen.get_node("Tabs").modulate.a == 1.0,
		"cached CONFIG restores its body and tabs after the prior closing fade")
	_app._close_config()
	_app._open_save_menu(false)
	menu = _app._save_menu
	await _wait(func() -> bool: return menu._grid_entry == 1.0)
	var load_wallpaper: Texture2D = menu._background[0]
	menu._click(menu._button_rect(menu._footer, menu._rows[67], SystemBar.ORIGIN).get_center(), MOUSE_BUTTON_LEFT)
	var immediate: bool = _app._save_menu == null and _app._screen.name == "ConfigScreen"
	check(immediate, "title LOAD switches to CONFIG in the same input callback")
	if not immediate:
		await _wait(func() -> bool: return _app._save_menu == null and _app._screen.name == "ConfigScreen")
	if _app._screen.name == "ConfigScreen":
		config = _app._screen
		var inherited_footer: Array[Control] = config._footer_controls()
		check(inherited_footer[0].position == config._footer_home[0] and inherited_footer[0].modulate.a == 1.0,
			"the already visible footer stays at home on the LOAD to CONFIG handoff")
		check(config.get_node("Tabs").position.x == -45,
			"the new CONFIG tabs enter even though the footer is shared")
		var old := config.get_node_or_null("PreviousWallpaper") as TextureRect
		var next := config.get_node("%Backdrop") as TextureRect
		check(old != null and old.texture == load_wallpaper and old.modulate.a == 1.0 and next.modulate.a == 0.0,
			"LOAD's previous wallpaper is what shows on the first CONFIG frame")
		if old != null:
			config._set_bar_opening(4.9, config._body_controls(), 8)
			check(is_equal_approx(old.modulate.a, 128.0 / 255.0)
				and is_equal_approx(next.modulate.a, 128.0 / 255.0),
				"both original wallpaper images draw with their independent native weights")
			config._set_bar_opening(8.0, config._body_controls(), 8)
			check(not old.visible and old.texture == null and next.modulate.a == 1.0,
				"the prior wallpaper is released at the final transition tick")
		_app._close_config()
	var original: Variant = _app._settings.value("option_193", 193)
	for row: int in [194, 193]:
		_app._config(false)
		config = _app._screen
		config._open_tab(1) # WINDOW
		var option := config.get_node_or_null("Controls/Row%d" % row) as BaseButton
		check(option != null, "Window has system message option %d" % row)
		if option != null:
			option.pressed.emit()
		check(_app._settings.value("option_193") == row, "Window persists the system message selection")
		_app._notice().clear()
		var save_button := config.get_node("Save") as BaseButton
		check(not save_button.disabled, "unavailable CONFIG SAVE remains selectable like the native button")
		var save_point := save_button.get_global_rect().get_center()
		await process_frame
		_mouse(save_point, MOUSE_BUTTON_LEFT, false)
		_mouse(save_point, MOUSE_BUTTON_WHEEL_UP, true)
		check(_app._notice().message.is_empty(), "release alone or scrolling cannot trigger the CONFIG warning")
		_mouse(save_point, MOUSE_BUTTON_LEFT, true)
		_mouse(save_point, MOUSE_BUTTON_LEFT, false)
		var player_audio := config.get_node("UiSound") as AudioStreamPlayer
		check(player_audio != null and player_audio.stream != null
			and is_equal_approx(player_audio.stream.get_length(), 0.5), "an actual CONFIG SAVE click plays the failure sound")
		check(_app._save_menu == null and (not _app._notice().message.is_empty()) == (row == 193),
			"CONFIG does not open SAVE and the warning follows its WINDOW preference")
		_app._notice().clear()
		_app._close_config()
		_app._open_save_menu(false)
		menu = _app._save_menu
		var save: Vector2 = menu._button_rect(menu._footer, menu._rows[65], SystemBar.ORIGIN).get_center()
		var audio := menu.get_node_or_null("MenuSounds")
		var before := int(audio.played.get("fail", 0)) if audio != null else 0
		menu._click(save, MOUSE_BUTTON_LEFT)
		audio = menu.get_node_or_null("MenuSounds")
		check(audio != null and int(audio.played.get("fail", 0)) == before + 1,
			"A disabled SAVE always cues the original fail sound with WINDOW option %d" % row)
		check(audio != null and audio.bus == &"SystemSound" and audio.stream != null
			and is_equal_approx(audio.stream.get_length(), 0.5), "The original fail stream uses the CONFIG sound bus")
		check(not menu._save, "A title cannot switch to SAVE even with the system message hidden")
		check((not menu._status.message.is_empty()) == (row == 193), "The disabled SAVE notice follows WINDOW option %d" % row)
		_app._close_save_menu()
	_app._notice().clear()
	_app._open_save_menu(false)
	menu = _app._save_menu
	var move: Vector2 = menu._button_rect(menu._tabs, menu._rows[104], menu.TAB_ORIGIN).get_center()
	_app._saves.write(1, {"opening_scene": "aqu_01_01"})
	menu._click(move, MOUSE_BUTTON_LEFT)
	check(menu._status == _app._notice() and menu._status._persistent and not menu._status.message.is_empty(),
		"MOVE uses the same host with a persistent instruction")
	for tick in 210:
		menu._status._process(1.0 / 60.0)
	check(menu._status.visible and menu._status._ink() == Color8(0, 255, 255),
		"MOVE does not lose its cyan instruction after the regular hold")
	menu._activate_slot(1)
	check(menu._status.message == Notice.text_for("user://game", "jp", "MSG_SAVE_MOVE_DEST"),
		"choosing a source replaces the hint with the destination instruction")
	menu._click(move, MOUSE_BUTTON_LEFT)
	check(menu._status.message.is_empty() and menu._status.visible and menu._operation == -1,
		"toggling MOVE off starts the outgoing animation instead of leaving stale instructions")
	_app._close_save_menu()
	_app._settings.set_value("option_193", original)
	_app.queue_free()
	await process_frame
	print("LOAD occlusion: ", _failures, " failures")
	quit(int(_failures > 0))


func _mouse(point: Vector2, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)
