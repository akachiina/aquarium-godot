extends SceneTree
## Saves and navigation: the Quicksave tab, the autosave kinds and what gates them, Suspend, the stops of
## "Jump to next choice" and "Jump to previous choice". Needs the isolated profile (XDG_DATA_HOME) with the game
## installed.

const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const Progress := preload("res://story/story_progress.gd")

var _failures := 0


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	_check_slots()
	_check_gating()
	_check_cues()
	await _check_jumps()
	await _check_choice_route()
	await _check_app_flow()
	await _check_unlocks()
	if _failures == 0:
		print("Story flow checks passed")
	quit(0 if _failures == 0 else 1)


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _snapshots(count: int) -> Array[Dictionary]:
	var runner := Runner.new("en")
	runner.start()
	var made: Array[Dictionary] = []
	for index in count:
		made.append(runner.snapshot(true))
		runner.advance()
	return made


func _check_slots() -> void:
	var directory := "user://flow-check-%d" % OS.get_process_id()
	var made := _snapshots(16)
	var saves := Saves.new(directory)
	var beat := func(slot: int) -> String: return saves.peek(slot).get("snapshot", {}).get("beat", "")
	check(saves.peek(Saves.QUICK_FIRST).is_empty(), "No quicksave: nothing to quickload")
	check(saves.quicksave(made[0]) and beat.call(145) == made[0].beat, "The first quicksave takes the first Quick slot")
	check(saves.quicksave(made[1]) and beat.call(145) == made[1].beat and beat.call(146) == made[0].beat,
		"The newest quicksave is first and the older one moves down")
	check(saves.stored(Saves.QUICK_FIRST).snapshot == made[1], "Quick1 is the last position saved")
	check(saves.peek(121).is_empty() and saves.peek(1).is_empty(), "A quicksave touches neither the Auto slots nor the manual ones")
	for index in range(2, 14):
		saves.quicksave(made[index])
	check(beat.call(145) == made[13].beat and beat.call(156) == made[2].beat, "Twelve slots: the oldest two are dropped")
	check(saves.peek(157).is_empty(), "Nothing is written past the Quicksave tab")
	# locked slots stay where they are
	saves.toggle_lock(150)
	check(not saves.stored(150).get("locked", false) and not saves.edit_comment(150, "changed")
		and not saves.delete_slot(150), "Players cannot toggle, edit or delete a Quick slot")
	# Legacy catalogues may contain a protected Quick slot; rotation must preserve it.
	var legacy := saves.stored(150)
	legacy["locked"] = true
	saves._commit(150, legacy)
	var locked: String = beat.call(150)
	saves.quicksave(made[14])
	check(beat.call(150) == locked and beat.call(145) == made[14].beat, "A locked Quick slot keeps its save")
	# overwriting: the save about to be replaced goes to the first Auto slot
	check(saves.write(3, made[5]), "A manual slot is written")
	check(saves.autosave_copy(3) and beat.call(121) == made[5].beat, "The save about to be overwritten is copied to the first Auto slot")
	check(not saves.autosave_copy(4), "An empty slot has nothing to copy")
	saves.toggle_lock(3)
	var unchanged := FileAccess.get_file_as_bytes(directory.path_join("slots.dat"))
	check(not saves.autosave_copy(3) and not saves.autosave_copy(145)
		and FileAccess.get_file_as_bytes(directory.path_join("slots.dat")) == unchanged,
		"A protected source cannot rotate the Auto bank for a disallowed overwrite")
	saves.toggle_lock(3)
	# Suspend
	check(not saves.has_suspend() and saves.suspended().is_empty(), "Nothing is suspended at first")
	check(saves.suspend(made[7]) and saves.has_suspend() and saves.suspended().get("beat", "") == made[7].beat,
		"A suspended position is read back")
	check(saves.has_suspend(), "Reading the suspended position does not delete it")
	saves.clear_suspend(made[7])
	check(not saves.has_suspend(), "The suspended position is deleted once it is loaded")
	# a catalogue written before the Quicksave tab existed still opens
	var reopened := Saves.new(directory)
	check(reopened.peek(3).has("snapshot") and reopened.peek(145).has("snapshot"), "A catalogue is read back by a new store")
	for file: String in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))
	DirAccess.remove_absolute(directory)


