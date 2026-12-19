extends SceneTree
## Native raster geometry, using public synthetic stripes. An output transform
## changes the presentation only; it must not feed back into the native phase.
const Pages := preload("res://presentation/sprite_pages.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Source := preload("res://presentation/image_source.gd")
const SOURCE_ROWS := [5, 5, 6, 7, 7, 8, 9, 9, 10, 11, 11, 12, 13, 13, 14]
const SHIFTS := [-1, -1, -1, -1, -1, 0, 0, 0, 0, 1, 1, 1, 1, 1, 2]
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("Raster strips need a renderer")
		quit(2)
		return
	var fixture := "user://test-raster-strips"
	DirAccess.make_dir_recursive_absolute(fixture.path_join("system"))
	var image := Image.create_empty(16, 20, false, Image.FORMAT_RGBA8)
	for y in image.get_height():
		for x in image.get_width():
			image.set_pixel(x, y, _ink(y))
	var png := fixture.path_join("system/test-raster-stripe.png")
	_check(image.save_png(png) == OK, "synthetic atlas is available")
	var old_roots := Source.layers
	Source.layers = [fixture]
	var sprite := Pages.new()
	_check(sprite.open_model({"images": ["test-raster-stripe.png"], "sequences": [[0]], "pages": [
		{"chips": [{"image_index": 0, "dst_rect": [-4, -5, 8, 10], "src_rect": [3, 5, 8, 10]}]}]}),
		"fixture has one SPM chip")
	var visuals := Visuals.new()
	visuals._sprites["test-raster.spm"] = sprite
	var viewport := SubViewport.new()
	viewport.size = Vector2i(360, 80)
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var surface := Node2D.new()
	viewport.add_child(surface)
	root.add_child(viewport)
	var layer := {"name": "test-raster.spm", "kind": "spm", "page": 0, "x": 310.0, "y": 140.0,
		"alpha": 1.0, "angle": 0.0, "scale_x": 1.21, "scale_y": 1.21, "screen": false,
		"wave": {"amplitude": 4, "frequency": 70, "clock": 26880}}
	var picture := {"background": null, "layers": {10: layer}, "screen_zoom": 1.25,
		"offsets": {10: Vector2(-12, -22), -999: Vector2(2, 0)}}
	var output := {"transform": Transform2D.IDENTITY}
	surface.draw.connect(func() -> void:
		visuals.draw_picture(surface, picture, Rect2(Vector2.ZERO, Visuals.SCREEN), 1.0, output.transform))
	var shot := await _frame(surface, viewport)
	for index in SOURCE_ROWS.size():
		var x: int = 129 + SHIFTS[index]
		var y := 4 + index
		_check(shot.get_pixel(x, y) == _ink(SOURCE_ROWS[index])
			and shot.get_pixel(x + 11, y) == _ink(SOURCE_ROWS[index])
			and shot.get_pixel(x - 1, y) == Color.BLACK and shot.get_pixel(x + 12, y) == Color.BLACK,
			"native logical strip %d occupies x=%d for source row %d" % [y, x, SOURCE_ROWS[index]])
	_check(shot.get_pixel(134, 19) == Color.BLACK, "the bottom source edge is exclusive")
	output.transform = Transform2D(0.0, Vector2.ONE * 2.0, 0.0, Vector2(30, 2))
	shot = await _frame(surface, viewport)
	_check(shot.get_pixel(300, 10) == _ink(5) and shot.get_pixel(300, 11) == _ink(5),
		"doubling presentation replicates a logical strip without changing phase")
	output.transform = Transform2D.IDENTITY
	layer.y = 134.0
	shot = await _frame(surface, viewport)
	_check(shot.get_pixel(127, 0) == _ink(6) and shot.get_pixel(126, 0) == Color.BLACK,
		"offscreen strips preserve source progression and phase")
	visuals.let_go()
	Visuals.release()
	Source.layers = old_roots
	viewport.queue_free()
	DirAccess.remove_absolute(png)
	await process_frame
	print("Raster geometry: %d failures" % _failures)
	quit(int(_failures > 0))


func _frame(surface: Node2D, viewport: SubViewport) -> Image:
	surface.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _ink(row: int) -> Color:
	return Color8(40 + 8 * row, 240 - 5 * row, 90)


func _check(ok: bool, note: String) -> void:
	if not ok:
		_failures += 1
		push_error(note)
