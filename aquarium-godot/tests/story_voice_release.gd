extends SceneTree
## Discrete CVoice release on advancing and on replacing a voice, checked at the mixer.

const Audio := preload("res://story/story_audio.gd")
const Settings := preload("res://config/settings.gd")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/char.dat"):
		print("(skipped: story_voice_release needs an installed game in an isolated profile)")
		quit()
		return

	var settings_path := "user://voice-release-%d.cfg" % OS.get_process_id()
	var settings := Settings.new(settings_path)
	settings.set_values({"character_voice_volume": 43, "speaker_volume_533": 57})
	var audio := Audio.new()
	var voice := AudioStreamPlayer.new()
	voice.name = "Voice"
	voice.bus = &"CharacterVoice"
	audio.add_child(voice)
	root.add_child(audio)
	audio.setup("user://game", settings)
	audio._voices["tone"] = _tone()
	var master := AudioServer.get_bus_index(&"Master")
	var slot := AudioServer.get_bus_effect_count(master)
	var tap := AudioEffectCapture.new()
	tap.buffer_length = 0.5
	AudioServer.add_bus_effect(master, tap)
	AudioServer.add_bus()
	var silent_bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(silent_bus, &"VoiceReleaseTest")
	AudioServer.set_bus_mute(silent_bus, true)

	for overlap: bool in [false, true]:
		settings.set_value("keep_voice", overlap)
		audio.voice_percent = 73
		check(audio.play_voice("tone", 4), "The outgoing voice starts")
		var old: AudioStreamPlayer = audio.get_node("Voice")
		var full := await _rms(tap)
		check(is_equal_approx(old.volume_linear, 0.73 * 0.57) and is_finite(full) and full > 0.02,
			"Script and speaker gains compose before CharacterVoice output")
		var before := get_processed_tweens()
		audio.voice_percent = 86 # The current voice keeps the level it started with.
		audio.end_line_voice()
		if overlap:
			check(audio.get_node("Voice") == old and old.playing, "Keep voice leaves the old player alone on advance")
			check(audio.play_voice("tone", 4, 44), "The replacement voice starts immediately")
			var incoming := audio.get_node("Voice") as AudioStreamPlayer
			check(incoming != old and incoming.playing and incoming.bus == &"CharacterVoice"
				and is_equal_approx(incoming.volume_linear, 0.44 * 0.57), "The incoming voice has its own gain and route")
			# Isolate the tail in the capture without stopping the replacement.
			incoming.bus = &"VoiceReleaseTest"
		var release: Tween
		for tween: Tween in get_processed_tweens():
			if not before.has(tween):
				release = tween
				break
		var label := "replacement" if overlap else "advance"
		check(release != null and old.playing, "%s: the outgoing player stays alive for the release" % label)
		if release == null:
			continue
		release.pause()
		var tick := 0
		for pair: Array in [[1, 62], [3, 43], [6, 20], [9, 6], [11, 1], [12, 0]]:
			release.custom_step((int(pair[0]) - tick) / 60.0 + 0.000001)
			tick = pair[0]
			var expected := float(pair[1]) / 73.0
			var gain := old.volume_linear if is_instance_valid(old) else 0.0
			var measured := await _rms(tap) / full
			check(absf(gain - float(pair[1]) * 0.57 / 100.0) < 0.0001 and absf(measured - expected) < 0.004,
				"%s tick %d: mix ratio %.5f, expected %.5f" % [label, tick, measured, expected])
			print("%s tick %d PCM %.5f/%.5f" % [label, tick, measured, expected])
		check(not is_instance_valid(old), "%s: the tail is gone at tick 12" % label)
		if overlap:
			check(audio.voice_playing(), "Removing the tail doesn't remove or stop the replacement")
		audio.stop_voice()
	check(is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"CharacterVoice"))), 0.43),
		"The fade never changes the CONFIG bus gain")
	audio.queue_free()
	await create_timer(0.12).timeout # Let the mixer release the stopped test players.
	AudioServer.remove_bus(AudioServer.get_bus_index(&"VoiceReleaseTest"))
	AudioServer.remove_bus_effect(master, slot)
	DirAccess.remove_absolute(settings_path)
	if _failures == 0:
		print("Story voice release checks passed")
	quit(int(_failures != 0))


func _tone() -> AudioStreamWAV:
	var sample := AudioStreamWAV.new()
	sample.format = AudioStreamWAV.FORMAT_16_BITS
	sample.mix_rate = 22050
	sample.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sample.loop_end = sample.mix_rate
	var bytes := PackedByteArray()
	bytes.resize(sample.mix_rate * 2)
	for i: int in sample.mix_rate:
		bytes.encode_s16(i * 2, roundi(16384.0 * sin(TAU * 440.0 * i / sample.mix_rate)))
	sample.data = bytes
	return sample


func _rms(tap: AudioEffectCapture) -> float:
	tap.clear_buffer()
	var rate := AudioServer.get_mix_rate()
	var start := roundi(rate * 0.08)
	var length := start + roundi(rate * 0.1) # 44 whole cycles of the 440 Hz test tone
	var deadline := Time.get_ticks_msec() + 3000
	while tap.get_frames_available() < length and Time.get_ticks_msec() < deadline:
		await process_frame
	if tap.get_frames_available() < length:
		return INF
	var frames := tap.get_buffer(length)
	var squares := 0.0
	for i: int in range(start, length):
		squares += frames[i].x * frames[i].x
	return sqrt(squares / (length - start))


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: " + message)
