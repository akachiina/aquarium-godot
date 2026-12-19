extends SceneTree
## The mask is one operation on a composed plane, not a tint on each of its draw calls.
const Stage := preload("res://story/story_stage.gd")
const Visuals := preload("res://story/story_visuals.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Runner := preload("res://story/story_runner.gd")
const SIZE := Vector2(320, 180)
const ORIGIN := Vector2(41, 27)
const SCALE := Vector2(1.25, 1.2)

var _failures := 0


class Pattern extends Visuals:
	var sheet: Texture2D

	func _init() -> void:
		var image := Image.create_empty(960, 1080, false, Image.FORMAT_RGBA8)
		image.fill(Color.WHITE)
		sheet = ImageTexture.create_from_image(image)

	func mask_of(plane: Dictionary, _canvas: CanvasItem) -> Dictionary:
		if not plane.layers.has(1000):
			return {}
		var layer: Dictionary = plane.layers[1000]
		return {"texture": sheet, "alpha": layer.alpha, "x": layer.x, "y": layer.y}

	func draw_picture(canvas: CanvasItem, picture: Dictionary, destination: Rect2, _opacity := 1.0,
			_outer := Transform2D.IDENTITY, _thumbnail := false) -> void:
		if not picture.layers.has(1000):
			canvas.draw_rect(destination, Color.GREEN)
			return
		canvas.draw_rect(destination, Color.RED)
		canvas.draw_rect(Rect2(destination.position + destination.size * 0.25, destination.size * 0.5), Color.BLUE)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("(skipped: plane composition needs a renderer)")
		quit()
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(500, 280)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var stage := Stage.new()
	var view := StageView.new()
	view.setup(stage, Pattern.new())
	view.position = ORIGIN
	view.scale = SCALE
	viewport.add_child(view)
	var add_plane := [{"c": "object", "id": 1000, "plane": 1, "name": "mask.png", "x": 240, "y": 0, "mask": true},
		{"c": "alpha", "id": 1000, "plane": 1, "frames": 0, "to": 50, "queue": false, "wait": false}]
	stage.play(add_plane)
	view.refresh(SIZE)
	var target: WeakRef
	for child in view.find_children("*", "SubViewport", true, false):
		if child.transparent_bg and child.get_parent() is Node2D:
			target = weakref(child)
			break
	var image := await _frame(viewport)
	_expect(image, Vector2(110, 90), Color(0, 0.5, 0.5), "No red from the opaque background behind blue")
	_expect(image, Vector2(55, 90), Color(0.5, 0.5, 0), "Half-opacity mask also holds where only red is drawn")
	_expect(image, Vector2(210, 90), Color.GREEN, "Mask edge is relative to the transformed stage")
	stage.play([{"c": "plane_move", "frames": 0, "x": 360, "y": 0, "plane": 1, "wait": false}])
	view.refresh(SIZE)
	image = await _frame(viewport)
	_expect(image, Vector2(110, 90), Color(0.5, 0.5, 0), "Plane content shifts independently of mask")
	_expect(image, Vector2(170, 90), Color(0, 0.5, 0.5), "Shifted foreground still masks once")
	_expect(image, Vector2(210, 90), Color.GREEN, "The mask does not follow the content")
	stage.play([{"c": "plane_drop", "number": 1}])
	view.refresh(SIZE)
	image = await _frame(viewport)
	_expect(image, Vector2(170, 90), Color.GREEN, "Dropping the plane removes its entire image")
	if target == null or target.get_ref() != null:
		_failures += 1
		printerr("FAIL: the active plane needs a target, and dropping it must release that target")
	# Old and new pictures can have different planes; fade the new composite exactly once.
	stage.play(add_plane + [{"c": "crossfade", "frames": 30, "wait": true}])
	stage.advance(15)
	view.refresh(SIZE)
	_expect(await _frame(viewport), Vector2(110, 90), Color(0, 0.75, 0.25), "Crossfade onto a masked plane")
	stage.advance(15)
	stage.play([{"c": "plane_drop", "number": 1}, {"c": "crossfade", "frames": 30, "wait": true}])
	stage.advance(15)
	view.refresh(SIZE)
	_expect(await _frame(viewport), Vector2(110, 90), Color(0, 0.75, 0.25), "Crossfade from a masked plane")
	stage.advance(15)
	stage.play(add_plane + [{"c": "blur", "frames": 0, "level": 64, "zoom": 10}])
	view.refresh(SIZE)
	_expect(await _frame(viewport), Vector2(110, 90), Color(0, 0.5, 0.5), "BlurZoom seeds from the composite")
	stage.play([{"c": "blur", "frames": 0, "level": 256, "zoom": 0}])
	view.refresh(SIZE)
	_expect(await _frame(viewport), Vector2(110, 90), Color(0, 0.5, 0.5), "Leaving BlurZoom preserves the composite")
	viewport.queue_free()
	await process_frame
	if OS.get_cmdline_user_args().has("--installed"):
		await _installed()
	print("story_plane_composite: %d failures" % _failures)
	quit(int(_failures > 0))


func _installed() -> void:
	var visuals := Visuals.new()
	if not visuals.setup("user://game"):
		_failures += 1
		printerr("FAIL: requested installed JP/EN comparison needs game assets")
		return
	for lang: String in ["jp", "en"]:
		var runner := Runner.new(lang)
		var step := runner.start("aqu_01_03")
		for i in 46:
			if step.get("kind") != "line":
				break
			step = runner.advance()
		var stage := Stage.new()
		stage.restore(runner.picture())
		var picture := stage.picture()
		var planes: Dictionary = picture.get("planes", {})
		if not planes.has(1) or planes[1].get("stands", {}).is_empty() or planes[1].background == null:
			_failures += 1
			printerr("FAIL: %s real scene requires background and standing sprites in plane 1, got %s" % [lang, step.get("kind")])
			continue
		var plane: Dictionary = planes[1]
		var masks: Array = plane.layers.values().filter(func(v): return v.get("mask", false))
		if masks.size() != 1 or masks[0].name != "planepattern2_02b.png":
			_failures += 1
			printerr("FAIL: %s fixture no longer has the expected native mask" % lang)
			continue
		# Use true installed images and draw path. For a fixed picture, varying only mask gain
		# must interpolate linearly between fully hidden and fully masked, even at native soft edges.
		var viewport := SubViewport.new()
		viewport.size = Vector2i(SIZE)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(viewport)
		var canvas := Node2D.new()
		canvas.draw.connect(func(): visuals.draw_picture(canvas, picture, Rect2(Vector2.ZERO, SIZE)))
		viewport.add_child(canvas)
		var masked := preload("res://story/story_plane_view.gd").new(canvas, visuals)
		var frames: Array[Image] = []
		for alpha: float in [0.0, 1.0, 0.5]:
			masks[0].alpha = alpha
			masked.update(planes, Rect2(Vector2.ZERO, SIZE))
			frames.append(await _frame(viewport))
		var mismatches := 0
		var compared := 0
		for y in range(1, int(SIZE.y), 3):
			for x in range(1, int(SIZE.x), 3):
				var off := frames[0].get_pixel(x, y)
				var on := frames[1].get_pixel(x, y)
				if _distance(off, on) > 0.08:
					compared += 1
					if _distance(off.lerp(on, 0.5), frames[2].get_pixel(x, y)) > 3.1 / 255.0:
						mismatches += 1
		print("%s installed gain sweep: %d mismatches / %d contrasting pixels" % [lang, mismatches, compared])
		if compared < 50 or mismatches != 0:
			_failures += 1
		viewport.queue_free()
		await process_frame
		visuals.let_go()
	Visuals.release()


func _frame(viewport: SubViewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _expect(image: Image, local: Vector2, color: Color, what: String) -> void:
	var got := image.get_pixelv(Vector2i(ORIGIN + local * SCALE))
	if _distance(got, color) > 3.1 / 255.0:
		_failures += 1
		printerr("FAIL: %s: %s (expected %s)" % [what, got, color])


func _distance(a: Color, b: Color) -> float:
	return maxf(maxf(absf(a.r - b.r), absf(a.g - b.g)), absf(a.b - b.b))
