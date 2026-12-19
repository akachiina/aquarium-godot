extends SceneTree
## Music level (BGMFade), WaitBGM, the voice level and ShowMenu/HideMenu: what the importer makes of them and what the stage does.

const Commands := preload("res://installation/story_commands.gd")
const Stage := preload("res://story/story_stage.gd")

const Samples := preload("res://presentation/story_sample.gd")
const Importer := preload("res://installation/story_importer.gd")
const Settings := preload("res://config/settings.gd")
const Audio := preload("res://story/story_audio.gd")

var _failures := 0
var _played_installed := false
var _played_music := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check_importer()
	_check_samples()
	_check_stage()
	if FileAccess.file_exists("user://game/config/char.dat"):
		await _check_installed_samples()
		check(_played_installed, "Installed audio checks reached the end")
		await _check_installed_music()
		check(_played_music, "Installed music checks reached the end")
	if _failures == 0:
		print("Story audio cue checks passed")
	quit(1 if _failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _check_importer() -> void:
	check(Commands.cue(0x20B, [15, 50, 0, 100, 0]) == {"c": "music", "track": 15, "volume": 50},
		"BGMPlay imports an explicit nondefault script volume")
	check(Commands.cue(0x20B, [15, 100, 0, 100, 0]) == {"c": "music", "track": 15},
		"Ordinary BGMPlay keeps the default cue shape")
	var fade: Variant = Commands.cue(0x20E, [100, 60])
	check(fade is Dictionary and fade.c == "music_volume" and fade.volume == 60 and fade.frames == 60, "BGMFade(100, 60) fades to 60 over 60 frames")
	for pair: Array in [[0, 0], [1, 1], [20, 12], [100, 60], [200, 120]]:
		check(Commands.cue(0x20D, [pair[0]]) == {"c": "music_stop", "frames": pair[1]}, "BGMFadeOut duration %d" % pair[0])
	var wait: Variant = Commands.cue(0x215, [-1, 0])
	check(wait is Dictionary and wait.c == "wait_music", "WaitBGM(-1) waits for the music")
	var voice: Variant = Commands.cue(0x228, [70])
	check(voice is Dictionary and voice.c == "voice_volume" and voice.volume == 70, "SetVoiceVolume(70)")
	check(Commands.cue(0x16, []).on and not Commands.cue(0x17, []).on, "ShowMenu and HideMenu")


func _check_stage() -> void:
	var stage := Stage.new()
	stage.play([{"c": "music", "track": 3}, {"c": "music_volume", "frames": 0, "volume": 60}, {"c": "voice_volume", "volume": 40}])
	check(stage.music_volume == 60 and stage.voice_volume == 40, "The levels are kept")
	var state: Dictionary = stage.state()
	check(state.music_volume == 60 and state.voice_volume == 40, "The levels are part of the state")
	stage.play([{"c": "music", "track": 4}])
	check(stage.music_volume == 100 and stage.voice_volume == 40, "A new track returns the music to 100; the voice level stays")
	var plain := Stage.new()
	check(not plain.state().has("music_volume"), "The default level is left out of the state")
	var waiting := Stage.new()
	waiting.play([{"c": "music", "track": 1}, {"c": "music_stop", "frames": 120}, {"c": "wait_music"}, {"c": "window", "open": true}])
	check(waiting.busy(), "WaitBGM holds the timeline while the music fades out")
	waiting.advance(119.0)
	check(waiting.busy() and not waiting.window, "…until the fade ends")
	waiting.advance(2.0)
	check(not waiting.busy() and waiting.window, "…and the timeline goes on after it")
	var none := Stage.new()
	none.play([{"c": "wait_music"}, {"c": "window", "open": true}])
	check(not none.busy() and none.window, "WaitBGM with no music does not wait")


## Odd-length mono 8-bit PCM with no final pad, as in some original effects.
func _wave(path: String, samples: int) -> void:
	var data := ("524946460000000057415645666d74201000000001000100225600002256000001000800"
		+ "6461746100000000").hex_decode()
	data.resize(44 + samples)
	data.encode_u32(4, data.size() - 8)
	data.encode_u32(40, samples)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(data)


func _check_samples() -> void:
	var root_path := "user://audio-cues-%d" % OS.get_process_id()
	for folder: String in ["se", "voice"]:
		DirAccess.make_dir_recursive_absolute(root_path.path_join(folder))
	var effect_file := root_path.path_join("voice/hit.wav")
	var voice_file := root_path.path_join("se/chime.wav")
	_wave(effect_file, 2207)
	_wave(voice_file, 4411)
	var original_hash := FileAccess.get_sha256(effect_file)
	var old_root := Commands.sound_root
	Commands.sound_root = root_path
	var effect: Dictionary = Commands.cue(0x218, ["hit", 80, 0, 100, 1, 0])
	check(effect == {"c": "sound", "name": "hit", "frames": 7, "wait": true, "volume": 80},
		"A blocking SE can use a voice archive sample, without becoming a dialogue voice")
	var stage := Stage.new()
	var events: Array = []
	stage.sound_requested.connect(func(sample: String, level: int) -> void: events.append([sample, level]))
	stage.play([effect, {"c": "window", "open": true}])
	stage.advance(6)
	check(stage.busy() and not stage.window and events == [["hit", 80]], "SE waits for its own length at its script level")
	stage.advance(1)
	check(not stage.busy() and stage.window, "The next cue starts as soon as the effect ends")
	var voice: Dictionary = Commands.cue(0x225, [1, "Chime", 0])
	stage.script_voice_requested.connect(func(sample: String, character: int, level: int) -> void:
		events.append([sample, character, level]))
	stage.play([{"c": "voice_volume", "volume": 70}, voice, {"c": "wait_sound"}])
	check(not stage.busy() and events.back() == ["chime", 1, 70], "VoicePlay uses its character and level, but WaitSE does not wait for it")
	Commands.sound_root = root_path.path_join("missing")
	check(Commands.sound_frames("hit") == 0, "Sound lengths do not leak between installations")
	Commands.sound_root = old_root
	var chime := Samples.load_sample(root_path, "Chime", true) as AudioStreamWAV
	check(chime != null and chime.data.size() == 4411 and chime.mix_rate == 22050,
		"The voice can use a sample from se without losing its final PCM byte")
	check(FileAccess.get_sha256(effect_file) == original_hash, "The installed WAV stays byte-for-byte unchanged")
	for path: String in [effect_file, voice_file, root_path.path_join("se"), root_path.path_join("voice"), root_path]:
		DirAccess.remove_absolute(path)



## Exercise the imported story, its actual streams, the audio buses and the current voice player.
func _check_installed_samples() -> void:
	var result := Importer.build_scene("user://game", "jp", "aqu_02_04")
	check(result.ok, "The scene with both kinds of off-archive samples imports")
	if not result.ok:
		return
	var se := {}
	var voice := {}
	for node: Dictionary in result.manifest.nodes:
		for cue: Dictionary in node.cues + node.get("after", []):
			if cue.c == "sound" and cue.name == "30002":
				se = cue
			if cue.c == "voice":
				voice = cue
	check(not se.is_empty() and not voice.is_empty(), "The installed scene uses an effect from voice/ and a voice from se/")
	if se.is_empty() or voice.is_empty():
		return
	var settings := Settings.new("user://audio-test-%d.cfg" % OS.get_process_id())
	var audio := Audio.new()
	for pair: Array in [["Voice", &"CharacterVoice"], ["Effect", &"Effects"]]:
		var player := AudioStreamPlayer.new()
		player.name = pair[0]
		player.bus = pair[1]
		audio.add_child(player)
	root.add_child(audio)
	audio.setup("user://game", settings)
	var stage := Stage.new()
	stage.sound_requested.connect(audio.play_effect)
	stage.script_voice_requested.connect(audio.play_voice)
	audio.prepare([{"cues": [se, voice]}])
	stage.play([se])
	var effect: AudioStreamPlayer = audio.get_node("Effect")
	check(stage.busy() and effect.playing and effect.bus == &"Effects"
		and is_equal_approx(effect.volume_linear, 0.8), "The actual SE holds the stage and plays on Effects at 80%")
	if effect.stream != null:
		check(int(se.frames) == ceili(effect.stream.get_length() * 60.0), "The importer and player use the same duration")
	stage.complete()
	stage.play([{"c": "voice_volume", "volume": 70}, voice])
	var spoken: AudioStreamPlayer = audio.get_node("Voice")
	check(spoken.playing and spoken.bus == &"CharacterVoice" and is_equal_approx(spoken.volume_linear, 0.7),
		"The transition voice plays on the character bus at the current voice level")
	audio.play_voice("", -1)
	check(audio.get_node("Voice") == spoken and spoken.playing, "A following line without its own voice does not replace the scripted voice")
	await create_timer(0.1).timeout # let the audio server mix the one-shots before stopping them
	settings.set_value("voice_speed", 50)
	stage.play([voice])
	var faster: AudioStreamPlayer = audio.get_node("Voice")
	var routed := AudioServer.get_bus_index(faster.bus)
	check(faster.playing and faster.pitch_scale == 2.0 and routed >= 0 and
		AudioServer.get_bus_send(routed) == &"CharacterVoice", "The faster story voice still follows CharacterVoice volume")
	stage.play([voice])
	var overlap: AudioStreamPlayer = audio.get_node("Voice")
	check(overlap.bus != faster.bus and faster.playing, "The fading voice keeps its own pitch correction")
	audio.stop_voice()
	settings.set_value("character_voice_enabled_530", 325)
	stage.play([voice])
	check(not audio.voice_playing(), "Muting the scripted character mutes its transition voice")
	audio.stop_effects()
	await _check_direction(audio, settings)
	if is_instance_valid(spoken):
		spoken.stream = null
	effect.stream = null
	await create_timer(0.5).timeout # release Godot's deferred playbacks before quitting
	audio.free()
	DirAccess.remove_absolute("user://audio-test-%d.cfg" % OS.get_process_id())
	_played_installed = true



## The original only links a speaker to stands named by char.dat's eight expression indices.
## None are set in the shipped PC edition. Do not assume that a voice group is a stand ID.
func _check_direction(audio: Node, settings: Settings) -> void:
	var chars := preload("res://config/button_table.gd").new().load_table("user://game/config/char.dat")
	check(chars.ok and chars.rows.size() == 6, "The installed character table can be checked")
	if not chars.ok:
		return
	for row: Array in chars.rows:
		check(row.size() == 13 and row.slice(5).all(func(index: Variant) -> bool: return index == -1),
			"Recheck voice direction if an edition supplies character-to-stand mappings")
	settings.set_values({"voice_speed": 0, "character_voice_enabled_530": 324})
	audio.prepare([{"voice": "00546", "cues": []}])
	var bus := AudioServer.get_bus_index(&"CharacterVoice")
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 1.0
	var slot := AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus, tap)
	for enabled: bool in [false, true]:
		settings.set_value("voice_direction", enabled)
		tap.clear_buffer()
		audio.play_voice("00546", 1)
		var deadline := Time.get_ticks_msec() + 3000
		var frames := int(AudioServer.get_mix_rate() * 0.35)
		while tap.get_frames_available() < frames and Time.get_ticks_msec() < deadline:
			await process_frame
		var pcm := tap.get_buffer(tap.get_frames_available())
		var peak := 0.0
		var difference := 0.0
		for pair: Vector2 in pcm:
			peak = maxf(peak, absf(pair.x))
			difference = maxf(difference, absf(pair.x - pair.y))
		check(peak > 0.001 and difference < 0.0001,
			"The unassigned mono voice stays centered with direction %s (peak %.4f, difference %.4f)" % [enabled, peak, difference])
		audio.stop_voice()
	AudioServer.remove_bus_effect(bus, slot)


