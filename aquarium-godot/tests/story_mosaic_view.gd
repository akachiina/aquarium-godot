extends SceneTree
## Visual check for MosaicFlashIn using the real StageView in an off-centre, scaled viewport.
const Stage := preload("res://story/story_stage.gd")
const Visuals := preload("res://story/story_visuals.gd")
const StageView := preload("res://story/story_stage_view.gd")
const GAME_SIZE := Vector2(193, 113)
const ORIGIN := Vector2(23, 19)
const GAME_SCALE := Vector2(1.25, 1.2)
const UI := Rect2(35, 35, 9, 13)
const MARGIN := Rect2(5, 9, 8, 11)
const UI_INK := Color8(40, 255, 100)
var _failures := 0


class Pattern extends Visuals:
	func draw_picture(canvas: CanvasItem, _picture: Dictionary, destination: Rect2, _opacity := 1.0,
			outer := Transform2D.IDENTITY, _thumbnail := false) -> void:
		canvas.draw_set_transform_matrix(outer)
		var cell := destination.size / Vector2(19, 11)
		for row in 11:
			for column in 19:
				var ink := Color8(column * 13 % 256, row * 23 % 256, (71 * (row + column)) % 256,
					[80, 160, 255][(row * 2 + column) % 3])
				canvas.draw_rect(Rect2(destination.position + Vector2(column, row) * cell, cell), ink)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("(skipped: Mosaic view requires a renderer)")
		quit()
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 190)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var stage := Stage.new()
	var view := StageView.new()
	view.setup(stage, Pattern.new())
	view.position = ORIGIN
	view.scale = GAME_SCALE
	viewport.add_child(view)
	_rect(viewport, MARGIN, Color8(101, 181, 223, 177))
	var overlay := _rect(viewport, UI, UI_INK)
	overlay.hide()
	view.refresh(GAME_SIZE)
	var before := await _frame(viewport)
	overlay.show()
	stage.play([{"c": "mosaic_reveal", "frames": 60, "wait": true}])
	var tick := 0
	for elapsed in [0, 30, 59]:
		stage.advance(float(elapsed - tick))
		tick = elapsed
		view.refresh(GAME_SIZE)
		var actual := await _frame(viewport)
		var level := [256, 128, 5][[0, 30, 59].find(tick)] as int
		_check(stage.mosaic_level == level, "The cue is at the native level for frame %d" % tick)
		_compare(before, actual, stage.mosaic_level)
		_check(actual.get_pixel(39, 40).is_equal_approx(UI_INK), "Later UI is drawn over the mosaic, without alteration")
		_check(actual.get_pixel(8, 14).is_equal_approx(before.get_pixel(8, 14))
			and actual.get_pixel(18, 24).a == 0.0, "Pixels in the margins are not copied or painted")
	stage.advance(1.0)
	overlay.hide()
	view.refresh(GAME_SIZE)
	var after := await _frame(viewport)
	_check(stage.mosaic_level == 0 and after.get_data() == before.get_data(), "The normal frame returns byte-for-byte")

	viewport.queue_free()
	await process_frame
	print("Mosaic view: %d failures" % _failures)
	quit(int(_failures > 0))


func _frame(viewport: SubViewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _rect(parent: Node, area: Rect2, ink: Color) -> ColorRect:
	var shape := ColorRect.new()
	shape.position = area.position
	shape.size = area.size
	shape.color = ink
	parent.add_child(shape)
	return shape


func _compare(before: Image, actual: Image, level: int) -> void:
	var grid := (GAME_SIZE / (1.0 + float(level) / 4.0)).floor().max(Vector2.ONE)
	var physical := GAME_SIZE * GAME_SCALE
	var mixed_alpha := false
	var sampled := 0
	var mismatched := 0
	for y in range(24, 146, 9):
		for x in range(28, 256, 11):
			var pixel := Vector2(x, y) + Vector2(0.5, 0.5)
			if UI.has_point(pixel):
				continue
			var uv := (pixel - ORIGIN) / physical
			var centre := ((uv * grid).floor() + Vector2(0.5, 0.5)) / grid
			var source := Vector2i((ORIGIN + centre * physical).floor())
			var input := before.get_pixelv(source)
			var white := clampf(float(level) / 255.0, 0.0, 1.0)
			# A transparent SubViewport stores premultiplied colour.
			var expected := input.lerp(Color(input.a, input.a, input.a, input.a), white)
			var out := actual.get_pixel(x, y)
			var gap := Vector4(out.r - expected.r, out.g - expected.g, out.b - expected.b, out.a - expected.a).abs()
			if maxf(maxf(gap.x, gap.y), maxf(gap.z, gap.w)) > 2.1 / 255.0:
				mismatched += 1
			mixed_alpha = mixed_alpha or (expected.a > 0.01 and expected.a < 0.99)
			sampled += 1
	_check(sampled > 200 and mixed_alpha and mismatched == 0,
		"Level %d matches analytical grid, tint and sampled alpha across the placed stage (%d of %d wrong)"
		% [level, mismatched, sampled])


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", message)
