extends SceneTree
## What the screen shows of BlurZoom, the object groups and the line wave: the stage's own view with the
## installed assets, read back from the viewport. Needs a display (gamescope in the checks).

const Stage := preload("res://story/story_stage.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Commands := preload("res://installation/story_commands.gd")

var _failed := false
var _finished := false
var _view: StageView
var _stage: Stage
var _visuals := Visuals.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Stage coordinates are the window's: no stretch, so a read pixel is a stage pixel.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1920, 1080)
	for _frame in 4:
		await process_frame
	await _checks()
	if not _finished:
		_check(false, "A check stopped before its end")
	if not _failed:
		print("Story effect checks passed")
	quit(1 if _failed else 0)


func _checks() -> void:
	if not _check(_visuals.setup("user://game"), "The installed pictures are there"):
		return
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.size = Vector2(1920, 1080)
	root.add_child(black)
	_open()
	var square := ColorRect.new()
	square.color = Color.WHITE
	square.position = Vector2(1300, 480)
	square.size = Vector2(120, 120)
	_view.add_child(square)
	_view.move_child(square, _view._blur.get_index()) # part of the picture the pulse works on

	# BlurZoom: what is off the centre trails outwards.
	var outside := Vector2i(1480, 543)
	_check((await _shot()).get_pixel(1360, 540).r > 0.9, "The square is drawn")
	_check((await _shot()).get_pixelv(outside).r < 0.05, "Nothing there before the pulse")
	_stage.play([Commands.cue(0xFF, [10, 10, 10, 0])])
	_stage.advance(6)
	var pulsed: Image = await _shot()
	_check(pulsed.get_pixelv(outside).r > 0.15, "The pulse trails the square outwards: %f" % pulsed.get_pixelv(outside).r)
	_check(pulsed.get_pixel(1150, 543).r < 0.05, "and not towards the centre")
	_stage.play([Commands.cue(0xFF, [10, 0, 0, 0])])
	_stage.advance(6)
	_check((await _shot()).get_pixelv(outside).r < 0.05, "Off, it is gone")

	# The rain of aqu_01_13, faded in.
	_open()
	var rain: Array = []
	for call: Array in [[0x1F1, [100, "Rain.spm", 0, 0, 1]], [0x1F3, [100, 1, 1]], [0x1F4, [100, -420, -180, 2280, 740]],
			[0x1F5, [100, -420, -180, 2280, -180]], [0x1F8, [100, 40, 80, -1, -1]], [0x1F7, [100, 4000, 6000, 86, 88]],
			[0x1FC, [100, 100, 3, 100, 0]]]:
		rain.append(Commands.cue(call[0], call[1]))
	_stage.play(rain)
	var first: Image = await _shot()
	_check(_lit(first, Rect2i(0, 0, 1920, 600)) > 200, "Rain is seen: %d pixels" % _lit(first, Rect2i(0, 0, 1920, 600)))
	_stage.advance(3)
	_check((await _shot()).get_data() != first.get_data(), "and it falls")

	# The mark of vertical lines, line by line out of place.
	_open()
	var mark: Array = [{"c": "icon", "id": 5, "name": "feelicon_縦線.spm", "page": 0, "x": 960, "y": 540},
		{"c": "alpha", "id": 5, "frames": 0, "to": 100, "queue": false, "wait": false}]
	_stage.play(mark)
	_stage.advance(130)
	var still: Image = await _shot()
	_open()
	_stage.play(mark + [Commands.cue(0x190, [5, 200, 4, 70, 8, 0, 0])])
	_stage.advance(130)
	var waved: Image = await _shot()
	_check(_lit(still, Rect2i(0, 0, 1920, 1080)) > 100, "The mark is drawn: %d" % _lit(still, Rect2i(0, 0, 1920, 1080)))
	_check(waved.get_data() != still.get_data(), "Its lines are moved")
	_stage.advance(32)
	_check((await _shot()).get_data() != waved.get_data(), "and the wave travels")
	_finished = true


func _open() -> void:
	if _view != null:
		_view.queue_free()
	_stage = Stage.new()
	_view = StageView.new()
	_view.setup(_stage, _visuals)
	_view.show_behind_parent = false
	root.add_child(_view)


func _shot() -> Image:
	_view.refresh(Vector2(1920, 1080))
	for _frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _lit(image: Image, area: Rect2i) -> int:
	var count := 0
	for y in range(area.position.y, area.end.y, 3):
		for x in range(area.position.x, area.end.x, 3):
			if image.get_pixel(x, y).get_luminance() > 0.1:
				count += 1
	return count


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failed = true
		push_error(message)
	return condition