## Imported EN/JP fades, the real music player, and the wait's discrete 60 Hz clock.
func _check_installed_music() -> void:
	var settings_path := "user://audio-music-test-%d.cfg" % OS.get_process_id()
	var audio := Audio.new()
	var voice := AudioStreamPlayer.new()
	voice.name = "Voice"
	audio.add_child(voice)
	root.add_child(audio)
	var settings := Settings.new(settings_path)
	settings.set_value("music_volume", 43)
	audio.setup("user://game", settings)
	var player := audio.get_node("Music") as AudioStreamPlayer
	var channel := Stage.MUSIC_CHANNEL
	var stage := Stage.new()
	stage.fade_out_requested.connect(audio.fade_out)
	stage.music_volume_requested.connect(audio.fade_music_volume)
	stage.music_fade_play_requested.connect(audio.set_music)
	var music_bus := AudioServer.get_bus_index(&"Music")
	var global_db := AudioServer.get_bus_volume_db(music_bus)
	for language: String in ["jp", "en"]:
		var scene := Importer.build_scene("user://game", language, "aqu_03_13")
		var exit_cues: Array = []
		if scene.ok:
			for node: Dictionary in scene.manifest.nodes:
				if node.get("id", "") == "aqu_03_13:0004":
					exit_cues = (node.cues + node.get("after", [])).filter(
						func(cue: Dictionary) -> bool: return cue.c in ["music_stop", "wait_music"])
					break
		check(exit_cues == [{"c": "music_stop", "frames": 60}, {"c": "wait_music"}],
			"%s: the original BGMFadeOut/WaitBGM pair imports" % language)
		if exit_cues.size() != 2:
			continue
		stage.play([{"c": "music", "track": 0}])
		audio.set_music(stage.music)
		await create_timer(0.06).timeout # let the mixer start the stream before a manual tween stop
		check(player.playing and player.bus == &"Music", "%s: the installed BGM plays on Music" % language)
		var level := player.volume_linear
		stage.play(exit_cues)
		audio.set_music(stage.music)
		var out: Tween = audio._fading_out.get(channel)
		check(out != null and stage.busy() and player.playing, "%s: WaitBGM holds while the outgoing track plays" % language)
		if out == null:
			stage.complete()
			continue
		out.pause()
		var previous := 0
		for pair: Array in [[1, 97], [15, 57], [30, 26], [45, 7], [59, 1], [60, 0]]:
			var ticks := int(pair[0]) - previous
			previous = pair[0]
			stage.advance(ticks)
			out.custom_step(ticks / 60.0 + 0.000001)
			check(absf(player.volume_linear - level * float(pair[1]) / 100.0) < 0.0001,
				"%s: engine tick %d gives %d%% (observed %.1f%%)" % [language, pair[0], pair[1], 100.0 * player.volume_linear / level])
			check(stage.busy() == (pair[0] < 60) and player.playing == (pair[0] < 60),
				"%s: player and wait finish at tick 60, not tick %d" % [language, pair[0]])
		check(stage.state().music == -1 and not audio._fading_out.has(channel), "%s: the final snapshot is stopped and clears the fade" % language)
		stage.restore(stage.state())
		audio.set_music(stage.music)
		check(not player.playing, "%s: a stopped snapshot doesn't revive the faded track" % language)
		await _check_ending_music(stage, audio, player, scene.manifest.nodes, language)
		await _check_plain_music(stage, audio, player, language)

	for duration: int in [0, 1]:
		stage.play([{"c": "music", "track": 0}])
		audio.set_music(stage.music)
		await create_timer(0.06).timeout
		stage.play([Commands.cue(0x20D, [duration]), Commands.cue(0x215, [-1, 0])])
		audio.set_music(stage.music)
		check(stage.busy() == (duration == 1) and player.playing == (duration == 1),
			"Duration %d stops immediately or holds for one tick" % duration)
		if duration == 1:
			var one_tick: Tween = audio._fading_out[channel]
			one_tick.pause()
			stage.advance(1)
			one_tick.custom_step(1.001 / 60.0)
		check(not stage.busy() and not player.playing, "Duration %d leaves no longer wait or playing track" % duration)
		stage.play([Commands.cue(0x20C, [0, duration, 26, 5, 0, 100, 0])])
		audio.set_music(stage.music)
		audio.set_music_volume(stage.music_volume)
		check(player.playing and absf(player.volume_linear - (0.05 if duration else 0.26)) < 0.0001,
			"FadePlay duration %d selects the correct initial level" % duration)
		if duration == 1:
			var one_tick: Tween = audio._music_tween
			one_tick.pause()
			one_tick.custom_step(1.001 / 60.0)
		check(absf(player.volume_linear - 0.26) < 0.0001, "FadePlay duration %d reaches its own target" % duration)
		await create_timer(0.06).timeout
		audio.set_music(-1)

	# Two different script commands must not write competing levels to the same outgoing player.
	audio.set_music(0)
	audio.set_music_volume(60)
	await create_timer(0.06).timeout
	audio.fade_music_volume(26, 1.0)
	_check_music_ramp(audio._music_tween, player, 60, [46, 35, 29, 26], "BGMFade lowering a playing track")
	audio.set_music_volume(60)
	audio.fade_music_volume(80, 1.0)
	var level_fade := audio._music_tween
	audio.fade_out(channel, 1.0)
	var out: Tween = audio._fading_out.get(channel)
	out.pause()
	check(not level_fade.is_valid(), "BGMFadeOut supersedes the older BGMFade of that track")
	audio.fade_music_volume(90, 0.0)
	audio.set_music_volume(95)
	out.custom_step(0.5)
	check(absf(player.volume_linear - 0.16) < 0.0001, "The fade starts from 60%, not an earlier or later level")
	audio.set_music(0)
	check(player.playing and not out.is_valid() and is_equal_approx(player.volume_linear, 1.0),
		"Starting the same BGM resets its level and cancels the previous track's stop")
	await create_timer(0.06).timeout
	audio.fade_out(channel, 1.0)
	var next_out: Tween = audio._fading_out.get(channel)
	audio.set_music(1)
	check(player.playing and not next_out.is_valid(), "Switching to a different BGM cancels the previous track's stop")
	await create_timer(0.06).timeout
	audio.set_music(-1)
	check(not player.playing and AudioServer.get_bus_volume_db(music_bus) == global_db,
		"Stopping leaves the user's Music bus level alone")
	player.stream = null
	await create_timer(0.1).timeout
	audio.free()
	DirAccess.remove_absolute(settings_path)
	_played_music = true


