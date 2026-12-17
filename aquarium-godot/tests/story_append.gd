extends SceneTree
## The additional episode (append, "Everlasting Wish"): it walks from its first line to the title in both languages
## without a stop, every wait of its cues ends, and what the title shows follows the clear flag. Needs the
## isolated profile (XDG_DATA_HOME) with the game installed.

const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const Progress := preload("res://story/story_progress.gd")
const Commands := preload("res://installation/story_commands.gd")
const TitleScreen := preload("res://title/title_screen.tscn")
const Assets := preload("res://presentation/game_assets.gd")

var _failures := 0


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	for language: String in ["en", "jp"]:
		_check_walk(language)
		_check_waits(language)
		_check_ending(language)
	_check_sound_waits()
	await _check_title()
	await _check_app()
	await _check_branch_end()
	if _failures == 0:
		print("Story append checks passed")
	quit(0 if _failures == 0 else 1)


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _check_walk(language: String) -> void:
	var runner := Runner.new(language)
	var step := runner.start(Library.EXTRA_SCENE)
	var lines := 0
	var cues: Array = []
	while step.kind == "line" and lines < 5000:
		lines += 1
		cues.append_array(step.cues + step.line.after)
		step = runner.advance()
	check(step.kind == "stop" and step.get("title", false), "%s: the episode ends at the title, not at a stop: %s" % [language, step.get("reason", step.kind)])
	check(lines == 757, "%s: 757 lines are shown (%d)" % [language, lines])
	cues.append_array(step.get("cues", []))
	var kinds := {}
	for cue: Dictionary in cues:
		kinds[cue.c] = true
	check(kinds.has("progress") and kinds.has("wait_sound") and kinds.has("wait_screen"), "%s: the new cues are in the walk" % language)
	# the event is marked as seen at the end, as every scene does
	var events := cues.filter(func(cue: Dictionary) -> bool: return cue.c == "progress" and cue.kind == "event")
	check(not events.is_empty(), "%s: the episode marks its event as seen" % language)


## Every node's cues run on a stage until nothing waits any more (a click ends the waits the script allows).
func _check_waits(language: String) -> void:
	var scene := Library.scene(language, Library.EXTRA_SCENE)
	var stuck := 0
	for node: Dictionary in scene.nodes:
		var all: Array = node.get("cues", []) + node.get("after", [])
		if all.is_empty():
			continue
		var stage := Stage.new()
		stage.play(all)
		var frames := 0
		while stage.busy() and frames < 6000:
			stage.advance(1.0)
			stage.click()
			frames += 1
		if stage.busy():
			stuck += 1
			printerr("%s: %s still waits after %d frames" % [language, node.get("id", node.type), frames])
	check(stuck == 0, "%s: no wait of the episode lasts for ever" % language)


## The last chapter's script sets the clear flag once (after ED.mp4) and ends at the title, in both languages.
func _check_ending(language: String) -> void:
	var scene := Library.scene(language, "aqu_03_13")
	var index: int = scene.entry
	var sets := 0
	var steps := 0
	var last := ""
	while steps < 5000:
		var node: Dictionary = scene.nodes[index]
		last = node.type
		for cue: Dictionary in node.get("cues", []) + node.get("after", []):
			if cue.c == "progress" and cue.kind == "system" and cue.index == Progress.CLEAR_FLAG and cue.value == 1:
				sets += 1
		if node.type != "line":
			break
		index = node.next
		steps += 1
	check(last == "title" and sets == 1, "%s: aqu_03_13 sets the clear flag once and ends at the title (%s, %d)" % [language, last, sets])


func _check_sound_waits() -> void:
	# falling1.wav and wood03.wav are .wav files: their length is measured all the same
	Commands.sound_root = "user://game"
	check(Commands.sound_frames("falling1") > 0 and Commands.sound_frames("wood03") > 0, "The length of a .wav effect is known")
	var stage := Stage.new()
	stage.play([{"c": "sound", "name": "x", "frames": 100}, {"c": "wait", "frames": 10}, {"c": "wait_sound"}, {"c": "background", "row": 1, "x": 0, "y": 0, "zoom": 100, "gray": false}])
	var frames := 0
	while stage.busy() and frames < 1000:
		stage.advance(1.0)
		frames += 1
	check(frames >= 99 and frames <= 102, "WaitSE waits for the whole effect (%d frames)" % frames)
	stage = Stage.new()
	stage.play([{"c": "wait_sound"}, {"c": "wait_screen"}])
	check(not stage.busy(), "Waiting for nothing does not wait")
	stage.play([{"c": "crossfade", "frames": 60, "wait": false}, {"c": "wait_screen"}])
	check(stage.busy(), "WaitVisual waits for a running crossfade")
	frames = 0
	while stage.busy() and frames < 1000:
		stage.advance(1.0)
		frames += 1
	check(frames >= 28 and frames <= 62, "...until it is over (%d frames)" % frames)


