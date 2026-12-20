extends SceneTree
## Synthetic portable streams mounted in a PCK. No original audio is needed.
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const Audio := preload("res://story/story_audio.gd")
const Settings := preload("res://config/settings.gd")
const OWNER := "org.example.audioprobe"
const PREFIX := "res://mod_content/" + OWNER + "/"
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var folder := "user://mod-audio-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(folder)
	DirAccess.make_dir_recursive_absolute(folder.path_join("voice"))
	var pack := PCKPacker.new()
	var pck := folder.path_join("sounds.pck")
	var ok := pack.pck_start(pck) == OK
	for name in ["voice", "effect", "music"]:
		var wav := AudioStreamWAV.new()
		wav.mix_rate = 8000
		wav.format = AudioStreamWAV.FORMAT_8_BITS
		var pcm := PackedByteArray()
		pcm.resize(4000)
		for i in pcm.size():
			pcm[i] = int(12 * sin(TAU * float(i) / 64)) & 255
		wav.data = pcm
		if name == "voice":
			ok = wav.save_to_wav(folder.path_join("voice/tone.wav")) == OK and ok
		if name == "music":
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_end = pcm.size()
		var local := folder.path_join(name + ".res")
		ok = ResourceSaver.save(wav, local) == OK and ok
		ok = pack.add_file(PREFIX + name + ".res", local) == OK and ok
	if not ok or pack.flush() != OK or not ProjectSettings.load_resource_pack(pck, false):
		printerr("Cannot create synthetic media PCK")
		quit(2)
		return
	var fx := {"type":"native_effect", "clip":"effect.res", "volume":40, "wait":true}
	var bgm := {"type":"native_music", "clip":"music.res", "volume":70}
	var line := {"id":0, "type":"line", "text":"Audio", "voice_clip":"voice.res", "presentation":[bgm, fx], "next":1}
	for bad in [["effect.res","voice.res"], ["music.res","../voice.res"], ["music.res","music.res"]]:
		var invalid := line.duplicate(true)
		invalid.presentation[0].clip = bad[0]
		invalid.voice_clip = bad[1]
		_check(not _register("bad", invalid), "reject non-looping BGM, missing/cross-owner or looping voice")
	if not _register("probe", line):
		_check(false, "campaign with audio registered")
		quit(1)
		return
	var runner := Runner.new("en")
	var first := runner.start(OWNER + "/probe/entry")
	var stage := Stage.new()
	var audio := Audio.new()
	for id in ["Voice", "Effect"]:
		var player := AudioStreamPlayer.new()
		player.name = id
		player.bus = &"CharacterVoice" if id == "Voice" else &"Effects"
		audio.add_child(player)
	root.add_child(audio)
	audio.setup(folder, Settings.new(folder.path_join("settings.cfg")))
	audio.prepare([{"voice":first.line.voice, "cues":first.cues}])
	stage.sound_requested.connect(audio.play_effect)
	stage.play(first.cues)
	_check(audio.get_node("Effect").playing and audio.get_node("Effect").stream.resource_path == PREFIX + "effect.res" and
		is_equal_approx(audio.get_node("Effect").volume_linear, 0.4), "real Effects player owns the packaged effect and gain")
	_check(stage.busy(), "finite wait begins")
	stage.advance(30)
	_check(not stage.busy(), "half-second effect releases timeline")
	_check(audio.play_voice(first.line.voice) and audio.get_node("Voice").stream.resource_path == PREFIX + "voice.res",
		"line is voiced through ordinary native player and bus")
	var borrowed := line.duplicate(true)
	borrowed.voice_clip = "original:voice/tone.wav"
	_check(_register("borrowed", borrowed, folder), "installed voice by exact catalogue ID may be borrowed")
	var borrowed_step := Runner.new("en").start(OWNER + "/borrowed/entry")
	audio.prepare([{"voice":borrowed_step.line.voice, "cues":[]}])
	_check(audio.play_voice(borrowed_step.line.voice) and audio.get_node("Voice").stream is AudioStreamWAV,
		"original WAV plays from user installation, not a copy in the PCK")
	borrowed.voice_clip = "original:voice/../tone.wav"
	_check(not _register("unwanted", borrowed, folder), "cannot escape original voice folder")
	_check(audio.set_music(stage.music, -1, stage.music_volume, 0, stage.music_asset) and audio.get_node("Music").playing
		and audio.get_node("Music").stream.resource_path == PREFIX + "music.res", "real Music player begins authored loop")
	_check(not audio.set_music(stage.music, -1, stage.music_volume, 0, stage.music_asset),
		"UI refresh must not restart playing BGM")
	var saved := runner.snapshot(true)
	_check(runner.restore(saved), "audio campaign save is replayable")
	stage.restore(runner.picture())
	_check(stage.music_asset == PREFIX + "music.res" and stage.music_volume == 70, "replay restores BGM asset and level")
	stage.play([{"c":"music_stop","frames":0}])
	audio.set_music(stage.music, -1, stage.music_volume, 0, stage.music_asset)
	_check(not audio.get_node("Music").playing and not stage.state().has("music_asset"), "stop clears playback and optional state")
	audio.stop_voice()
	audio.stop_effects()
	audio.free()
	# Allow the audio mixer to release queued playbacks before exiting.
	await create_timer(0.25).timeout
	for name in ["voice.res","effect.res","music.res","sounds.pck","settings.cfg","voice/tone.wav","voice"]:
		DirAccess.remove_absolute(folder.path_join(name))
	DirAccess.remove_absolute(folder)
	print("Mod story audio: %d failures" % failures)
	quit(int(failures != 0))


func _register(id: String, line: Dictionary, folder := "") -> bool:
	return Campaigns.register(OWNER, id, "Audio", "entry", {"entry":[line, {"id":1, "type":"title"}]}, folder)


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)