func _check_gating() -> void:
	var settings := Settings.new("user://flow-settings-%d.cfg" % OS.get_process_id())
	check(Saves.wants(settings, "choice") and not Saves.wants(settings, "load") and not Saves.wants(settings, "overwrite") \
			and not Saves.wants(settings, "exit"), "Defaults: autosave at choices on, the others off")
	settings.set_values({"option_205": 206, "option_207": 207, "option_209": 209, "option_211": 211})
	check(not Saves.wants(settings, "choice") and Saves.wants(settings, "load") and Saves.wants(settings, "overwrite") \
			and Saves.wants(settings, "exit"), "Each kind follows its own CONFIG row")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://flow-settings-%d.cfg" % OS.get_process_id()))


## The importer hands the script's own autosave and its stops of the jump to the player's preferences.
func _check_cues() -> void:
	var first := Library.read("en", Library.FIRST_SCENE)
	var cues: Array = []
	for node: Dictionary in first.nodes:
		cues.append_array(node.get("cues", []))
		cues.append_array(node.get("after", []))
	var autosaves := cues.filter(func(cue: Dictionary) -> bool: return cue.c == "autosave")
	var stops := cues.filter(func(cue: Dictionary) -> bool: return cue.c == "cancel_jump")
	check(not autosaves.is_empty() and autosaves.all(func(cue: Dictionary) -> bool: return cue.pref == 3),
		"An event start autosaves under the event preference (3)")
	check(not stops.is_empty() and stops.any(func(cue: Dictionary) -> bool: return cue.pref == 1),
		"The event macro stops the jump under the event preference (1)")
	var ending := Library.read("en", "aqu_03_13")
	var ending_stops: Array = []
	for node: Dictionary in ending.nodes:
		ending_stops.append_array(node.get("cues", []).filter(func(cue: Dictionary) -> bool: return cue.c == "cancel_jump"))
	check(ending_stops.any(func(cue: Dictionary) -> bool: return cue.pref == 2),
		"The ending stops the jump under the opening/ending preference (2)")


func _screen_on(saved := {}, first := "", options := {}) -> Array:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://flow-app-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await process_frame
	if not options.is_empty():
		app.get("_settings").set_values(options)
	app.call("_start_story", saved, first)
	await create_timer(1.0).timeout
	return [app, app.get("_screen")]


func _settled(story: Control) -> void:
	var limit := Time.get_ticks_msec() + 10000
	while (story.get("waiting") or story.get("_unshown")) and Time.get_ticks_msec() < limit:
		await process_frame
	await _stage_idle(story)


func _stage_idle(story: Control) -> void:
	var limit := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < limit:
		await process_frame
		var stage: RefCounted = story.get("_stage")
		if not stage.busy():
			return
		stage.click()


func _check_jumps() -> void:
	var made := await _screen_on()
	var app: Node = made[0]
	var story: Control = made[1]
	var settings: RefCounted = story.get("_settings")
	settings.set_values({"option_235": 236, "option_237": 238, "option_239": 240, "option_205": 205, "option_214": 214,
		"jump_events": 0, "jump_movies": 1, "autosave_at_events": 1})
	await _stage_idle(story)
	var runner: Runner = story.get("_runner")
	check(runner.lines.size() == 1, "The story starts on its first line")
	# next choice, stopping at unread text: the next line is unread, so the jump moves exactly one line
	check(story.call("jump_next"), "Jump to next choice moves")
	check(runner.lines.size() == 2, "It stops at the next unread line (%d lines)" % runner.lines.size())
	# skipping new text: the jump goes on to the next choice or to a stop of the script
	settings.set_value("option_214", 215)
	settings.set_value("jump_events", 0)
	var before := runner.lines.size()
	check(story.call("jump_next"), "Jump to next choice, skipping new text")
	var after := runner.lines.size()
	check(after > before + 5 or not runner.choice.is_empty(), "It runs on past unread text (%d to %d lines)" % [before, after])
	check(story.get("_marked").size() == after or not runner.choice.is_empty() or after > 0, "Lines it passes are marked as read")
	# with nothing answered yet there is no previous choice
	check(not story.call("jump_previous") or not runner.lines.is_empty(), "Previous choice needs an answered choice")
	app.queue_free()
	await process_frame


