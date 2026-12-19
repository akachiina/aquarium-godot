extends SceneTree
## Flash(70,100,0), instant picture commit, hold, then Flash(70,0,0), in both installed scripts.
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const Library := preload("res://story/story_library.gd")
const Commands := preload("res://installation/story_commands.gd")
const Visuals := preload("res://story/story_visuals.gd")
const View := preload("res://story/story_stage_view.gd")
const ROWS := {"aqu_03_04:0126": 233, "aqu_03_04:0220": 275, "aqu_03_04:0237": 718}

var _failed := 0
var _held_frames: Array = []


func _initialize() -> void:
	await process_frame
	for language: String in ["jp", "en"]:
		for speed: int in [0, 16, 32]:
			_route(language, speed)
	var regular := Stage.new()
	regular.play([Commands.cue(0xB1, [20, 1]), Commands.cue(0xB4, [0, 0])])
	regular.advance(6.0)
	_check(is_equal_approx(regular.flash, 0.5), "CFade FlashOut is not the Flash filter")
	Library.finish_prefetches()
	if DisplayServer.get_name() != "headless" and not _held_frames.is_empty():
		await _render()
	print("Story Flash filter + CrossFade: %d failures" % _failed)
	quit(int(_failed != 0))


func _route(language: String, speed: int) -> void:
	var runner := Runner.new(language)
	var stage := Stage.new()
	stage.effect_speed = speed
	var step := runner.start("aqu_03_04")
	var seen := 0
	while step.kind == "line" and runner.scene_name() == "aqu_03_04":
		stage.play(step.cues)
		var id: String = step.line.id
		if ROWS.has(id):
			seen += 1
			var tag := "%s FX%d %s" % [language, speed, id]
			_check(stage.background != null and stage.background.row == ROWS[id] and stage.transition == null,
				tag + " commits the authored picture instantly")
			_check(stage.flash == 1.0, tag + " instant CrossFade lands the active Flash at white")
			stage.advance(11.0)
			_check(stage.busy() and stage.flash == 1.0, tag + " remains all white until the authored wait ends")
			if speed == 16 and DisplayServer.get_name() != "headless":
				_held_frames.append([tag, stage.state()])
			stage.advance(22.0) # 1 tick left of Wait(20,0), then 21 of the 42-tick descending filter.
			_check(absf(stage.flash - 0.5) < 1.0 / 255.0, tag + " the 42-tick fall starts from full white")
			stage.advance(21.0)
			_check(not stage.picture().has("flash"), tag + " the filter clears at its authored end")
		stage.complete()
		stage.play(step.line.after)
		stage.complete()
		step = runner.advance()
	_check(seen == ROWS.size(), "%s FX%d visited all flash transitions, got %d" % [language, speed, seen])


func _render() -> void:
	var visuals := Visuals.new()
	_check(visuals.setup("user://game"), "Load installed original image tables")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(480, 270)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var view := View.new()
	viewport.add_child(view)
	root.add_child(viewport)
	var stage := Stage.new()
	view.setup(stage, visuals)
	for item: Array in _held_frames:
		stage.restore(item[1])
		view.refresh(Vector2(viewport.size))
		await process_frame
		await RenderingServer.frame_post_draw
		var held := viewport.get_texture().get_image()
		var not_white := 0
		for y in range(7, viewport.size.y, 13):
			for x in range(7, viewport.size.x, 13):
				if held.get_pixel(x, y) != Color.WHITE:
					not_white += 1
		_check(not_white == 0, "%s white frame: %d nonwhite samples" % [item[0], not_white])
		stage.flash = 0.0
		view.refresh(Vector2(viewport.size))
		await process_frame
		await RenderingServer.frame_post_draw
		_check(viewport.get_texture().get_image().get_pixel(240, 135) != Color.WHITE,
			"%s white was the filter, not the original visual" % item[0])
	viewport.free()
	Visuals.release()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed += 1
		push_error(label)
