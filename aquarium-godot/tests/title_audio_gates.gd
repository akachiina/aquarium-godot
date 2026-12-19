extends SceneTree
## SystemVoice START and the title movie's removal before Wait(100,0), from the installed title.bin.

const Title := preload("res://title/title_screen.tscn")
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")

var _failures := 0


func _initialize() -> void:
	await process_frame
	root.size = Vector2i(1280, 720)
	if not FileAccess.file_exists("user://game/system/02069.ogg"):
		printerr("title_audio_gates: install the original game in a disposable profile")
		quit(2)
		return
	await _play("Start", true, true)
	await _play("Extra", true, false)
	await _play("Start", false, false)
	Assets.release()
	print("Title audio gates: ", _failures, " failures")
	quit(int(_failures != 0))


func _play(action: String, enabled: bool, voiced: bool) -> void:
	var label := "%s, voice %s" % [action, enabled]
	var settings_path := "user://title-audio-gates-%d.cfg" % OS.get_process_id()
	var settings := Settings.new(settings_path)
	settings.set_values({"menu_animation_speed": 100, "system_voice_enabled": 545 if enabled else 546})
	var title := Title.instantiate()
	title.cleared = action == "Extra"
	if not _check(title.setup(Assets.new("user://game"), settings), label + ": installed title opens"):
		title.free()
		return
	root.add_child(title)
	var btn := title.get_node("Buttons/" + action) as BaseButton
	var movie := title.get_node("Video").get("_player") as Control
	var voice := title.get_node("TitleVoice") as AudioStreamPlayer
	var select := title.get_node("SelectSound") as AudioStreamPlayer
	var expected := AudioStreamOggVorbis.load_from_file("user://game/system/02069.ogg")
	var request := [false]
	title.opening_requested.connect(func(_extra: bool, _mouse: bool) -> void:
		request[0] = true
		title.cancel_start()) # runtime recovery when the next menu fails to open
	var ready := func() -> bool: return not btn.disabled and bool(movie.call("is_playing"))
	if not _check(await _until(ready), label + ": menu is ready with native WMV playing"):
		title.queue_free()
		return
	var master := AudioServer.get_bus_index(&"Master")
	var capture: AudioEffectCapture
	var slot := -1
	if not enabled: # Isolate the real decoder with no spoken or menu sound.
		settings.set_value("music_volume", 0)
		capture = AudioEffectCapture.new()
		capture.buffer_length = 0.5
		slot = AudioServer.get_bus_effect_count(master)
		AudioServer.add_bus_effect(master, capture)
		movie.call("set_time", 15000, true) # the title opens with several seconds of near silence
		_check(await _until(func() -> bool: return int(movie.call("get_time")) >= 13000, 2500),
			label + ": seek matches the actual opening asset")
		await create_timer(0.23).timeout
		var audible := await _rms(capture)
		print("Title WMV PCM at Music=0: ", audible)
		_check(movie.get("bus") == &"Master" and audible > 0.001 and is_finite(audible),
			label + ": the native clip still plays with the BGM slider at zero")
		_check(is_equal_approx(db_to_linear(float(movie.get("volume_db"))), 255.0 / 256.0),
			label + ": the movie's own volume is the native 0xff level")
	var greeting := voice.stream
	btn.pressed.emit()
	var plays_start := voice.playing and voice.stream != greeting 		and is_equal_approx(voice.stream.get_length(), expected.get_length())
	_check(plays_start == voiced and voice.bus == &"SystemVoice" and (enabled or not voice.playing),
		label + ": only START with voice on plays 02069")
	_check(select.playing and select.bus == &"SystemSound", label + ": keeps the normal confirm SE")
	if not _check(await _until(func() -> bool: return title._opening_hold != null),
			label + ": the authored visual transition reaches the black wait"):
		title.queue_free()
		return
	var stopped := await _until(func() -> bool: return not movie.call("is_playing"), 350)
	_check(stopped and not request[0], label + ": WMV has already stopped within the black wait")
	if capture != null:
		await create_timer(0.17).timeout # discard the PCM queue already sent to the engine
		var quiet := await _rms(capture)
		print("Title hold PCM: ", quiet)
		_check(quiet < 0.0001, label + ": the actual mixer is silent during the black hold")
		AudioServer.remove_bus_effect(master, slot)
	else:
		await create_timer(0.24).timeout
	_check(not movie.call("is_playing") and not request[0], label + ": looping does not restart the film during the wait")
	_check(await _until(func() -> bool: return request[0] and bool(movie.call("is_playing"))),
		label + ": cancel recovery restores the original title movie")
	if not enabled and not btn.disabled:
		# A failed opening can also return on the same tick that stopped the decoder.
		request[0] = false
		btn.pressed.emit()
		_check(await _until(func() -> bool: return title._opening_hold != null), label + ": reaches a second wait")
		if title._opening_hold != null:
			title._finish_opening_hold() # click to skip the bare wait
			await create_timer(0.20).timeout
			_check(await _until(func() -> bool: return request[0] and bool(movie.call("is_playing"))),
				label + ": recovers if cancellation arrives before stop_async has finished")
	title.queue_free()
	await create_timer(0.15).timeout
	DirAccess.remove_absolute(settings_path)


func _rms(tap: AudioEffectCapture) -> float:
	tap.clear_buffer()
	var frames := roundi(AudioServer.get_mix_rate() * 0.16)
	if not await _until(func() -> bool: return tap.get_frames_available() >= frames, 650):
		return INF
	var pcm := tap.get_buffer(frames)
	var sum := 0.0
	for sample: Vector2 in pcm:
		sum += sample.x * sample.x + sample.y * sample.y
	return sqrt(sum / (frames * 2))


func _until(condition: Callable, msec := 6500) -> bool:
	var deadline := Time.get_ticks_msec() + msec
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return condition.call()


func _check(ok: bool, message: String) -> bool:
	if not ok:
		_failures += 1
		printerr("FAIL: ", message)
	return ok
