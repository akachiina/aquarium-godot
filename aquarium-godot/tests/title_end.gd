extends SceneTree
## Exercise the real title button, farewell image/voice and final process exit in a disposable profile.
## Run separately with -- --hide, --mute, --skip or --footer. A successful quit must follow END_READY.
const Main := preload("res://app/main.tscn")
const Saves := preload("res://story/story_saves.gd")
const Bar := preload("res://presentation/pc_system_bar.gd")
const Settings := preload("res://config/settings.gd")
var _start_ms := 0
var _ready_to_exit := false
var _failed := false
var _save_path := ""
var _saved_beat := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("user://game/manifest.json"):
		_fail("requires an installed game in a disposable profile")
		return
	var args := OS.get_cmdline_user_args()
	Settings.new().set_values({"ui_language":"jp" if "--jp" in args else "en", "menu_animation_speed":100,
		"option_256":100 if "--fast" in args else 50, "input_5_5":12, "autosave_at_events":0, "option_211":211, "exit_message":0 if "--hide" in args else 1,
		"system_voice_enabled":546 if "--mute" in args else 545, "confirm_exit":243})
	var app := Main.instantiate()
	if "--story" in args:
		_save_path = "user://test-exit-%d" % int(Time.get_unix_time_from_system()*1000000)
		app._saves = Saves.new(_save_path)
	root.add_child(app)
	app._title("bonus_return")
	var title: Control = app._screen
	var end: Control = title.get_node("Buttons/End")
	var timeout := Time.get_ticks_msec() + 12000
	while end.disabled and Time.get_ticks_msec() < timeout:
		await process_frame
	if end.disabled:
		_fail("real title never accepted input")
		return
	var music: AudioStreamPlayer
	var music_before := 0.0
	if "--story" in args:
		if not app._start_story({}, "aqu_01_01", "en"):
			_fail("installed story did not start")
			return
		var story: Control = app._screen
		var audio: Node = story.get_node("Audio")
		audio.set_music(0) # a real playing track; the opening starts with ambience, not BGM
		music = audio.get_node("Music")
		music_before = music.volume_linear
		if not music.playing:
			_fail("fixture needs live story audio before shutdown")
			return
		var key := InputEventKey.new()
		key.keycode = KEY_F6
		key.physical_keycode = KEY_NONE
		key.pressed = true
		root.push_input(key, true)
		var menu: Control = story.get_node("SaveMenu")
		await create_timer(0.6).timeout
		if not menu.visible:
			_fail("real LOAD shortcut did not open")
			return
		var point: Vector2 = menu._button_rect(menu._footer, menu._rows[69], Bar.ORIGIN).get_center()
		_click_at(menu.get_global_transform_with_canvas() * (point * menu.size / Vector2(1920,1080)))
		var confirm: Control = story.get_node("Confirmation")
		if not confirm.visible:
			_fail("the story footer did not ask Exit")
			return
		await create_timer(0.25).timeout
		_saved_beat = str(story.snapshot().beat)
		_click(confirm.get_node("Yes"))
		await confirm.answered
	elif "--footer" in args:
		_click(title.get_node("Buttons/Config"))
		while not app.has_node("ConfigScreen") and Time.get_ticks_msec() < timeout:
			await process_frame
		var config: Control = app.get_node_or_null("ConfigScreen")
		if not config:
			_fail("CONFIG did not open")
			return
		await create_timer(0.7).timeout
		_click(config.get_node("Exit"))
		var dialog: Control = config.get_node("%Confirmation")
		if not dialog.visible:
			_fail("footer EXIT must still ask the localized confirmation")
			return
		await create_timer(0.2).timeout
		_click(dialog.get_node("No"))
		await create_timer(0.2).timeout
		if dialog.visible or app.has_node("GameExit"):
			_fail("NO should leave CONFIG open")
			return
		_click(config.get_node("Exit"))
		await create_timer(0.2).timeout
		_click(dialog.get_node("Yes"))
		await dialog.answered
	else:
		_click(end)
	_start_ms = Time.get_ticks_msec()
	if "--hide" in args:
		_ready_to_exit = true
		print("END_READY hidden: application must exit without a farewell")
		await create_timer(0.5).timeout
		_fail("exit-message OFF did not close the application")
		return
	var exit: Control = app.get_node_or_null("GameExit")
	if not exit:
		_fail("END must reach the scripted farewell, not a generic popup or direct quit")
		return
	var art: TextureRect = exit.get_node("ExitMessage")
	var voice: AudioStreamPlayer = exit.get_node("ExitVoice")
	var expected := AudioStreamOggVorbis.load_from_file("user://game/voice/100301d.ogg")
	if art.texture == null or art.texture.get_size() != Vector2(437, 161) or art.position.x < 1900:
		_fail("original image starts just off the right edge")
		return
	if (voice.playing != ("--mute" not in args)) or voice.bus != &"SystemVoice" \
			or (voice.playing and not is_equal_approx(voice.stream.get_length(), expected.get_length())):
		_fail("farewell must use the original system voice unless disabled")
		return
	_advance()
	await create_timer(0.35).timeout
	if music != null and (not music.playing or music.stream_paused or music.volume_linear <= 0.0 or music.volume_linear >= music_before):
		_fail("outgoing BGM must still be running, fading its level instead of pausing")
		return
	if not (art.position.x > 1477 and art.position.x < 1900):
		_fail("farewell has to travel from the edge; early input cannot skip it")
		return
	if "--fast" in args and exit.color.a < 0.999:
		_fail("fast Screen speed must already be black while the card still moves")
		return
	await create_timer(1.0).timeout
	if music != null and music.playing:
		_fail("the original BGM must stop at the end of the fade")
		return
	if art.position != Vector2(1477, 913) or exit.color.a < 0.999:
		_fail("farewell must settle six pixels from the bottom right over black")
		return
	_ready_to_exit = true
	print("END_READY ", args, ": verified title/footer, artwork, voice, input and black")
	if "--skip" in args:
		_advance()
	await create_timer(0.6 if "--skip" in args else 3.0).timeout
	_fail("the application did not exit at the end of the authored wait")


func _advance() -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = KEY_ENTER
		e.physical_keycode = KEY_ENTER
		e.pressed = pressed
		root.push_input(e, true)


func _click(target: Control) -> void:
	_click_at(target.get_global_rect().get_center())


func _click_at(pos: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	root.push_input(motion, true)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		root.push_input(e, true)


func _fail(reason: String) -> void:
	_failed = true
	printerr("FAIL: " + reason)
	quit(1)


func _finalize() -> void:
	if not _save_path.is_empty() and _ready_to_exit and not _failed:
		var disk := Saves.new(_save_path)
		var entry := disk.stored(Saves.AUTO_FIRST)
		if not entry.has("snapshot") or str(entry.snapshot.beat) != _saved_beat or not disk.stored(Saves.AUTO_FIRST + 1).is_empty():
			printerr("FAIL: exit must write exactly one autosave of the accepted beat")
		else:
			print("END_SAVE: exactly one autosave of the accepted beat")
		disk.cards.finish()
	if not _ready_to_exit and not _failed:
		printerr("FAIL: game quit early, before the farewell could be verified")
	elif _ready_to_exit and not _failed:
		print("END_EXIT elapsed_ms=", Time.get_ticks_msec() - _start_ms)
