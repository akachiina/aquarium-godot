extends SceneTree
## Use authentic textbox, Ruby and scaled lines against the optional rule from MessageWindow.spm.
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Story := preload("res://story/story_screen.tscn")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Visuals := preload("res://story/story_visuals.gd")

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists("user://game/system/messagewindow.spm"):
		quit(2)
		return
	var settings := Settings.new("user://line-rules-test.cfg")
	settings.set_values({"ui_language": "jp", "option_171": 171, "option_258": 50})
	var story := Story.instantiate()
	story.begin_on_ready = false
	if not story.setup(Assets.new("user://game"), settings, "jp", Saves.new("user://line-rules-saves")):
		story.free()
		quit(2)
		return
	root.add_child(story)
	if not await _show(story, "jp", "aqu_01_01:0042"):
		quit(2)
		return
	_check(story.get("_rule_origin") == Vector2(400, 913) and story.get("_rule_page") >= 0,
		"the original rule has the System.dat anchor and atlas page")
	if story.get("_rule_page") == null:
		quit(1)
		return
	var atlas: RefCounted = story.get("_message_window")
	var rect: Rect2 = atlas.bounds(story.get("_rule_page"))
	_check(rect.size == Vector2(1311, 4) and rect.position.x == -12, "native strip geometry")
	var dialogue: RefCounted = story.get("_dialogue")
	var wrapped: Array = dialogue.rendered_lines()
	var reveal: int = dialogue.reveal_end
	story._rule_alpha.clear()
	story._rule_snap = false
	story.set_config_overlay(true)
	story._tick_line_rules(4.0)
	_check(story._rule_alpha.is_empty(), "covered text does not start a line rule")
	story.set_config_overlay(false)
	story._tick_line_rules(4.0)
	_check(is_equal_approx(story._rule_alpha.get(0, 0.0), 0.5) and dialogue.complete() and story._rule_fading,
		"the rule is half drawn after four ticks and the text is already complete")
	story._tick_line_rules(4.0)
	_check(is_equal_approx(story._rule_alpha.get(0, 0.0), 1.0) and not story._rule_fading
		and dialogue.rendered_lines() == wrapped and dialogue.reveal_end == reveal,
		"the rule finishes without retiming or rewrapping the text")
	if DisplayServer.get_name() != "headless":
		var active := await _pixels()
		settings.set_value("option_171", 172)
		var hidden := await _pixels()
		_check(active != hidden and story._rule_alpha.is_empty(), "disabling the option removes the rendered atlas strip")
	settings.set_value("option_171", 171)
	_check(await _show(story, "jp", "aqu_01_02:0032") and is_equal_approx(dialogue.body_row_spacing(), 58.0),
		"actual Ruby keeps the normal body rule spacing")
	_check(await _show(story, "en", "aqu_01_09:0064") and is_equal_approx(dialogue.body_row_spacing(), 68.0)
		and dialogue.rendered_lines().size() >= 2, "actual 50-pixel text sets a 68-pixel rule stride on multiple rows")
	settings.set_value("option_171", 172)
	_check(await _show(story, "jp", "aqu_01_01:0042"), "return to a still textbox before editing CONFIG")
	story.set_config_overlay(true)
	settings.set_value("option_171", 171)
	for frame in 4:
		await process_frame
	_check(story._rule_alpha.is_empty(), "enabling under CONFIG does not animate the hidden rule")
	story.set_process(false) # A settled story need not have another frame of its own.
	story.set_config_overlay(false)
	for frame in 6:
		await process_frame
	_check(is_equal_approx(story._rule_alpha.get(0, 0.0), 1.0),
		"closing CONFIG refreshes its rule without the player advancing")
	story.queue_free()
	await process_frame
	Visuals.release()
	Assets.release()
	await create_timer(0.25).timeout
	print("Story underlines: ", "FAILED" if _failed else "OK")
	quit(int(_failed))


func _show(story: Control, language: String, beat: String) -> bool:
	var runner := Runner.new(language)
	var step := runner.start(beat.get_slice(":", 0))
	for index in 200:
		if step.kind != "line" or step.line.id == beat:
			break
		step = runner.advance()
	if step.kind != "line" or step.line.id != beat or not story.restore(runner.snapshot(true)):
		return false
	var until := Time.get_ticks_msec() + 12000
	while not story.settled() and Time.get_ticks_msec() < until:
		await process_frame
	if not story.settled():
		return false
	story._message.present(true, true)
	story.set_process(false)
	return true


func _pixels() -> PackedByteArray:
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	var scale := Vector2(frame.get_size()) / Vector2(1920, 1080)
	return frame.get_region(Rect2i(Vector2i(Vector2(380, 912) * scale), Vector2i(Vector2(1330, 7) * scale))).get_data()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed = true
		printerr("FAIL: ", what)
