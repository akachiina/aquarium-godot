extends SceneTree
## Requires the original game installed in a disposable profile.
const Assignments := preload("res://config/assignment_panel.gd")
const Main := preload("res://app/main.tscn")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const SystemBar := preload("res://presentation/pc_system_bar.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("user://game/manifest.json"):
		printerr("An installed game is required")
		quit(2)
		return
	Settings.new().set_values({"ui_language": "en", "system_voice_enabled": 545,
		"autosave_at_events": 0, "menu_animation_speed": 100, "input_5_4": 11, "input_5_5": 12})
	var app := Main.instantiate()
	app._saves = Saves.new("user://test-save-menu-voice")
	root.add_child(app)
	var until := Time.get_ticks_msec() + 15000
	while (app._screen == null or app._screen.name != "BootScreen") and Time.get_ticks_msec() < until:
		await process_frame
	if app._screen == null or app._screen.name != "BootScreen" or not app._start_story({}, "aqu_01_01", "en"):
		printerr("The real story must start")
		quit(2)
		return
	var story: Control = app._screen
	var menu: Control = story.get_node("SaveMenu")
	var save := AudioStreamOggVorbis.load_from_file("user://game/system/02071.ogg")
	var load := AudioStreamOggVorbis.load_from_file("user://game/system/02072.ogg")
	_key(KEY_F5)
	var player := app.get_node_or_null("MenuVoice") as AudioStreamPlayer
	_check(menu.visible and _playing(player, save) and _selects(app) == 0, "SAVE shortcut speaks without selection SE")
	menu.hide()
	story._on_control_pressed(12)
	_check(menu.visible and _playing(player, load) and _selects(app) == 1, "story panel LOAD replaces SAVE and plays Select")
	_footer(menu, 0)
	_check(menu._save and _playing(player, save) and _selects(app) == 2, "footer SAVE switches mode and speaks")
	var selects := _selects(app)
	_footer(menu, 0)
	_check(_selects(app) == selects, "clicking the already active footer mode is silent")
	# The footer can change modes after it settles, without waiting for every card to enter.
	menu._entry = 1.0
	_key(KEY_F6)
	_check(not menu._save and _playing(player, load) and _selects(app) == selects,
		"F6 switches from SAVE to LOAD without selection SE")
	_key(KEY_F6)
	_check(menu._closing and _selects(app) == selects, "repeat LOAD closes silently")
	menu.hide()
	story._on_backlog_system(1)
	_check(menu.visible and _playing(player, load) and _selects(app) == 3, "Backlog LOAD uses the same SystemVoice owner")
	menu.hide()
	app._config(true)
	var config: Control = app._screen
	var entry := config.get_node("%EntryVoice") as AudioStreamPlayer
	_check(player != null and not player.playing and entry.playing, "CONFIG cuts previous menu voice before greeting")
	app._open_save_menu(true, true)
	var detached: Control = app._save_menu
	_check(detached != null and _playing(entry, save), "CONFIG SAVE replaces the greeting")
	if detached != null:
		_footer(detached, 1)
		_check(_playing(entry, load) and not _is_playing(player), "detached LOAD replaces CONFIG SAVE without overlap")
		app._close_save_menu()
	app._close_config()
	app._settings.set_value("system_voice_enabled", 546)
	story._on_control_pressed(11)
	_check(menu.visible and not _is_playing(player) and _selects(app) == 4, "voice off leaves Select and menu enabled")
	await _config_handoff(app, story, menu)
	await _shortcut_contexts(app, story, menu, player, save, load)
	app.queue_free()
	await process_frame
	print("SAVE/LOAD menu voice: %d failures" % _failures)
	quit(1 if _failures else 0)


func _config_handoff(app: Control, story: Control, menu: Control) -> void:
	_key(KEY_F5)
	if not await _until(func() -> bool: return not menu.visible and not story.waiting):
		_check(false, "The starting SAVE menu can close")
		return
	for code: Key in [KEY_F5, KEY_F6]:
		_key(code)
		if not await _until(func() -> bool: return menu.visible and menu._background_entry >= 1.0):
			_check(false, "SAVE or LOAD reached its live footer")
			continue
		var wallpaper: Texture2D = menu.wallpaper()
		var point: Vector2 = menu._button_rect(menu._footer, menu._rows[67], SystemBar.ORIGIN).get_center()
		_mouse(menu.get_global_transform_with_canvas() * (point * menu.size / Vector2(1920, 1080)))
		var immediate: bool = app._screen != story and not menu.visible
		_check(immediate, "CONFIG takes over the visible footer in the same input callback")
		if not immediate and not await _until(func() -> bool: return app._screen != story):
			continue
		var config: Control = app._screen
		_check(config.get_node("%GameSample").get("_bgm_track") == maxi(0, story.config_sample_track()),
			"CONFIG samples the current authored BGM, or native row zero when no music is set")
		var outgoing := config.get_node_or_null("PreviousWallpaper") as TextureRect
		_check(outgoing != null and outgoing.texture == wallpaper and config.get_node("Config").modulate.a == 1.0,
			"CONFIG inherits the original menu wallpaper and fully visible footer")
		await _until(func() -> bool: return is_zero_approx(float(config.get_node("%Backdrop").modulate.a) - 1.0))
		_mouse(config.get_node("%Back").get_global_rect().get_center())
		if not await _until(func() -> bool: return app._screen == story and story.is_processing_input()):
			_check(false, "The actual CONFIG Back button returns to the story")
			continue
		_check(not menu.visible and not story.covered(), "CONFIG Back does not leave an invisible menu taking input")
		var beat: String = story.snapshot().beat
		for i in range(12):
			_mouse(story.get_global_transform_with_canvas() * (story.size * 0.5))
			await create_timer(0.04).timeout
			if story.snapshot().beat != beat:
				break
		_check(story.snapshot().beat != beat, "A real story click advances after leaving CONFIG")
		if menu.visible:
			menu.hide() # Continue both RED cases without leaving a phantom menu in the fixture.


func _mouse(point: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)


func _shortcut_contexts(app: Control, story: Control, menu: Control, player: AudioStreamPlayer,
		save: AudioStream, load: AudioStream) -> void:
	var save_key := "input_5_%d" % Assignments.KEYBOARD_KEYS.find(KEY_Q)
	var load_key := "input_5_%d" % Assignments.KEYBOARD_KEYS.find(KEY_W)
	app._settings.set_values({"system_voice_enabled": 545, save_key: 11, load_key: 12, "input_8_2": 12,
		"input_5_4": 0, "input_5_5": 0, "confirm_exit": 243})
	menu.hide()
	var selects := _selects(app)
	_key(KEY_F5)
	_check(not menu.visible, "clearing the F5 assignment really unbinds the shortcut")
	_key(KEY_A, false, KEY_Q)
	_check(menu.visible and menu._save and _playing(player, save), "physical remapped key opens SAVE in the story")
	var prior := player.stream
	_key(KEY_A, false, KEY_W)
	_check(menu._save and player.stream == prior, "opposite shortcut waits for the entering footer")
	_key(KEY_A, false, KEY_Q)
	_check(menu._closing and player.stream == prior, "same-mode shortcut backs out during entrance without replay")
	await _until(func() -> bool: return not menu.visible)

	var backlog := story.get_node("Backlog")
	if not await _until(func() -> bool: return not story._runner.lines.is_empty()):
		_check(false, "the story produced a real backlog row")
		return
	story._open_backlog()
	if not await _until(backlog.is_ready_for_input):
		_check(false, "Backlog reaches its open input state")
		return
	_key(KEY_A, true, KEY_W)
	_check(backlog.visible and not menu.visible, "a held shortcut does not leave the Backlog")
	_pad(JOY_BUTTON_X)
	_check(not backlog.visible and menu.visible and not menu._save and _playing(player, load),
		"remapped controller button leaves the Backlog for LOAD")
	if not menu.visible:
		return
	menu._entry = 1.0
	menu.confirm_action(13, "confirm_exit", 243, func() -> void: pass)
	prior = player.stream
	_key(KEY_A, false, KEY_Q)
	_key(KEY_A, false, KEY_W)
	_check(menu.confirmation_visible() and not menu._save and not menu._closing and prior == player.stream,
		"confirmation blocks both switch and same-mode Back")
	await _until(menu._confirmation.is_ready_for_input)
	menu.cancel_confirmation()
	await _until(func() -> bool: return not menu.confirmation_visible())
	_key(KEY_A, false, KEY_Q)
	_check(menu._save and _playing(player, save), "opposite remap switches after the confirmation closes")
	_key(KEY_A, false, KEY_Q)
	await _until(func() -> bool: return not menu.visible)

	app._config(true)
	var config: Control = app._screen
	var entry := config.get_node("%EntryVoice") as AudioStreamPlayer
	var config_se := config.get_node("%UiSound") as AudioStreamPlayer
	await _until(func() -> bool: return not config.is_processing())
	config._request_reset()
	var confirmation: Control = config.get_node("%Confirmation")
	prior = entry.stream
	_key(KEY_A, false, KEY_Q)
	_key(KEY_A, false, KEY_W)
	_check(confirmation.visible and app._save_menu == null and entry.stream == prior,
		"CONFIG confirmation blocks both shortcuts and doesn't change the voice")
	await _until(confirmation.is_ready_for_input)
	confirmation.answer(false)
	await _until(func() -> bool: return not confirmation.visible)
	config_se.stop()
	config_se.stream = null
	_key(KEY_A, false, KEY_Q)
	var standalone: Control = app._save_menu
	_check(standalone != null and _playing(entry, save) and config_se.stream == null,
		"CONFIG shortcut reuses its voice player without Select")
	if standalone != null:
		standalone._entry = 1.0
		_key(KEY_A, false, KEY_W)
		_check(not standalone._save and _playing(entry, load) and config_se.stream == null,
			"standalone LOAD shortcut replaces SAVE on the CONFIG player without Select")
		prior = entry.stream
		_key(KEY_A, false, KEY_W)
		_check(standalone._closing and entry.stream == prior, "standalone same-mode shortcut is silent Back")
		if not await _until(func() -> bool: return app._save_menu == null):
			_check(false, "standalone menu closes and returns input to CONFIG")
			return
	config._open_tab(5)
	config._assignments._capture_command(12)
	_key(KEY_A, false, KEY_Q)
	_check(app._save_menu == null and app._settings.value(save_key) == 12,
		"capturing a remapped key in CONFIG assigns it without opening a menu")
	_check(_selects(app) == selects, "none of the remapped story shortcuts emitted selection SE")

	app._settings.set_value(save_key, 11)
	app._close_config()
	app._title()
	app._config(true)
	config = app._screen
	await _until(func() -> bool: return not config.is_processing())
	_key(KEY_A, false, KEY_Q)
	_key(KEY_A, false, KEY_W)
	_check(app._save_menu == null, "title CONFIG does not accept the story SAVE/LOAD shortcuts")
	app._close_config()
	app._continue_story()
	standalone = app._save_menu
	_check(standalone != null, "title CONTINUE still opens LOAD")
	if standalone != null:
		standalone._entry = 1.0
		_key(KEY_A, false, KEY_Q)
		_key(KEY_A, false, KEY_W)
		_check(standalone.visible and not standalone._save and not standalone._closing,
			"title LOAD neither switches to SAVE nor treats LOAD shortcut as Back")


func _until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 6000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return condition.call()


func _pad(button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	root.push_input(event, true)


func _key(code: Key, echo := false, physical := KEY_NONE) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = physical
	event.pressed = true
	event.echo = echo
	root.push_input(event, true)


func _footer(menu: Control, index: int) -> void:
	menu._click(menu._button_rect(menu._footer, menu._rows[65 + index], SystemBar.ORIGIN).get_center(), MOUSE_BUTTON_LEFT)


func _selects(app: Control) -> int:
	var sounds: AudioStreamPlayer = app._saving_sound
	return int(sounds.get("played").get("select", 0)) if sounds != null else 0


func _playing(player: AudioStreamPlayer, cue: AudioStream) -> bool:
	return _is_playing(player) and player.bus == &"SystemVoice" and cue != null \
		and is_equal_approx(player.stream.get_length(), cue.get_length())


func _is_playing(player: AudioStreamPlayer) -> bool:
	return player != null and player.playing


func _check(condition: bool, message: String) -> void:
	if not condition:
		printerr("FAIL: ", message)
		_failures += 1
