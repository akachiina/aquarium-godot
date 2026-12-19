extends SceneTree
## A reachable picture object stored with the original's Visual pack, not its System sheets.
const Runner := preload("res://story/story_runner.gd")
const Visuals := preload("res://story/story_visuals.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const GAME := "user://game"
const OBJECT := "visual_black.png"

var _failures := 0
var _picture: Dictionary
var _canvas: Node2D
var _visuals := Visuals.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not FileAccess.file_exists(GAME.path_join("visual/" + OBJECT)) or not _visuals.setup(GAME):
		printerr("story_visual_object: needs the original game installed")
		quit(2)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 180)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	_canvas = Node2D.new()
	viewport.add_child(_canvas)
	_canvas.draw.connect(func() -> void: _visuals.draw_picture(_canvas, _picture, Rect2(0, 0, 320, 180)))
	for language: String in ["jp", "en"]:
		var runner := Runner.new(language)
		var step := runner.start("aqu_03_08")
		for index in 2:
			step = runner.advance()
		_picture = runner.picture()
		var layer: Dictionary = _picture.layers.get(10, {})
		_check(step.kind == "line" and step.line.id == "aqu_03_08:0002" and layer.get("name") == OBJECT
			and is_equal_approx(layer.get("alpha", 0.0), 0.5) and not _picture.stands.is_empty(),
			"%s: the original beat has the half-opacity object over a standing sprite" % language)
		var png: Image
		for need: Array in _visuals.needs(_picture):
			if str(need[0]).ends_with(OBJECT) and not str(need[0]).begins_with("view:"):
				png = need[1].call()
		_check(png != null and png.get_size() == Vector2i(1920, 1080) and png.get_pixel(200, 200) == Color.BLACK,
			"%s: prefetch decodes the installed Visual picture" % language)
		if DisplayServer.get_name() != "headless":
			var covered := await _frame(viewport)
			_picture = _picture.duplicate(true)
			_picture.layers.erase(10)
			var uncovered := await _frame(viewport)
			var samples := 0
			var darker := 0
			for y in range(0, 180, 2):
				for x in range(0, 320, 2):
					var uncovered_pixel := uncovered.get_pixel(x, y).get_luminance()
					if uncovered_pixel > 0.15:
						samples += 1
						if covered.get_pixel(x, y).get_luminance() < uncovered_pixel * 0.75:
							darker += 1
			_check(samples > 100 and darker > samples * 0.95,
				"%s: the real frame applies the cover over the sprite (%d/%d)" % [language, darker, samples])
		for index in range(2, 27):
			step = runner.advance()
		_check(step.kind == "line" and step.line.id == "aqu_03_08:0027" and not runner.picture().layers.has(10),
			"%s: the later beat removes the cover" % language)
	viewport.queue_free()
	await process_frame
	_check_archive_order()
	print("Story visual object: %d failures" % _failures)
	quit(int(_failures > 0))


func _frame(viewport: SubViewport) -> Image:
	_canvas.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _check_archive_order() -> void:
	var scratch := "user://object-order-%d" % OS.get_process_id()
	var image := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	for entry: Array in [["system", Color.RED], ["visual", Color.BLUE]]:
		var folder := scratch.path_join(entry[0])
		DirAccess.make_dir_recursive_absolute(folder)
		image.set_pixel(0, 0, entry[1])
		_check(image.save_png(folder.path_join("both.png")) == OK, "write an isolated archive-order fixture")
	var previous := ImageSource.layers
	ImageSource.layers = [scratch]
	var need: Array = Visuals.new()._object_image("both.png")
	var selected: Image = need[1].call()
	ImageSource.layers = previous
	_check(selected != null and selected.get_pixel(0, 0) == Color.RED, "the original base archive order prefers System")
	for folder: String in ["system", "visual"]:
		DirAccess.remove_absolute(scratch.path_join(folder).path_join("both.png"))
		DirAccess.remove_absolute(scratch.path_join(folder))
	DirAccess.remove_absolute(scratch)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", message)
