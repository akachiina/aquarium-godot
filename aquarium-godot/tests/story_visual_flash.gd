extends SceneTree
## Authored FlashVisual from both installed append scripts; no private resources are bundled.
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const Library := preload("res://story/story_library.gd")
const Commands := preload("res://installation/story_commands.gd")
const Visuals := preload("res://story/story_visuals.gd")

var _fails := 0
var _midway := {}


func _initialize() -> void:
	await process_frame
	check(Commands.cue(0x9F, [50, 100, 0]).c == "visual_flash", "The original command belongs to the background")
	for code: String in ["jp", "en"]:
		for speed: int in [0, 16, 32]:
			test_append(code, speed)
	Library.finish_prefetches()
	if DisplayServer.get_name() != "headless" and not _midway.is_empty():
		await test_render()
	print("Story FlashVisual: %d failures" % _fails)
	quit(int(_fails > 0))


func test_append(code: String, speed: int) -> void:
	var runner := Runner.new(code)
	var stage := Stage.new()
	stage.effect_speed = speed
	var step := runner.start("append")
	while step.kind == "line" and not step.line.id in ["append:0018", "append:0019"]:
		stage.play(step.cues)
		stage.complete()
		stage.play(step.line.after)
		stage.complete()
		step = runner.advance()
	if not check(step.kind == "line" and step.line.id == "append:0018" and stage.background.row == 412,
			"%s visits the original row412 flash beat" % code):
		return
	stage.play(step.cues)
	check(not stage.busy(), "FlashVisual(..., 0) does not block reading")
	stage.advance(14.5)
	check(int(stage.background.get("white_level", 0)) == 119 and stage.flash == 0.0,
		"%s speed=%d has 119/256 native units after tick 14, nothing on the global flash" % [code, speed])
	if speed == 16:
		_midway[code] = stage.picture()
	stage.advance(15.5)
	check(int(stage.background.get("white_level", 0)) == 256 and stage.flash == 0.0,
		"%s speed=%d finishes at tick30 regardless of CONFIG's transition speed" % [code, speed])
	var persisted := Stage.new()
	persisted.restore(stage.state())
	check(persisted.background == stage.background and persisted.flash == 0.0, "Background level survives state restoration")
	var following := runner.advance()
	if not check(following.kind == "line" and following.line.id == "append:0019", "The next installed beat replaces the picture"):
		return
	stage.play(following.cues)
	stage.play(following.line.after)
	stage.complete()
	check(stage.background.row == 0 and not stage.background.has("white_level") and stage.flash == 0.0,
		"%s row0 never inherits row412's white effect" % code)
	print("%s FX=%d append:0018 → :0019; row412 flash and row0 reset checked" % [code, speed])


func test_render() -> void:
	var visuals := Visuals.new()
	if not check(visuals.setup("user://game"), "Real visual tables are available"):
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(480, 270)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var surface := Node2D.new()
	viewport.add_child(surface)
	root.add_child(viewport)
	var draw := {"picture": {}, "alpha": 1.0}
	surface.draw.connect(func() -> void:
		visuals.draw_picture(surface, draw.picture, Rect2(Vector2.ZERO, Vector2(viewport.size)), draw.alpha))
	for code: String in _midway:
		var picture: Dictionary = _midway[code]
		var clean := picture.duplicate(true)
		clean.background.erase("white_level")
		draw.picture = clean
		var base := await _render(surface, viewport)
		draw.picture = picture
		var flashed := await _render(surface, viewport)
		var checked := 0
		var errors := 0
		for y in range(7, viewport.size.y, 13):
			for x in range(7, viewport.size.x, 13):
				var pixel := base.get_pixel(x, y)
				if pixel == Color.BLACK:
					continue
				var expected := pixel.lerp(Color.WHITE, 119.0 / 255.0)
				if not _close_color(flashed.get_pixel(x, y), expected):
					errors += 1
				checked += 1
		check(checked > 200 and errors == 0, "%s whole-tick background white mix: %d mismatches out of %d pixels" %
			[code, errors, checked])
		# The opaque black original row, as a synthetic foreground layer, covers part of the shot.
		# A wrongly global flash changes it; the localized flash does not.
		var layer := {"kind": "cg", "row": 797, "x": 900.0, "y": 0.0,
			"scale_x": 1.0, "scale_y": 1.0, "angle": 0.0, "alpha": 1.0}
		picture.layers[123] = layer
		clean.layers[123] = layer
		draw.picture = clean
		var covered := await _render(surface, viewport)
		draw.picture = picture
		var lit := await _render(surface, viewport)
		var foreground := 0
		var unchanged := true
		for y in range(7, viewport.size.y, 13):
			for x in range(7, viewport.size.x, 13):
				if covered.get_pixel(x, y) == Color.BLACK and base.get_pixel(x, y) != Color.BLACK:
					unchanged = unchanged and lit.get_pixel(x, y) == Color.BLACK
					foreground += 1
		check(unchanged and foreground > 100, "%s white mix leaves %d foreground samples alone" % [code, foreground])
		print("%s X11: %d exact background mix checks, %d untouched foreground samples" % [code, checked, foreground])
	viewport.free()
	Visuals.release()


func _render(surface: Node2D, viewport: SubViewport) -> Image:
	surface.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _close_color(a: Color, b: Color) -> bool:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b))) < 2.0 / 255.0


func check(ok: bool, message: String) -> bool:
	if not ok:
		_fails += 1
		push_error(message)
	return ok