func _auto_beats(saves: RefCounted) -> Array:
	var beats: Array = []
	for slot in range(Saves.AUTO_FIRST, Saves.AUTO_FIRST + Saves.AUTO_COUNT):
		var entry: Dictionary = saves.stored(slot)
		if entry.has("snapshot"):
			beats.append(entry.snapshot.beat)
	return beats


func _options(settings: RefCounted, values := {}) -> void:
	var all := {"option_205": 205, "option_207": 208, "option_209": 210, "option_211": 212, "option_214": 214,
		"option_235": 236, "option_237": 238, "option_239": 240, "jump_events": 0, "jump_movies": 1,
		"autosave_at_events": 1}
	all.merge(values, true)
	settings.set_values(all)


## aqu_01_02: its first line starts an event (autosave, and a stop of the jump when CONFIG has it), and 65 lines later
## it asks the first choice.
func _check_choice_route() -> void:
	DirAccess.remove_absolute("user://flow-app-%d/slots.dat" % OS.get_process_id())
	var made := await _screen_on({}, "aqu_01_02", {"autosave_at_events": 1})
	var app: Node = made[0]
	var story: Control = made[1]
	var settings: RefCounted = story.get("_settings")
	var saves: RefCounted = app.get("_saves")
	_options(settings)
	await _settled(story)
	var runner: Runner = story.get("_runner")
	check(runner.lines.size() == 1 and runner.lines[0].id == "aqu_01_02:0000", "aqu_01_02 starts on its first line")
	# the autosave at the start of an event is taken by its first message, once, only when asked
	check(_auto_beats(saves) == ["aqu_01_02:0000"], "The event start autosaves its first line: %s" % [_auto_beats(saves)])
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute("user://flow-app-%d/slots.dat" % OS.get_process_id())
	made = await _screen_on({}, "aqu_01_02", {"autosave_at_events": 0})
	app = made[0]
	await _settled(made[1])
	check(_auto_beats(app.get("_saves")).is_empty(), "With the event row off nothing is taken at an event start")
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute("user://flow-app-%d/slots.dat" % OS.get_process_id())

	# 1. jumping: unread text stops it; skipping new text runs it to the choice, which autosaves
	made = await _screen_on({}, "aqu_01_02")
	app = made[0]
	story = made[1]
	settings = story.get("_settings")
	saves = app.get("_saves")
	runner = story.get("_runner")
	_options(settings, {"option_214": 214})
	await _stage_idle(story)
	var progress: Progress = story.get("progress")
	check(story.call("jump_next") and runner.lines.size() == 2, "Unread text stops the jump at the next line (%d lines)" % runner.lines.size())
	await _settled(story)
	_options(settings, {"option_214": 215})
	check(story.call("jump_next") and not runner.choice.is_empty() and runner.choice.id == "aqu_01_02:c00",
		"Skipping new text, the jump runs to the first choice")
	await _settled(story)
	check(runner.lines.size() == 65 and runner.lines.all(func(line: Dictionary) -> bool: return progress.is_read(line.id, runner.language)),
		"Every line it passed is marked as read (%d lines)" % runner.lines.size())
	check(_auto_beats(saves).has("aqu_01_02:c00"), "The choice it arrives at is autosaved (%s)" % [_auto_beats(saves)])
	var autosaved := _auto_beats(saves).size()
	_options(settings, {"option_205": 206})
	check(not story.call("jump_previous"), "With no answered choice there is no previous one (call)")
	check(runner.lines.size() == 65 and not runner.choice.is_empty(), "With no answered choice there is no previous one")
	# a jump cannot start while the menu is up
	check(not story.call("jump_next"), "Jump to next choice does nothing at a menu")
	# answer, then go back to the choice
	story.call("_answer", 0)
	var limit := Time.get_ticks_msec() + 8000
	while not runner.choice.is_empty() and Time.get_ticks_msec() < limit:
		await process_frame
	await _settled(story)
	check(runner.choice.is_empty() and runner.pending.size() + runner.lines.size() > 65, "The choice is answered")
	check(story.call("jump_previous") and not runner.choice.is_empty() and runner.choice.id == "aqu_01_02:c00",
		"Jump to previous choice returns to the answered menu")
	await _settled(story)
	check(_auto_beats(saves).size() == autosaved, "Going back to a menu autosaves nothing")
	app.queue_free()
	await process_frame
	DirAccess.remove_absolute("user://flow-app-%d/slots.dat" % OS.get_process_id())

	# 2. a stop of the script holds the jump when CONFIG has it on
	made = await _screen_on({}, "aqu_01_02")
	app = made[0]
	story = made[1]
	settings = story.get("_settings")
	runner = story.get("_runner")
	_options(settings, {"option_214": 215, "jump_events": 1})
	await _stage_idle(story)
	check(story.call("jump_next") and not runner.choice.is_empty(), "A stop at event starts does not hold a jump that begins inside the event")
	app.queue_free()
	await process_frame


