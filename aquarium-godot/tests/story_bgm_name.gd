extends SceneTree
## The story's MUSIC name follows live playback and the original menu lifetimes.

const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Story := preload("res://story/story_screen.tscn")
const Saves := preload("res://story/story_saves.gd")
const DisplayName := preload("res://story/story_bgm_name.gd")
const Runner := preload("res://story/story_runner.gd")
const Visuals := preload("res://story/story_visuals.gd")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", message)


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/bgm.dat"):
		printerr("story_bgm_name: requires the installed game")
		quit(2)
		return
	var settings := Settings.new("user://story-bgm-name-test.cfg")
	settings.set_values({"option_156": 157, "ui_language": "en"})
	var story := Story.instantiate()
	if not story.setup(Assets.new("user://game"), settings, "jp", Saves.new("user://bgm-name-saves"), "en"):
		story.free()
		quit(2)
		return
	root.add_child(story)
	await process_frame
	story.set_process(false)
	story._stage.play([{"c": "music", "track": 15}])
	story._refresh_stage()
	_check(not story.has_node("BgmName"), "the disabled option creates no name")
	story.set_config_overlay(true)
	settings.set_value("option_156", 156)
	var name := story.get_node_or_null("BgmName") as DisplayName
	_check(name != null and name.visible, "CONFIG shows the name of the already playing track when turned on")
	if name == null:
		story.queue_free()
		await process_frame
		quit(1)
		return
	_check(not name._transient and name._track == 15 and name._right == 1871, "native track and margin, pinned in CONFIG")
	var english := str(name._titles[15])
	settings.set_value("ui_language", "jp")
	_check(english != str(name._titles[15]) and story._ui_language == "en",
		"the pinned name follows the language while CONFIG is still open")
	story.reload_interface_language("jp")
	_check(english != str(name._titles[15]) and not name._titles[15].is_empty(), "only the displayed track name follows CONFIG language")
	story.set_config_overlay(false)
	_check(not name.visible, "leaving CONFIG clears its pinned name")

	story._stage.play([{"c": "music", "track": 3, "volume": 80, "from": 25, "frames": 12}])
	story._refresh_stage()
	_check(name.visible and name._transient and name._track == 3, "a real BGM fade play shows the new track")
	_check(DisplayName.slide_pixels(0, 8) == 0 and DisplayName.slide_pixels(4, 8) == 23
		and DisplayName.slide_pixels(8, 8) == 32, "the native eight-tick slide eases out")
	_check(DisplayName.bob_pixels(31) == 0 and DisplayName.bob_pixels(35) == 3
		and DisplayName.bob_pixels(68) == 0, "the note bobs without moving the title")
	for i in 160:
		name._process(1.0 / 60.0)
	_check(name.visible, "the music name is still shown at 160 ticks")
	name._process(1.0 / 60.0)
	_check(not name.visible, "the next tick clears the transient name")
	for mode in ["auto_speed", "skip_speed"]:
		story._set_speed_mode(mode)
		for track in [5, 15]:
			story._stage.play([{"c": "music", "track": track}])
			story._refresh_stage()
			_check(name.visible and name._track == track and name._ticks == 0,
				"a genuine track change replaces the name even in " + mode)
			name._process(1.0 / 60.0)
			story._refresh_stage()
			_check(name._ticks == 1, "syncing an active track must not restart the animation")
		story._stage.play([{"c": "music_stop"}])
		story._refresh_stage()
		_check(story.get_node("Audio").playing_music_track() < 0 and name.visible and name._track == 15,
			"stopping the music does not cancel its independently timed name")
	story._set_speed_mode("")
	story._stage.play([{"c": "music", "track": 3}])
	story._refresh_stage()
	story.set_save_menu_overlay(true)
	_check(name.visible and not name._transient, "LOAD pins the playing track")
	settings.set_value("option_156", 157)
	_check(not name.visible, "disabling the option removes the pinned name immediately")
	story.set_save_menu_overlay(false)
	settings.set_value("option_156", 156)
	var runner := Runner.new("jp")
	var step := runner.start()
	for index in 40:
		step = runner.advance()
	_check(step.kind == "line" and step.line.id == "aqu_01_01:0040", "the installed graph reaches the beat before the first track")
	var silent := runner.snapshot(true)
	step = runner.advance()
	_check(step.kind == "line" and step.line.id == "aqu_01_01:0041", "the installed next beat starts the track")
	var playing := runner.snapshot(true)
	_check(story.restore(playing) and await _settled(story), "restore the genuine slot with music")
	_check(name.visible and name._transient and name._track == 5, "a loaded track announces itself")
	_check(story.restore(playing) and await _settled(story) and name.visible and name._transient,
		"restoring the same track shows its transient name again")
	_check(story.restore(silent) and await _settled(story) and not name.visible,
		"loading a beat with no music leaves no music name")
	_check(story.jump_next() and await _settled(story), "jump across the real opening BGM cue")
	_check(story.get_node("Audio").playing_music_track() == 5 and not name.visible,
		"silent fast-forward restores the destination audio without replaying a title")
	story.queue_free()
	await process_frame
	Visuals.release()
	Assets.release()
	await create_timer(0.25).timeout
	print("Story BGM name: %d failures" % _failures)
	quit(int(_failures > 0))


func _settled(story: Control) -> bool:
	var deadline := Time.get_ticks_msec() + 10000
	while not story.settled() and Time.get_ticks_msec() < deadline:
		await process_frame
	return story.settled()
