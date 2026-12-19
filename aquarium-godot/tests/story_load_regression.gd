extends SceneTree
## Real save restores must not bleed across script locales or run the new-game opening.
const Main := preload("res://app/main.tscn")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const Progress := preload("res://story/story_progress.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Stage := preload("res://story/story_stage.gd")
const TITLE := "res://title/title_screen.tscn"
const STORY := "res://story/story_screen.tscn"
const TARGET := "aqu_02_11:0111"
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var savedir := "user://load-regression-%d" % OS.get_process_id()
	var settings := Settings.new()
	settings.set_values({"ui_language": "jp", "option_189": 190, "option_205": 206,
		"option_207": 208, "option_209": 210, "option_211": 212, "option_193": 193, "autosave_at_events": 0})
	var app := Main.instantiate()
	app._saves = Saves.new(savedir)
	app._progress = Progress.new()
	root.add_child(app)
	if not _check(await _until(func() -> bool:
		if app._screen != null and app._screen.name == "BootScreen":
			app._screen._leave()
		return _title(app)), "boot to the real title"):
		_finish(app)
		return
	var jp := _snap("jp")
	var en := _snap("en")
	if not _check(not jp.is_empty() and not en.is_empty(), "both installed targets exist"):
		_finish(app)
		return
	app._start_story(jp)
	if not _check(await _until(_shown.bind(app, TARGET)), "Japanese save loads"):
		_finish(app)
		return
	var story: Control = app._screen
	_check(app._progress.is_read(TARGET, "jp") and not app._progress.is_read(TARGET, "en"),
		"the English-only line starts unread after the equal-numbered Japanese line")
	app._restore_story(en)
	_check(await _until(func() -> bool:
		return _shown(app, TARGET) and app._screen.snapshot().language == "en"), "in-story LOAD swaps to EN")
	_check(app._screen == story and app._progress.is_read(TARGET, "en"),
		"the same story marks the English-only continuation read")
	var legacy := {"version": 1, "scene": "usual_dream", "beat": "aqu_01_01:0001", "text_complete": true}
	var old := legacy.duplicate(true)
	app._restore_story(legacy)
	_check(await _until(_shown.bind(app, legacy.beat)), "the untagged save still resolves")
	_check(app._screen.snapshot().language == "jp" and app._settings.value("ui_language") == "jp" and legacy == old,
		"the untagged save uses the interface language without changing the saved data")

	_check(app._saves.write(1, en), "store a genuine English save")
	_check(app._saves.autosave(jp), "store an existing Auto1")
	app._title()
	if not _check(await _until(_title.bind(app)), "return to the title"):
		_finish(app)
		return
	var path := savedir.path_join("slots.dat")
	var original := FileAccess.get_file_as_bytes(path)
	app._settings.set_value("autosave_at_events", 1)
	app._continue_story()
	if not _check(app._save_menu != null and await _warm_first("en"), "CONTINUE opens LOAD with the prologue already warm"):
		_finish(app)
		return
	app._load_overlay_slot(app._saves.peek(1).snapshot, 1)
	_check(await _until(func() -> bool:
		return _shown(app, TARGET) and not app.has_node("LoadTransition")), "warm title LOAD reaches the requested beat")
	_check(app._notice().visible and app._notice().message == app._load_message(1),
		"manual LOAD delivers the JP notice after the transition, even for an English save")
	_check(app._notice().get_parent() == app and app._screen._info == app._notice(),
		"the common notice is not recreated under the loaded story")
	_check(FileAccess.get_file_as_bytes(path) == original and app._saves.stored(Saves.AUTO_FIRST).snapshot == jp,
		"the unplayed prologue cannot rotate Auto1 while loading")

	app._settings.set_value("option_189", 189)
	app._notice().clear()
	var latest: int = app._saves.newest_slot()
	app._first_screen()
	_check(await _until(func() -> bool: return app._notice().visible and app._notice().message == app._load_message(latest)),
		"successful cold Autoload uses the same animated notice and numbered slot")
	app._settings.set_value("option_189", 190)
	app._title()
	_check(await _until(_title.bind(app)), "return to the usable title before trying a bad save")
	var corrupt := en.duplicate(true)
	corrupt.version = Runner.SAVE_VERSION + 1
	_check(app._saves._commit(2, {"snapshot": corrupt, "saved_at": Time.get_unix_time_from_system()}), "seed a future save for the guard")
	_check(app._saves.peek(2).get("unresolved", false), "a future save is locked in the normal LOAD UI")
	var preserved := FileAccess.get_file_as_bytes(path)
	app._start_story(app._saves.stored(2).snapshot) # Exercise the final restore guard as well.
	_check(await _until(_title.bind(app), 2500), "a bad final restore returns to the title rather than starting a new prologue")
	_check(FileAccess.get_file_as_bytes(path) == preserved and app._saves.stored(2).snapshot == corrupt,
		"the unsupported save is left unchanged")
	_finish(app)


func _snap(language: String) -> Dictionary:
	var runner := Runner.new(language)
	var step := runner.start(TARGET.get_slice(":", 0))
	for _index in 200:
		if step.kind != "line":
			return {}
		if step.line.id == TARGET:
			return runner.snapshot(true)
		step = runner.advance()
	return {}


func _warm_first(language: String) -> bool:
	var step := Runner.new(language).start()
	if step.kind != "line":
		return false
	var visuals := Visuals.new()
	if not visuals.setup("user://game"):
		return false
	var pictures := Runner.pictures_of(Stage.new().state(), step.cues + step.line.after)
	var keys := []
	for picture: Dictionary in pictures:
		keys.append_array(visuals.request(picture))
	Visuals.cache().pin(keys)
	return await _until(func() -> bool:
		Visuals.cache().pump(5000)
		return pictures.all(func(picture: Dictionary) -> bool: return visuals.ready(picture)))


func _shown(app: Node, id: String) -> bool:
	return app._screen != null and app._screen.scene_file_path == STORY and not app._screen.waiting \
		and app._screen.snapshot().beat == id and not app._screen.current_text().is_empty()


func _title(app: Node) -> bool:
	return app._screen != null and app._screen.scene_file_path == TITLE and not app._screen.get_node("Buttons/Start").disabled


func _until(condition: Callable, budget := 12000) -> bool:
	var until := Time.get_ticks_msec() + budget
	while not condition.call() and Time.get_ticks_msec() < until:
		await process_frame
	return condition.call()


func _check(ok: bool, message: String) -> bool:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)
	return ok


func _finish(app: Node) -> void:
	app.queue_free()
	await process_frame
	await create_timer(0.25).timeout
	print("Load regressions: %d failures" % _failures)
	quit(int(_failures > 0))
