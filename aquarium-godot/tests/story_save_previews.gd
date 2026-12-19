extends SceneTree
## Pixels of the save card renderer; run with a graphical display, no game install required.

const Cards := preload("res://story/story_save_cards.gd")
const Visuals := preload("res://story/story_visuals.gd")
const FRAME := Rect2i(25, 15, 96, 54)

var _canvas := Control.new()
var _port := SubViewport.new()
var _visuals := Visuals.new()
var _cards := Cards.new(null, null, null, _visuals, "jp")
var _stage := {"background": null, "layers": {0: {"kind": "object", "name": "preview-test",
	"x": -960, "y": -540, "scale_x": 1920, "scale_y": 1080, "angle": 0, "alpha": 1, "mask": false}}}
var _count := 2
var _failed := false
var _finished := false


func _initialize() -> void:
	create_timer(12.0).timeout.connect(func() -> void:
		if not _finished:
			printerr("story_save_previews: did not finish")
			quit(1))
	_run.call_deferred()


func _paint() -> void:
	_canvas.draw_rect(Rect2(Vector2.ZERO, _port.size), Color.MAGENTA)
	for i in _count:
		var rect := Rect2(FRAME)
		rect.position.y += 76 * i
		_cards._picture(_canvas, _stage, rect, 1.0, Transform2D.IDENTITY)
	Cards.finish_pictures(_canvas)


func _run() -> void:
	# This object extends well beyond the scene in every direction.
	var texture: Texture2D = Visuals.cache().load_now("sheet:preview-test", func() -> Image:
		var image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
		image.fill(Color.GREEN)
		return image)
	_port.size = Vector2i(160, 165)
	_port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_port)
	_port.add_child(_canvas)
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.draw.connect(_paint)
	for visible_count: int in [2, 1, 0, 2]:
		_count = visible_count
		_canvas.queue_redraw()
		await process_frame
		await process_frame
		await RenderingServer.frame_post_draw
		var frame := _port.get_texture().get_image()
		var wrong := 0
		for y in frame.get_height():
			for x in frame.get_width():
				var point := Vector2i(x, y)
				var inside := _count > 0 and FRAME.has_point(point) or _count > 1 and FRAME.has_point(point - Vector2i(0, 76))
				var expected := Color.GREEN if inside else Color.MAGENTA
				if not frame.get_pixel(x, y).is_equal_approx(expected):
					wrong += 1
		if wrong > 0:
			_failed = true
			printerr("story_save_previews: %d wrong pixels with %d cards" % [wrong, _count])
	if texture == null:
		_failed = true
	_port.free()
	_visuals.let_go()
	Visuals.release()
	_finished = true
	print("story_save_previews: ", "FAILED" if _failed else "ok")
	quit(1 if _failed else 0)
