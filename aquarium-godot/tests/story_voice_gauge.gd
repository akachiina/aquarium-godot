extends SceneTree
## CONFIG 152/153 using original voice data and live backlogs through the viewport.

const Driver := preload("res://tests/ui_driver.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")
const Runner := preload("res://story/story_runner.gd")
const MIDDLE := Vector2(960, 400)
const FILL := Rect2(615, 1058, 184, 8)

var _ui: Driver
var _failures := 0
var _finished := false


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		printerr("Installed game assets are required")
		quit(1)
		return
	root.size = Vector2i(1920, 1080)
	_ui = Driver.new(self)
	await _run()
	check(_finished, "The scenario ran to the final assertion")
	if _failures == 0:
		print("Story voice gauge checks passed")
	quit(int(_failures != 0))


func _reach(story: Control, beat: String) -> bool:
	for attempt in 8:
		if story.call("snapshot").beat == beat:
			return true
		await _ui.press(MIDDLE)
		await _ui.seconds(0.25)
	return false


func _wait_for_voice(audio: Node, clip: String) -> bool:
	var deadline := Time.get_ticks_msec() + 3500
	while Time.get_ticks_msec() < deadline:
		var player := audio.get_node("Voice") as AudioStreamPlayer
		if player.playing and player.stream == audio.get("_voices").get(clip):
			return true
		await _ui.frames(1)
	return false


func _node_hidden(gauge: Control) -> bool:
	return gauge == null or not gauge.visible


func _run() -> void:
	var language := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://voice-gauge-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await _ui.frames(10)
	var settings = app.get("_settings")
	settings.set_values({"ui_language": language, "option_152": 153, "text_speed": 100, "menu_animation_speed": 100})
	var fixture := Runner.new(language)
	fixture.start("aqu_01_01")
	fixture.advance()
	app.call("_start_story", fixture.snapshot(true), "")
	await _ui.seconds(1.35)
	var story := app.get_node_or_null("StoryScreen") as Control
	check(story != null, "The original story runs (%s)" % language)
	if story == null:
		return
	check(story.call("snapshot").beat == "aqu_01_01:0001", "The fixture starts on a silent beat")
	check(story.get_node_or_null("VoiceGauge") == null, "An unvoiced line does not mount a gauge")
	var audio := story.get_node("Audio")
	check(await _reach(story, "aqu_01_01:0002"), "The first voiced beat is reached")
	check(await _wait_for_voice(audio, "20000"), "An installed character voice really plays")
	check(story.get_node_or_null("VoiceGauge") == null, "OFF neither draws nor processes the gauge")
	settings.set_value("option_152", 152)
	await _ui.seconds(0.2)
	check(story.get_node_or_null("VoiceGauge") == null, "Turning it on does not create a gauge halfway through a clip")
	check(await _reach(story, "aqu_01_01:0003"), "The next voiced beat is reached")
	check(await _wait_for_voice(audio, "10000"), "Its next clip actually plays")
	var gauge := story.get_node_or_null("VoiceGauge") as Control
	check(gauge != null, "A new voice activates the enabled gauge")
	if gauge == null:
		app.queue_free()
		await _ui.frames(2)
		_finished = true
		return
	check(Driver.unsized(story).is_empty(), "The gauge does not introduce unsized controls")
	await _ui.seconds(0.25)
	var first := _ui.look(FILL)
	var at: int = gauge.get("_fill_pixels")
	await _ui.seconds(0.75)
	var later: int = gauge.get("_fill_pixels")
	var elapsed: float = audio.voice_fraction()
	check(gauge.visible and later > at and _ui.look(FILL) != first, "The drawn fill moves without input during the voice")
	check(absf(later - elapsed * FILL.size.x) <= 3.0, "Fill follows the actual audio cursor")
	await _ui.drag(MIDDLE, MIDDLE + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.12)
	var backlog := story.get_node("Backlog") as Control
	check(backlog.visible and _node_hidden(gauge), "Opening the backlog hides the gauge after the native fade")
	await _ui.press(MIDDLE, MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.15)
	check(not backlog.visible and gauge.visible and gauge.get("_fill_pixels") >= later, "Backlog returns to the still-running voice")
	# A replay ends on leaving the backlog, even if the original voice had an active gauge.
	await _ui.drag(MIDDLE, MIDDLE + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.12)
	check(backlog.visible and gauge.is_processing(), "A playing voice keeps the covered gauge alive")
	backlog.emit_signal("voice_requested", "20000", -1)
	check(await _wait_for_voice(audio, "20000"), "The voice is replaced while in the backlog")
	await _ui.press(MIDDLE, MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.15)
	check(not audio.voice_playing() and _node_hidden(gauge), "Leaving the backlog fades its replacement voice, not the gauge onto the story")
	audio.play_voice("10000", -1)
	await _ui.seconds(0.65)
	var before_switch: int = gauge.get("_fill_pixels")
	check(await _reach(story, "aqu_01_01:0004"), "Another voiced beat starts")
	check(await _wait_for_voice(audio, "10001"), "Replacement voice plays")
	await _ui.seconds(0.12)
	check(gauge.get("_fill_pixels") < before_switch and gauge.visible, "Replacing the voice resets the displayed cursor")
	await _ui.drag(MIDDLE, MIDDLE + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.15)
	var config_button := backlog.get_node("SystemBar/Row67") as Control
	await _ui.press(config_button.get_global_rect().get_center())
	await _ui.seconds(0.7)
	var config := app.get_node_or_null("ConfigScreen") as Control
	check(config != null and _node_hidden(gauge), "The real CONFIG overlay hides the voice gauge")
	if config != null:
		await _ui.press((config.get_node("%Back") as Control).get_global_rect().get_center())
		await _ui.seconds(0.7)
		check(app.get("_screen") == story, "CONFIG returns to the same running story")
	audio.stop_voice()
	await _ui.seconds(0.15)
	check(_node_hidden(gauge) and not gauge.is_processing(), "The stopped voice lets the gauge retire")
	# Replaying a voice from a backlog cell in the modal state cannot start a new gauge.
	await _ui.drag(MIDDLE, MIDDLE + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.15)
	var voice_y := -1.0
	for entry: Dictionary in backlog.get("_entries"):
		var y: float = entry.top - float(backlog.get("_offset"))
		if not str(entry.voice).is_empty() and y >= 0.0 and y + 30.0 < 1034.0:
			voice_y = y + 30.0
			break
	check(backlog.visible and voice_y >= 0.0, "Backlog offers an actual voiced entry")
	if backlog.visible and voice_y >= 0.0:
		await _ui.press(Vector2(160, voice_y))
		await _ui.seconds(0.15)
		check(audio.voice_playing() and _node_hidden(gauge) and not gauge.is_processing(),
			"A voice replayed from the backlog plays without constructing a new gauge")
		await _ui.press(MIDDLE, MOUSE_BUTTON_RIGHT)
		await _ui.seconds(0.15)
		check(_node_hidden(gauge), "Returning to the story does not create a gauge for that replay")
	settings.set_value("option_152", 153)
	check(_node_hidden(gauge) and not gauge.is_processing(), "OFF schedules no gauge processing")
	app.queue_free()
	await _ui.frames(2)
	_finished = true