func _check_title() -> void:
	var assets := Assets.new("user://game")
	for cleared: bool in [false, true]:
		var screen := TitleScreen.instantiate()
		screen.cleared = cleared
		if not screen.setup(assets, load("res://config/settings.gd").new()):
			check(false, "The title could not be set up")
			screen.free()
			continue
		root.add_child(screen)
		await process_frame
		var actions: Array = []
		for button: Node in screen.get_node("%Buttons").get_children():
			actions.append(button.action)
		var expected := ["START", "CONTINUE", "EXTRA", "CONFIG", "BONUS", "END"] if cleared else ["START", "CONTINUE", "CONFIG", "BONUS", "END"]
		check(actions == expected, "The title %s the clear: %s" % ["after" if cleared else "before", actions])
		screen.queue_free()
		await process_frame


## Started from the title's EXTRA, saved, loaded and ended, with the app's own wiring (progress kept in memory).
func _check_app() -> void:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	var path := "user://append-saves-%d" % OS.get_process_id()
	app.set("_saves", load("res://story/story_saves.gd").new(path))
	var progress := Progress.new()
	progress.apply({"kind": "system", "index": Progress.CLEAR_FLAG, "value": 1})
	app.set("_progress", progress)
	root.add_child(app)
	await process_frame
	app.call("_start_story", {}, Library.EXTRA_SCENE)
	await process_frame
	var story: Control = app.get("_screen")
	var runner: RefCounted = story.get("_runner")
	check(runner.lines.size() == 1 and runner.lines[0].id == "append:0000", "EXTRA begins with the first line of append")
	for i in 40:
		runner.advance()
	var saved: Dictionary = story.call("snapshot")
	check(saved.scene == "append" and saved.beat == runner.lines.back().id, "A save inside the episode names it: %s" % saved.get("scene"))
	runner.advance()
	check(story.call("restore", saved) and runner.lines.back().id == saved.beat and runner.scene_name() == "append", "...and loads again")
	story.set("_title_pending", true)
	var limit := Time.get_ticks_msec() + 5000
	while app.get("_screen") == story and Time.get_ticks_msec() < limit:
		await process_frame
	check(app.get("_screen") != story, "The episode's end returns to the title")
	check(progress.system_flag(Progress.CLEAR_FLAG) == 1, "...and the clear flag is still set")
	app.queue_free()
	await process_frame
	var directory := DirAccess.open(path)
	if directory != null:
		for name: String in directory.get_files():
			directory.remove(name)
	DirAccess.remove_absolute(path)


## The comic branch mar_01_01 (a choice of aqu_01_02) ends with LoadScript "Title.bin" after a long closing: the
## screen must stop animating, leave its processing on for the pending title, and return to it by itself.
func _check_branch_end() -> void:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", load("res://story/story_saves.gd").new("user://branch-saves-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await process_frame
	var saved := {"version": 2, "scene": "mar_01_01", "beat": "mar_01_01:0165", "text_complete": true, "flags": {},
		"entry": Stage.new().state(), "choices": [], "history": []}
	app.call("_start_story", saved)
	await create_timer(1.0).timeout
	var story: Control = app.get("_screen")
	check(story.get("_runner").lines.back().id == "mar_01_01:0165", "The last line of mar_01_01 loads")
	story.call("_advance")
	var limit := Time.get_ticks_msec() + 20000
	while app.get("_screen") == story and Time.get_ticks_msec() < limit:
		await process_frame
		var stage: RefCounted = story.get("_stage") if is_instance_valid(story) else null
		if stage != null and stage.busy():
			stage.click()
	check(app.get("_screen") != story, "mar_01_01's end returns to the title (it stayed on a black screen)")
	app.queue_free()
	await process_frame