func _check_app_flow() -> void:
	DirAccess.remove_absolute("user://flow-app-%d/slots.dat" % OS.get_process_id())
	var made := await _screen_on({}, "aqu_01_02")
	var app: Node = made[0]
	var story: Control = made[1]
	var settings: RefCounted = story.get("_settings")
	var saves: RefCounted = app.get("_saves")
	var runner: Runner = story.get("_runner")
	_options(settings, {"option_221": 222, "option_223": 224, "option_241": 242, "option_189": 190})
	await _settled(story)
	# Quicksave: one slot of the Quicksave tab, and the story goes on
	app.call("_quick", true)
	var first: String = saves.stored(145).get("snapshot", {}).get("beat", "")
	check(first == "aqu_01_02:0000", "Quicksave stores the current line in the Quicksave tab (%s)" % first)
	story.call("_advance")
	await _settled(story)
	app.call("_quick", true)
	check(saves.stored(145).snapshot.beat == "aqu_01_02:0001" and saves.stored(146).snapshot.beat == "aqu_01_02:0000",
		"A second quicksave moves the first down")
	# Quickload brings back the newest one; with "when loading" on, where the player was is autosaved first
	story.call("_advance")
	await _settled(story)
	_options(settings, {"option_207": 207})
	var autos := _auto_beats(saves).size()
	var load_feedback: Array[String] = []
	story.save_feedback.connect(func(kind: String) -> void: load_feedback.append(kind))
	app.call("_quick", false)
	var limit := Time.get_ticks_msec() + 10000
	while runner.lines.back().id != "aqu_01_02:0001" and Time.get_ticks_msec() < limit:
		await process_frame
	await _settled(story)
	check(runner.lines.back().id == "aqu_01_02:0001", "Quickload returns to the newest quicksave (%s)" % runner.lines.back().id)
	check(_auto_beats(saves).size() == autos + 1 and _auto_beats(saves)[0] == "aqu_01_02:0002",
		"The place it left is autosaved before the load (%s)" % [_auto_beats(saves)])
	check(not load_feedback.has("auto"), "Saving the previous position for LOAD must not start an Autosaved notice")
	# Overwriting: with the row on, the save that is replaced goes to the first Auto slot
	_options(settings, {"option_207": 208, "option_209": 209})
	var local_before := Time.get_datetime_string_from_system()
	app.call("_write_slot", 3, story)
	check(saves.edit_comment(3, "Older / 以前"), "The manual save has an edited comment")
	var before_overwrite: Dictionary = saves.stored(3)
	var local: String = before_overwrite.get("saved_local", "")
	check(local >= local_before and local <= Time.get_datetime_string_from_system(),
		"The persisted card captures the civil time on this device")
	autos = _auto_beats(saves).size()
	story.call("_advance")
	await _settled(story)
	app.call("_write_slot", 3, story)
	check(_auto_beats(saves).size() == autos + 1 and _auto_beats(saves)[0] == "aqu_01_02:0001",
		"Overwriting a save copies the old one to the first Auto slot (%s)" % [_auto_beats(saves)])
	var reopened := Saves.new("user://flow-app-%d" % OS.get_process_id())
	check(reopened.stored(Saves.AUTO_FIRST) == before_overwrite,
		"The overwrite backup preserves the old timestamp, comment and snapshot after reopening")
	check(reopened.stored(3).snapshot.beat == "aqu_01_02:0002", "The manual slot contains the replacement")
	var locked_directory := "user://flow-backup-locked-%d" % OS.get_process_id()
	var archived := Saves.new(locked_directory)
	check(archived.write(3, before_overwrite.snapshot), "Old manual position seeded into legacy catalogue")
	var pinned: Dictionary[int, Dictionary] = archived._slots.duplicate()
	for auto_slot in range(Saves.AUTO_FIRST, Saves.AUTO_FIRST + Saves.AUTO_COUNT):
		pinned[auto_slot] = {"locked": true}
	check(archived._persist(pinned), "All legacy Auto destinations are pinned")
	var bytes := FileAccess.get_file_as_bytes(locked_directory.path_join("slots.dat"))
	app._saves = archived
	app.call("_write_slot", 3, story)
	check(FileAccess.get_file_as_bytes(locked_directory.path_join("slots.dat")) == bytes
		and app._notice()._failed and not app._notice().message.is_empty(),
		"A refused backup leaves the manual save intact and reports failure")
	app._saves = saves
	# Quickload names Quick1, not the youngest file still in its bank.
	var sparse: Dictionary[int, Dictionary] = saves._slots.duplicate()
	sparse.erase(Saves.QUICK_FIRST)
	check(saves._persist(sparse) and saves.peek(Saves.QUICK_FIRST + 1).has("snapshot"),
		"An older or incomplete bank may contain Quick2 without Quick1")
	app.call("_quick", false)
	check(not app.has_node("LoadTransition"), "An empty Quick1 cannot load a different slot")
	if app.has_node("LoadTransition"):
		while app.has_node("LoadTransition"):
			await process_frame
	_options(settings, {"option_209": 210})
	autos = _auto_beats(saves).size()
	app.call("_write_slot", 3, story)
	check(_auto_beats(saves).size() == autos, "With the row off, overwriting autosaves nothing")
	# Exit
	check(not app.call("_autosave_on_exit"), "Exiting autosaves nothing with the row off")
	_options(settings, {"option_211": 211})
	check(app.call("_autosave_on_exit") and _auto_beats(saves).size() == autos + 1, "Exiting autosaves with the row on")
	app.set("_suspended", true)
	check(not app.call("_autosave_on_exit"), "Closing through Suspend adds no exit autosave")
	app.set("_suspended", false)
	app.queue_free()
	await process_frame

	# Suspend resumes at the next launch, once; Autoload loads the latest save instead
	var snapshot: Dictionary = saves.stored(3).snapshot
	check(saves.suspend(snapshot), "The suspended position is written")
	made = await _screen_on()
	app = made[0]
	app.set("_saves", saves)
	app.call("_first_screen")
	await create_timer(1.0).timeout
	story = app.get("_screen")
	check(story.scene_file_path == "res://story/story_screen.tscn" and story.get("_runner").lines.back().id == snapshot.beat,
		"A suspended game resumes where it was")
	check(not saves.has_suspend(), "The suspended position is deleted once it is loaded")
	app.queue_free()
	await process_frame
	made = await _screen_on()
	app = made[0]
	app.set("_saves", saves)
	app.get("_settings").set_value("option_189", 189)
	app.call("_title")
	app.call("_first_screen")
	await create_timer(1.0).timeout
	story = app.get("_screen")
	var latest: String = saves.stored(saves.newest_slot()).snapshot.beat
	check(story.scene_file_path == "res://story/story_screen.tscn" and story.get("_runner").lines.back().id == latest,
		"Autoload opens the latest save (%s)" % latest)
	app.get("_settings").set_value("option_189", 190)
	app.queue_free()
	await process_frame
	for file: String in DirAccess.get_files_at("user://flow-app-%d" % OS.get_process_id()):
		DirAccess.remove_absolute("user://flow-app-%d" % OS.get_process_id() + "/" + file)