func _check_plain_music(stage: RefCounted, audio: Node, player: AudioStreamPlayer, language: String) -> void:
	var scene := Importer.build_scene("user://game", language, "aqu_02_11")
	var starts := {}
	if scene.ok:
		for node: Dictionary in scene.manifest.nodes:
			for cue: Dictionary in node.cues + node.get("after", []):
				if cue.c == "music" and cue.track == 15:
					starts[node.id] = cue
	var first: Dictionary = starts.get("aqu_02_11:0101", {})
	var quieter: Dictionary = starts.get("aqu_02_11:0103", {})
	check(first == {"c": "music", "track": 15} and quieter == {"c": "music", "track": 15, "volume": 50},
		"%s: the scene orders the 100%% and 50%% starts of the same track" % language)
	if first.is_empty() or quieter.is_empty():
		return
	var sync := func() -> void:
		audio.set_music(stage.music, -1, stage.music_volume)
		audio.set_music_volume(stage.music_volume)

	stage.play([first])
	sync.call()
	await create_timer(0.06).timeout
	var stream := player.stream
	stage.play([quieter])
	sync.call()
	check(player.playing and player.stream == stream and stage.music_volume == 100
		and is_equal_approx(player.volume_linear, audio._music_base),
		"%s: normal progression leaves the same nonzero track and its gain alone" % language)

	stage.play([{"c": "music_stop", "frames": 0}])
	sync.call()
	stage.play([quieter])
	sync.call()
	check(player.playing and stage.music == 15 and stage.music_volume == 50 and audio._music_tween == null
		and is_equal_approx(player.volume_linear, audio._music_base * 0.5),
		"%s: when the track is not already active its initial level is half its table gain" % language)
	var saved: Dictionary = stage.state()
	check(saved.get("music_volume") == 50, "%s: the existing state stores the music level" % language)
	await create_timer(0.06).timeout
	audio.set_music(-1)
	stage.restore(saved)
	sync.call()
	check(player.playing and is_equal_approx(player.volume_linear, audio._music_base * 0.5)
		and audio._music_tween == null,
		"%s: a restored player starts at its saved level without a fade" % language)
	await create_timer(0.06).timeout
	audio.set_music(-1)


