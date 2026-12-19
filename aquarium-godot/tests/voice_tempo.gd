extends SceneTree
## Check the mixed PCM, not just pitch_scale: two simultaneous playback speeds should
## sound like the same note. The shared voice bus must not pitch-shift the preview twice.

const Tempo := preload("res://presentation/voice_tempo.gd")
const RATE := 44100
const HZ := 440.0
var _failed := false
var _finished := false


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _tone() -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(2 * RATE * 2)
	for i in 2 * RATE:
		data.encode_s16(i * 2, roundi(6000.0 * sin(TAU * i * HZ / RATE)))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = data
	return stream


func _mixed_frequency(capture: AudioEffectCapture, rate: int) -> float:
	var frames := capture.get_buffer(capture.get_frames_available())
	var start := floori(rate * 0.12) # exclude the FFT's startup window
	var end := mini(frames.size(), floori(rate * 0.32))
	if end <= start:
		return 0.0
	var crossings := 0
	for i in range(start + 1, end):
		if frames[i - 1].x < 0.0 and frames[i].x >= 0.0:
			crossings += 1
	return float(crossings * rate) / (end - start)


func _run() -> void:
	await _measure()
	check(_finished, "The audio mixer test reached the end")
	if not _failed:
		print("Voice tempo mixer checks passed")
	quit(1 if _failed else 0)


func _measure() -> void:
	var destination := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(destination, &"TempoTestDestination")
	var count := AudioServer.bus_count
	var stream := _tone()
	var players: Array[AudioStreamPlayer] = []
	var captures: Array[AudioEffectCapture] = []
	for setting: int in [50, 100]:
		var player := AudioStreamPlayer.new()
		players.append(player)
		player.stream = stream
		player.bus = &"TempoTestDestination"
		root.add_child(player)
		if setting == 100: # CONFIG also clears its preview when the sample ends
			player.finished.connect(Tempo.clear.bind(player))
		Tempo.apply(player, 0)
		check(player.bus == &"TempoTestDestination" and AudioServer.bus_count == count + players.size() - 1,
			"The default speed does not allocate a bus")
		Tempo.apply(player, setting)
		var bus := AudioServer.get_bus_index(player.bus)
		check(AudioServer.get_bus_send(bus) == &"TempoTestDestination", "The original volume bus stays in the path")
		var tap := AudioEffectCapture.new()
		tap.buffer_length = 2.0
		captures.append(tap)
		AudioServer.add_bus_effect(bus, tap)
	for player: AudioStreamPlayer in players:
		player.play()
	check(players[0].bus != players[1].bus and AudioServer.get_bus_effect_count(destination) == 0,
		"Concurrent preview, story or fading voice filters do not stack on the shared bus")
	var rate := int(AudioServer.get_mix_rate())
	var deadline := Time.get_ticks_msec() + 3500
	while captures[1].get_frames_available() < rate * 0.36 and Time.get_ticks_msec() < deadline:
		await process_frame
	var first := players[0].get_playback_position()
	var second := players[1].get_playback_position()
	check(first > 0.0 and second > first * 1.35 and second < first * 1.7, "The voice clock follows the source at 2x and 3x")
	for tap: AudioEffectCapture in captures:
		var hz := _mixed_frequency(tap, rate)
		check(absf(hz - HZ) < 10.0, "The faster sample keeps its 440 Hz pitch (%.1f Hz)" % hz)
	while AudioServer.bus_count != count and Time.get_ticks_msec() < deadline: # finished is delivered on the main thread
		await process_frame
	check(AudioServer.bus_count == count and players[0].bus == &"TempoTestDestination", "Finishing releases the private sends")
	Tempo.apply(players[0], 50)
	Tempo.clear(players[0])
	check(AudioServer.bus_count == count, "Stopping a preview releases its send")
	Tempo.apply(players[0], 50)
	for player: AudioStreamPlayer in players:
		player.free()
	check(AudioServer.bus_count == count, "Leaving the screen releases its send")
	AudioServer.remove_bus(destination)
	_finished = true