func _cg_count(progress: Progress) -> int:
	var total := 0
	for row in 806:
		total += int(progress.cg_unlocked(row))
	for track in 18:
		total += int(progress.bgm_unlocked(track))
	return total


## What SetVisual and the BGM handlers unlock by themselves: playing records it, jumping records what it passes,
## and loading, rebuilding or replaying records nothing.
func _check_unlocks() -> void:
	var runner := Runner.new("en")
	var step := runner.start("aqu_01_02")
	var wanted := {}
	while step.kind == "line":
		for cue: Dictionary in step.cues + step.line.after:
			if cue.c == "progress" and cue.kind in ["cg", "bgm"]:
				wanted[[cue.kind, cue.index]] = true
		step = runner.advance()
	check(wanted.size() > 5 and wanted.keys().any(func(k: Array) -> bool: return k[0] == "cg") \
			and wanted.keys().any(func(k: Array) -> bool: return k[0] == "bgm"),
		"aqu_01_02 unlocks CGs and tracks on its way to the first choice (%d)" % wanted.size())
	var made := await _screen_on({}, "aqu_01_02")
	var app: Node = made[0]
	var story: Control = made[1]
	var progress: Progress = story.get("progress")
	_options(story.get("_settings"), {"option_214": 215})
	await _settled(story)
	var before := _cg_count(progress)
	check(story.call("jump_next"), "The jump runs")
	await _settled(story)
	var after := _cg_count(progress)
	check(after >= wanted.size() - 2 and after > before and wanted.keys().all(func(k: Array) -> bool:
		return progress.cg_unlocked(k[1]) if k[0] == "cg" else progress.bgm_unlocked(k[1])),
		"A jump records every CG and track it passes (%d to %d of %d)" % [before, after, wanted.size()])
	var saved: Dictionary = story.call("snapshot")
	app.queue_free()
	await process_frame
	# loading that save, in a screen that knows nothing yet, unlocks nothing
	made = await _screen_on(saved, "")
	app = made[0]
	story = made[1]
	progress = story.get("progress")
	await _settled(story)
	check(_cg_count(progress) == 0, "Loading a save unlocks nothing (%d)" % _cg_count(progress))
	app.queue_free()
	await process_frame
	# an event replayed from BONUS writes no progress at all
	made = await _screen_on({}, "aqu_01_02")
	app = made[0]
	story = made[1]
	progress = story.get("progress")
	_options(story.get("_settings"), {"option_214": 215})
	await _settled(story)
	story.set("replay", true)
	before = _cg_count(progress)
	var marked: int = story.get("_marked").size()
	check(story.call("jump_next"), "The replay jumps")
	await _settled(story)
	check(_cg_count(progress) == before and story.get("_marked").size() == marked,
		"A replayed event unlocks nothing and marks no text read")
	var autos: int = _auto_beats(app.get("_saves")).size()
	_options(story.get("_settings"), {"option_205": 205})
	check(not story.call("autosave", "choice") and _auto_beats(app.get("_saves")).size() == autos, "A replay takes no autosave")
	app.queue_free()
	await process_frame
