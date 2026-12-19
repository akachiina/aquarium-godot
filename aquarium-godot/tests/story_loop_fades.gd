extends SceneTree
## The shipped fire and clock loops keep their script gains through start, stop and a restore.

const Audio := preload("res://story/story_audio.gd")
const Commands := preload("res://installation/story_commands.gd")
const Importer := preload("res://installation/story_importer.gd")
const Runner := preload("res://story/story_runner.gd")
const Settings := preload("res://config/settings.gd")
const Stage := preload("res://story/story_stage.gd")

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", why)


func run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	await _check_installed()
	print("Story SE loop fades: %d failures" % failures)
	quit(int(failures != 0))


func _check_installed() -> void:
	var settings := Settings.new("user://se-loop-test.cfg")
	settings.set_value("effects_volume", 43)
	var bus := AudioServer.get_bus_index(&"Effects")
	var gain := AudioServer.get_bus_volume_db(bus)
	var audio := Audio.new()
	var voice := AudioStreamPlayer.new()
	voice.name = "Voice"
	audio.add_child(voice)
	root.add_child(audio)
	audio.setup("user://game", settings)
	var stage := Stage.new()
	stage.loop_requested.connect(audio.play_loop)
	stage.fade_out_requested.connect(audio.fade_out)
	for language: String in ["en", "jp"]:
		var fire := _cue(language, "aqu_01_01", "loop", "fire02#")
		var stop := _cue(language, "aqu_01_01", "loop_stop", "")
		var clock := _cue(language, "aqu_01_02", "loop", "watch014#")
		check(fire.get("from") == 0 and fire.get("volume") == 60 and fire.get("frames") == 60,
			"%s: the actual opening imports the fire's 60-tick 0→60 envelope" % language)
		check(clock.get("volume") == 40 and clock.get("frames") == 0,
			"%s: the next chapter imports the immediate clock at 40, not full level" % language)
		if fire.is_empty() or stop.is_empty() or clock.is_empty():
			continue
		audio.prepare([{"cues": [fire, clock]}])
		stage.play([fire])
		_sync(stage, audio)
		var player := audio.get_node("Loop1") as AudioStreamPlayer
		check(player.playing and player.bus == &"Effects" and player.volume_linear == 0.0, "The real fire starts on Effects from silence")
		var coming: Tween = audio._fades.get(1)
		check(coming != null, "A live ingress keeps the loop's fade active")
		coming.pause()
		await create_timer(0.06).timeout # allow Dummy to start the Ogg before stepping or stopping it
		_curve(coming, player, [3, 15, 33, 60], "SEFadePlay")
		var saved: Dictionary = stage.state()
		stage.play([clock])
		_sync(stage, audio)
		check(stage.loops.get(1) == "fire02#" and is_equal_approx(player.volume_linear, 0.6), "Native ignores ordinary FadePlay onto a saved active channel")
		stage.play([stop])
		_sync(stage, audio)
		var leaving: Tween = audio._fading_out.get(1)
		check(leaving != null and player.playing and stage.loops.is_empty(), "SEFadeOut lets the released channel tail drain")
		if leaving != null:
			leaving.pause()
			_curve(leaving, player, [34, 16, 4, 0], "SEFadeOut")
		check(not player.playing, "The old loop stops exactly at the fade endpoint")
		stage.play([fire])
		var interrupted: Tween = audio._fades[1]
		interrupted.pause()
		await create_timer(0.06).timeout
		stage.restore(saved)
		audio.set_loops(stage.loops, stage.loop_levels, true)
		check(player.playing and is_equal_approx(player.volume_linear, 0.6) and not audio._fades.has(1),
			"Restoring a checkpoint applies the persistent level without replaying the ingress")
		var save := {"version": 2, "scene": "aqu_01_01", "beat": "aqu_01_01:0000", "text_complete": true,
			"flags": {}, "entry": saved, "history": [], "choices": []}
		check(Runner._normalized(save).get("entry", {}).get("loop_levels") == {1: 60},
			"The persisted runner retains the loop level in the v2 save format")
		await create_timer(0.06).timeout
		stage.play([Commands.cue(0x21F, [1]), clock])
		_sync(stage, audio)
		check(player.playing and is_equal_approx(player.volume_linear, 0.4),
			"The clock replaces the freed channel at 40% without an ingress tween")
		await create_timer(0.06).timeout
		stage.play([Commands.cue(0x21F, [1])])
		_sync(stage, audio)
		check(not player.playing and AudioServer.get_bus_volume_db(bus) == gain,
			"A hard stop removes the loop without modifying CONFIG's Effects volume")
	await create_timer(0.13).timeout
	audio.free()
	DirAccess.remove_absolute("user://se-loop-test.cfg")


func _cue(language: String, chapter: String, kind: String, name: String) -> Dictionary:
	var result := Importer.build_scene("user://game", language, chapter)
	if result.ok:
		for node: Dictionary in result.manifest.nodes:
			for cue: Dictionary in node.cues + node.get("after", []):
				if cue.c == kind and str(cue.get("name", "")) == name:
					return cue
	check(false, "%s %s %s %s exists" % [language, chapter, kind, name])
	return {}


func _sync(stage: RefCounted, audio: Node) -> void:
	audio.set_loops(stage.loops, stage.loop_levels)


func _curve(tween: Tween, player: AudioStreamPlayer, levels: Array, label: String) -> void:
	for i in levels.size():
		tween.custom_step(0.250001)
		check(absf(player.volume_linear - float(levels[i]) / 100.0) < 0.0001,
			"%s tick %d: expected %d%%, got %.4f" % [label, 15 * (i + 1), levels[i], player.volume_linear * 100.0])
