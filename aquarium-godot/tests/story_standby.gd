extends SceneTree
## Check the original standby animation while the actual story waits at a line.
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Story := preload("res://story/story_screen.tscn")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Visuals := preload("res://story/story_visuals.gd")

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed = true
		printerr("FAIL: ", what)


func _run() -> void:
	if not FileAccess.file_exists("user://game/system/messageicon.spm"):
		quit(2)
		return
	var settings := Settings.new("user://standby-regression.cfg")
	settings.set_values({"text_speed": 0, "option_167": 168, "option_169": 170, "ui_language": "jp"})
	var runner := Runner.new("jp")
	var step := runner.start()
	for index in 50:
		if step.kind != "line" or step.line.id == "aqu_01_01:0042":
			break
		step = runner.advance()
	if step.kind != "line" or step.line.id != "aqu_01_01:0042":
		quit(2)
		return
	var story := Story.instantiate()
	story.begin_on_ready = false
	if not story.setup(Assets.new("user://game"), settings, "jp", Saves.new("user://standby-saves")):
		story.free()
		quit(2)
		return
	root.add_child(story)
	if not story.restore(runner.snapshot(false)):
		quit(2)
		return
	var deadline := Time.get_ticks_msec() + 8000
	while not story.settled() and Time.get_ticks_msec() < deadline:
		await process_frame
	if not story.settled():
		quit(2)
		return
	story.set_process(false)
	_check(not story.has_node("MessageIcons"), "disabled by default: no standby resource")
	_check(story.get("_viewed_line") != true, "the first visit is not previously read")
	settings.set_value("option_169", 169)
	var mark := story.get_node_or_null("MessageIcons") as Control
	_check(mark != null, "enabling the real standby option mounts the original icon")
	if mark == null:
		story.queue_free()
		await process_frame
		quit(1)
		return
	mark.set_process(false)
	story._reveal_ticks = 0.0
	_check(story._reveal_end > 0 and not story.call("_standby_waiting"), "no standby while the real line types")
	story._finish_reveal()
	story.set_process(false)
	_check(story.call("_standby_waiting"), "finished authored textbox waits for player input")
	_check(mark.mouse_filter == Control.MOUSE_FILTER_IGNORE and mark.get("_period") == 48 \
		and mark.get("_origin") == Vector2(1740, 1010), "native atlas timing, origin and click-through")
	mark.call("advance", 2, true)
	_check(mark.get("_page") == 0 and mark.get("_alpha") == 64, "first page holds through tick two")
	mark.call("advance", 2, true)
	_check(mark.get("_page") == 1 and mark.get("_alpha") == 128, "second page and half opacity at tick four")
	mark.call("advance", 4, true)
	_check(mark.get("_alpha") == 256, "fully visible at tick eight")
	if DisplayServer.get_name() != "headless":
		var seen := await _pixels()
		mark.hide()
		var hidden := await _pixels()
		mark.show()
		_check(seen != hidden, "the icon changes the pixels at its original anchor")
	var page: int = mark.get("_page")
	story.set_config_overlay(true)
	_check(not story.call("_standby_waiting"), "CONFIG interrupts the story wait indicator")
	mark.call("advance", 4, false)
	_check(mark.get("_page") == page and mark.get("_alpha") == 128, "fade-out holds the last page")
	mark.call("advance", 4, false)
	_check(mark.get("_alpha") == 0, "fade-out ends at tick eight")
	story.set_config_overlay(false)
	settings.set_value("option_169", 170)
	_check(not mark.visible and not mark.is_processing(), "off hides without changing story state")
	settings.set_value("option_167", 167)
	_check(story.restore(runner.snapshot(true)), "revisit the same real line")
	deadline = Time.get_ticks_msec() + 8000
	while not story.settled() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(story.get("_viewed_line") == true, "a genuine revisit uses the prior read state")
	if DisplayServer.get_name() != "headless":
		var viewed := await _pixels(Rect2(1697, 863, 50, 48))
		settings.set_value("option_167", 168)
		_check(viewed != await _pixels(Rect2(1697, 863, 50, 48)), "the viewed mark appears at the original anchor independently of standby")
	story.queue_free()
	await process_frame
	Visuals.release()
	Assets.release()
	await create_timer(0.25).timeout
	print("Story standby: ", "FAILED" if _failed else "OK")
	quit(int(_failed))


func _pixels(area := Rect2(1720, 996, 40, 32)) -> PackedByteArray:
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var scale := Vector2(image.get_size()) / Vector2(1920, 1080)
	return image.get_region(Rect2i(Vector2i(area.position * scale), Vector2i(area.size * scale))).get_data()
