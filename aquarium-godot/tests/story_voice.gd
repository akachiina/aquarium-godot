extends SceneTree
## CONFIG's voice options in a running story, through clicks on the real viewport: music and effects lowered
## while a voice plays (rows 316, 317), the voice fading when the text moves on unless "keep voice" (321) is
## on, and each character's voice switch and volume (324-326). Needs the isolated profile and a display.

const Driver := preload("res://tests/ui_driver.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")
const Audio := preload("res://story/story_audio.gd")
const KEYS: Array[String] = ["duck_music_for_voice", "duck_effects_for_voice", "keep_voice",
	"character_voice_enabled_533", "speaker_volume_533", "text_speed"]
const MIDDLE := Vector2(960, 400)

var _failures := 0
var _ui: Driver
var _finished := false


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	root.size = Vector2i(1920, 1080)
	_ui = Driver.new(self)
	await _run()
	check(_finished, "The run stopped before its end (a script error above)")
	if _failures == 0:
		print("Story voice checks passed")
	quit(1 if _failures else 0)


## A story started with `values` in CONFIG, clicked on until a line's voice is due (and, with `next_silent`,
## the line after it has none and its voice has over a second still to go); returns [app, story].
func _story(values: Dictionary, next_silent := false) -> Array:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://voice-app-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await _ui.frames(10)
	var settings = app.get("_settings")
	settings.reset(KEYS)
	settings.set_value("text_speed", 100)
	settings.set_values(values)
	app.call("_start_story", {}, "")
	await _ui.seconds(1.5)
	var story: Control = app.get("_screen")
	for click in 160:
		var upcoming: Dictionary = story.get("_upcoming")
		var silent_next: bool = upcoming.get("kind", "") == "line" and str(upcoming.line.get("voice", "")).is_empty()
		var voice := story.get_node("Audio/Voice") as AudioStreamPlayer
		var long_voice := voice.playing and voice.stream.get_length() - voice.get_playback_position() > 1.2
		if not str(story.call("_line").get("voice", "")).is_empty() and not story.get("waiting") \
				and not story.call("presenting") and ((silent_next and long_voice) or not next_silent):
			if not story.call("snapshot").text_complete:
				await _ui.frames(1)
				continue
			break
		await _ui.press(MIDDLE)
		await _ui.frames(20)
	return [app, story]


func _done(app: Control) -> void:
	app.get("_settings").reset(KEYS)
	app.queue_free()
	await _ui.frames(2)


func _duck_db(bus: StringName) -> float:
	var index := AudioServer.get_bus_index(bus)
	for slot in AudioServer.get_bus_effect_count(index):
		var effect := AudioServer.get_bus_effect(index, slot)
		if effect is AudioEffectAmplify:
			return effect.volume_db
	return INF


func _run() -> void:
	check(is_equal_approx(Audio.duck_level(0), 1.0) and is_equal_approx(Audio.duck_level(16), 0.75)
		and is_equal_approx(Audio.duck_level(40), 0.5), "The duck goes from 256 to 128 over 32 frames")
	# Defaults: nothing lowered, and the voice fades when the text moves on.
	var made := await _story({})
	var story: Control = made[1]
	var line: Dictionary = story.call("_line")
	check(str(line.get("voice", "")) != "" and int(line.get("character", -1)) == 4,
		"A voiced line of a char.dat 'other character' (voice group 3, card 533) is reached: %s %s" % [line.get("voice"), line.get("character")])
	var voice := story.get_node("Audio/Voice") as AudioStreamPlayer
	check(voice.playing, "Its voice plays")
	await _ui.seconds(40.0 / 60.0)
	check(is_equal_approx(_duck_db(&"Music"), 0.0) and is_equal_approx(_duck_db(&"Effects"), 0.0),
		"With the options off nothing is lowered: %s %s" % [_duck_db(&"Music"), _duck_db(&"Effects")])
	var stream := voice.stream
	check(story.call("snapshot").text_complete, "The line is visible before advancing")
	var fading := [false]
	var sample := func() -> void:
		var leaving := story.get_node_or_null("Audio/VoiceLeaving") as AudioStreamPlayer
		if leaving != null and leaving.stream == stream and leaving.playing and leaving.volume_linear < 1.0:
			fading[0] = true
	process_frame.connect(sample)
	await _ui.press(MIDDLE)
	await _ui.seconds(20.0 / 60.0)
	process_frame.disconnect(sample)
	check(fading[0], "Moving on fades the voice out")
	check(not is_instance_valid(voice), "...and it is gone after 12 frames")
	await _done(made[0])
	# Lowered music and effects, and a kept voice.
	made = await _story({"duck_music_for_voice": true, "duck_effects_for_voice": true, "keep_voice": true}, true)
	story = made[1]
	voice = story.get_node("Audio/Voice") as AudioStreamPlayer
	check(voice.playing, "The voice plays again")
	await _ui.seconds(34.0 / 60.0)
	check(absf(_duck_db(&"Effects") - linear_to_db(0.5)) < 0.05 and absf(_duck_db(&"Music") - linear_to_db(0.5)) < 0.05,
		"Music and effects are at half while it plays: %.2f %.2f" % [_duck_db(&"Music"), _duck_db(&"Effects")])
	stream = voice.stream
	var beat: String = story.call("snapshot").beat
	var at := voice.get_playback_position()
	await _ui.press(MIDDLE)
	await _ui.frames(2)
	voice = story.get_node("Audio/Voice") as AudioStreamPlayer
	check(story.call("snapshot").beat != beat and story.get_node_or_null("Audio/VoiceLeaving") == null and voice.stream == stream and voice.playing
		and voice.get_playback_position() > at, "With 'keep voice' the voice goes on over a silent next line")
	voice.stop()
	await _ui.seconds(14.0 / 60.0)
	var halfway := _duck_db(&"Effects")
	await _ui.seconds(30.0 / 60.0)
	check(halfway < -0.5 and halfway > -5.5, "Once it ends they come back over the 32 frames: %.2f dB halfway" % halfway)
	check(is_equal_approx(_duck_db(&"Effects"), 0.0), "...all the way: %.2f dB" % _duck_db(&"Effects"))
	await _done(made[0])
	# The character's own switch and volume.
	made = await _story({"speaker_volume_533": 50})
	voice = made[1].get_node("Audio/Voice") as AudioStreamPlayer
	check(voice.playing and absf(voice.volume_linear - 0.5 * made[1].get_node("Audio").voice_percent / 100.0) < 0.01,
		"At volume 50 the character speaks at half: %.3f" % voice.volume_linear)
	await _done(made[0])
	made = await _story({"character_voice_enabled_533": 325})
	voice = made[1].get_node("Audio/Voice") as AudioStreamPlayer
	check(not voice.playing and str(made[1].call("_line").get("voice", "")) != "",
		"With the character's voice off the line is silent")
	await _done(made[0])
	_finished = true
