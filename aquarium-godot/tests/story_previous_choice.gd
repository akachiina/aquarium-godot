extends SceneTree
## Exercise the main screen across the language chooser, save and repeated Previous.
const Main := preload("res://app/main.tscn")
const Saves := preload("res://story/story_saves.gd")
const Back := preload("res://story/story_back_history.gd")
const Info := preload("res://presentation/system_notice.gd")
const Runner := preload("res://story/story_runner.gd")
const Settings := preload("res://config/settings.gd")
const Story := "res://story/story_screen.tscn"
const START := "aqu_01_01"
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_check(Back.from_save({}) == null, "legacy saves keep their former navigation")
	_check(Back.from_save({Back.SAVE_KEY: [{"kind": "entry", "scene": "../outside", "language": "en"}]}) == null,
		"do not trust an entry outside the supported opening scripts")
	var plate := Info._over(Color8(0, 0, 32), 0.5)
	_check(is_equal_approx(plate.a, 0.5) and is_equal_approx(plate.b * plate.a, 32.0 / 255.0),
		"the notice mixes with story artwork instead of painting an opaque background")
	var settings := Settings.new()
	settings.set_values({"ui_language": "en", "autosave_at_events": 0, "menu_animation_speed": 50})
	var app := Main.instantiate()
	app._saves = Saves.new("user://test-story-previous")
	root.add_child(app)
	if not _check(await _until(func() -> bool:
		if app._screen != null and app._screen.name == "BootScreen":
			app._screen._leave()
		return app._screen != null and app._screen.has_node("Buttons/Start")), "game boots"):
		await _done(app)
		return
	_check(app._choose_opening(START, false), "START opens language chooser")
	if not _check(await _choose(app, false), "Japanese story starts"):
		await _done(app)
		return
	var japanese: Control = app._screen
	_check(japanese.snapshot().get(Back.SAVE_KEY, []).size() == 2, "JP stores entry and answered opening")
	var opening_slot: Dictionary = app._saves.stored(Saves.AUTO_FIRST)
	_check(japanese.jump_previous(), "Previous returns to the answered chooser before any plotted menu")
	_check(app._screen.name == "OpeningLanguage" and app._screen._notice == "Returned to the previous choice.",
		"generic success notice does not replace or block the chooser")
	_check(app._saves.stored(Saves.AUTO_FIRST) == opening_slot, "no autosave rotation on the way back")
	if not _check(await _choose(app, true), "English story can be selected after the jump"):
		await _done(app)
		return
	for attempt: int in 2:
		var before: Control = app._screen
		var stored: Dictionary = before.snapshot()
		_check(stored.get(Back.SAVE_KEY, []).size() == Back.LIMIT, "English keeps its entry and only the newest three")
		_check(before.restore(stored), "read the ordinary story snapshot before Previous")
		await _until(func() -> bool: return before.settled())
		_check(before.jump_previous(), "Previous restarts English on attempt %d" % (attempt + 1))
		if not _check(await _story(app, "en"), "English stays English after Previous"):
			await _done(app)
			return
		_check(app._screen != before and app._screen._runner.lines.size() == 1, "English returns to its first beat")
		_check(await _until(func() -> bool: return app._screen._info != null),
			"restart notice appears after the first picture is ready")
		_check(app._screen._info != null and app._screen._info.message == " Returned to the beginning.",
			"exact EN custom text, separate from the active interface locale")
		_check(app._saves.stored(Saves.AUTO_FIRST) == opening_slot, "repeated entry jumps leave the first slot alone")
	await _cross_scene(app)
	await _done(app)


func _cross_scene(app: Node) -> void:
	var runner := Runner.new("en")
	var records := Back.answer_opening([], START, "en")
	var step := runner.start()
	const ANSWERS := [1, 0, 1, 0]
	var count := 0
	for _beat: int in 3500:
		if step.kind == "stop" or count == ANSWERS.size():
			break
		if step.kind == "choice":
			var target := {"kind": "choice", "scene": runner.scene_name(), "id": step.choice.id}
			records = Back.push(records, target)
			step = runner.choose(ANSWERS[count])
			count += 1
		else:
			step = runner.advance()
	if not _check(count == 4 and records.map(func(record: Dictionary) -> String: return record.scene)
			== ["aqu_01_02", "aqu_01_10", "aqu_01_10"], "four genuine answers across two scripts displace the oldest"):
		return
	var snapshot := runner.snapshot(true)
	snapshot[Back.SAVE_KEY] = records
	_check(app._screen.restore(snapshot), "restore cross-scene save and checkpoint ring")
	for at in range(records.size() - 1, -1, -1):
		var expected: Dictionary = records[at]
		await _until(func() -> bool: return app._screen.settled())
		_check(app._screen.jump_previous(), "restored history exposes " + expected.id)
		await _until(func() -> bool: return app._screen.settled())
		_check(app._screen._runner.choice.get("id") == expected.id, "Previous reaches " + expected.id)
	_check(not app._screen.jump_previous(), "expired first menu did not reappear after rewinding")
	_check(app._screen._info.message == "Cannot go back any further." and app._screen._info._failed,
		"no-history failure is distinct from a successful jump notice")
	app._settings.set_value("menu_animation_speed", 100)
	app._screen.run_command(3)
	_check(not app._screen.get_node("Confirmation").visible and app._screen._failure_sounds.played.get("fail") == 2,
		"shortcut gives the original failure sound without showing a confirmation")
	_check(app._screen._info._notice_slide(app._screen._info._entrance_speed) == 1, "new notice uses the current CONFIG animation speed")
	var latest: Control = app._screen
	_check(not latest.restore({"language": "en"}) and not latest._info.message.is_empty(),
		"failed warm restore preserves the visible notice")
	latest.previous_info = "not on the restored position"
	_check(latest.restore(snapshot) and latest._info.message.is_empty() and latest.previous_info.is_empty(),
		"successful warm restore cancels the previous notice and any deferred text")


func _choose(app: Node, english: bool) -> bool:
	if not await _until(func() -> bool:
		return app._screen.name == "OpeningLanguage" and app._screen.has_node("OpeningLanguageChoice") \
			and not app._screen._choice.is_entering()):
		return false
	if english:
		_action("ui_down")
	_action("ui_accept")
	return await _story(app, "en" if english else "jp")


func _story(app: Node, language: String) -> bool:
	return await _until(func() -> bool: return app._screen.scene_file_path == Story \
		and app._screen.settled() and not app._screen.presenting() and app._screen._runner.language == language)


func _action(name: StringName) -> void:
	var input := InputEventAction.new()
	input.action = name
	input.pressed = true
	root.push_input(input, true)


func _until(condition: Callable) -> bool:
	var until := Time.get_ticks_msec() + 16000
	while not condition.call() and Time.get_ticks_msec() < until:
		await process_frame
	return condition.call()


func _check(ok: bool, note: String) -> bool:
	if not ok:
		failures += 1
		push_error(note)
	return ok


func _done(app: Node) -> void:
	app.queue_free()
	await process_frame
	print("Previous choice: ", failures, " failures")
	quit(int(failures > 0))