func _check_ending_music(stage: RefCounted, audio: Node, player: AudioStreamPlayer, nodes: Array, language: String) -> void:
	var opening := {}
	var increase := {}
	var last := {}
	for node: Dictionary in nodes:
		for cue: Dictionary in node.cues + node.get("after", []):
			if cue.c == "music" and cue.track == 17:
				opening = cue
			if cue.c == "music_volume" and cue.volume == 60:
				increase = cue
			if cue.c == "music_volume" and cue.volume == 100:
				last = cue
	check(opening.get("from") == 5 and opening.get("volume") == 26 and opening.get("frames") == 60,
		"%s: the original BGMFadePlay starts from 5%% and aims at 26%% in 60 ticks" % language)
	check(not increase.is_empty() and not last.is_empty(), "%s: both original BGMFade increases import" % language)
	if opening.is_empty() or increase.is_empty() or last.is_empty():
		return
	stage.play([opening])
	audio.set_music(stage.music)
	audio.set_music_volume(stage.music_volume)
	check(player.playing and absf(player.volume_linear - 0.05) < 0.0001, "%s: the new track is audible at 5%%, not full level" % language)
	var fade: Tween = audio._music_tween
	check(fade != null and fade.is_valid(), "%s: screen-state sync preserves the incoming ramp" % language)
	if fade != null and fade.is_valid():
		fade.pause()
		await create_timer(0.06).timeout
		_check_music_ramp(fade, player, 60, [6, 10, 16, 26], "%s: FadePlay" % language)
		# The original does not restart the active track with a nonzero target.
		var stream := player.stream
		stage.play([opening])
		check(player.stream == stream and absf(player.volume_linear - 0.26) < 0.0001,
			"%s: repeating FadePlay does not restart the same track" % language)
	else:
		await create_timer(0.06).timeout
	var saved: Dictionary = stage.state()
	stage.play([increase])
	fade = audio._music_tween
	if fade != null:
		_check_music_ramp(fade, player, 60, [28, 34, 45, 60], "%s: 26 to 60" % language)
	stage.play([last])
	fade = audio._music_tween
	if fade != null:
		_check_music_ramp(fade, player, 48, [62, 70, 82, 100], "%s: 60 to 100" % language)
	audio.set_music(-1)
	stage.restore(saved)
	audio.set_music(stage.music)
	audio.set_music_volume(stage.music_volume)
	check(player.playing and absf(player.volume_linear - 0.26) < 0.0001 and audio._music_tween == null,
		"%s: restoring the snapshot uses the reached target and doesn't replay the onset" % language)
	await create_timer(0.06).timeout
	audio.set_music(-1)


func _check_music_ramp(fade: Tween, player: AudioStreamPlayer, frames: int, expected: Array, label: String) -> void:
	fade.pause()
	for i in expected.size():
		fade.custom_step(frames / 240.0 + 0.000001)
		check(absf(player.volume_linear - float(expected[i]) / 100.0) < 0.0001,
			"%s tick %d: expected %d%%, got %.1f%%" % [label, (i + 1) * frames / 4, expected[i], player.volume_linear * 100.0])
