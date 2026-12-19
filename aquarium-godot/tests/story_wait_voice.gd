extends SceneTree
## CONFIG's wait-for-voice switch with real dialogue, a kept voice and player input.
## Run with a disposable installed profile.

const Runner := preload("res://story/story_runner.gd")
const Driver := preload("res://tests/ui_driver.gd")
const CENTER := Vector2(960, 400)
var ui: Driver
var settings: RefCounted
var story: Control
var app: Control
var failures := 0
var finished := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	ui = Driver.new(self)
	await _exercise()
	if is_instance_valid(app):
		app.queue_free()
		await ui.frames(3)
	check(finished, "Reached the end of the voice scenarios")
	print("Story wait for voice: %d failures" % failures)
	quit(int(failures != 0))


func _exercise() -> void:
	app = (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(app)
	await ui.frames(2)
	settings = app.get("_settings")
	var language := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	settings.set_values({"ui_language": language, "input_5_0": 2, "input_5_1": 9, "input_5_2": 5,
		"text_speed": 100, "skip_speed": 0})
	var deadline := Time.get_ticks_msec() + 20000
	while not app.has_node("BootScreen") and Time.get_ticks_msec() < deadline:
		await process_frame
	await ui.key(KEY_ENTER)
	while not app.has_node("TitleScreen") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not app.has_node("TitleScreen"):
		return
	app.call("_start_story")
	story = app.get("_screen")
	var runner := Runner.new(language)
	var step := runner.start()
	var examples := {}
	while step.kind == "line" and examples.size() < 2:
		if step.line.id in ["aqu_01_01:0002", "aqu_01_01:0061"]:
			examples[step.line.id] = runner.snapshot(true)
		step = runner.advance()
	var pair: Dictionary = examples["aqu_01_01:0002"]
	var silent: Dictionary = examples["aqu_01_01:0061"]
	for switches: Array in [[true, false], [false, true], [true, true]]:
		var wait: bool = switches[0] and switches[1]
		settings.set_values({"keep_voice": switches[0], "wait_for_voice": switches[1]})
		var first := await _replay(pair)
		check(first != null, "A click to replay starts the installed Treize voice")
		if first == null:
			return
		await ui.press(CENTER)
		await ui.seconds(0.1)
		var voice: AudioStreamPlayer = story.get_node("Audio/Voice")
		check(voice.playing and (voice.stream == first) == wait and story.call("presenting") == wait, "Only both switches keep the old voice before another voiced line")
		if wait:
			await ui.press(CENTER)
			check(voice.playing and voice.stream == first, "Another click does not cut the wait")
			var limit := Time.get_ticks_msec() + 6500
			while story.get_node("Audio/Voice").stream == first and Time.get_ticks_msec() < limit:
				await process_frame
			var next: AudioStreamPlayer = story.get_node("Audio/Voice")
			var expected := AudioStreamOggVorbis.load_from_file("user://game/voice/10000.ogg")
			check(story.call("_line").voice == "10000" and next.playing and next.bus == &"CharacterVoice" and next.stream != first
				and expected != null and is_equal_approx(next.stream.get_length(), expected.get_length()),
				"The next line starts its original voice once the previous clip ends")
	var muted := await _replay(pair)
	settings.set_value("character_voice_enabled_533", 325)
	await ui.press(CENTER)
	await ui.seconds(0.1)
	check(story.call("_line").voice == "10000" and not story.call("presenting") and story.get_node("Audio/Voice").stream == muted,
		"A disabled speaker does not hold the message or cut the earlier voice")
	settings.set_value("character_voice_enabled_533", 324)
	var last := await _replay(silent)
	check(last != null and last.get_length() > 3.0, "The unvoiced successor is tested during a long clip")
	await ui.press(CENTER)
	await ui.seconds(0.1)
	var voice: AudioStreamPlayer = story.get_node("Audio/Voice")
	check(story.call("_line").id == "aqu_01_01:0062" and voice.stream == last and voice.playing and not story.call("presenting"),
		"The unvoiced narration is not delayed or allowed to cut a kept voice")
	# A load cancels the wait and cannot start its deferred voice afterwards.
	await _replay(pair)
	await ui.press(CENTER)
	check(story.call("restore", silent), "Load during a wait")
	await ui.seconds(0.25)
	check(story.call("_line").id == "aqu_01_01:0061" and not story.get_node("Audio/Voice").playing, "Loading stays silent")
	# Skip is allowed to leave a voice wait; Auto is not.
	var before_auto := await _replay(pair)
	await ui.press(CENTER)
	await ui.key(KEY_F3)
	await ui.seconds(0.2)
	check(story.call("_line").id == "aqu_01_01:0003" and story.get_node("Audio/Voice").stream == before_auto and story.call("presenting"),
		"Auto does not run past a pending voiced line")
	await ui.key(KEY_F2)
	var limit := Time.get_ticks_msec() + 1500
	while story.call("_line").id == "aqu_01_01:0003" and Time.get_ticks_msec() < limit:
		await process_frame
	check(story.call("_line").id != "aqu_01_01:0003", "Skip leaves the wait without having to finish the clip")
	finished = true


func _replay(snapshot: Dictionary) -> AudioStream:
	if not story.call("restore", snapshot):
		return null
	var limit := Time.get_ticks_msec() + 6000
	while story.get("waiting") and Time.get_ticks_msec() < limit:
		await process_frame
	await ui.frames(3)
	await ui.key(KEY_F1)
	var voice: AudioStreamPlayer = story.get_node("Audio/Voice")
	return voice.stream if voice.playing else null
