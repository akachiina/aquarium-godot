extends SceneTree
## What the screen shows of BlurZoom, the object groups and the line wave: the stage's own view with the
## installed assets, read back from the viewport. Needs a display (gamescope in the checks).

const Stage := preload("res://story/story_stage.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Commands := preload("res://installation/story_commands.gd")
const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const BLUR_ORIGIN := Vector2i(137, 83)
const BLUR_SIZE := Vector2i(480, 270)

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
	# The rain of aqu_01_13, faded in. Fix only the test seed so a sparse
	# random arrangement can't make a correctly drawn storm fail the pixel check.
	_open()
	_stage._groups._random.seed = 31919
	var rain: Array = []
	for call: Array in [[0x1F1, [100, "Rain.spm", 0, 0, 1]], [0x1F3, [100, 1, 1]], [0x1F4, [100, -420, -180, 2280, 740]],
			[0x1F5, [100, -420, -180, 2280, -180]], [0x1F8, [100, 40, 80, -1, -1]], [0x1F7, [100, 4000, 6000, 86, 88]],
			[0x1FC, [100, 100, 3, 100, 0]]]:
		rain.append(Commands.cue(call[0], call[1]))
	_stage.play(rain)
	_check(_lit(await _shot(), Rect2i(0, 0, 1920, 600)) == 0, "Prewarmed rain starts transparent")
	_stage.advance(45) # after the native alpha ramp has started
	var first: Image = await _shot()
	_check(_lit(first, Rect2i(0, 0, 1920, 600)) > 200, "Rain is seen during the fade: %d pixels" %
		_lit(first, Rect2i(0, 0, 1920, 600)))
	_stage.advance(3)
	_check((await _shot()).get_data() != first.get_data(), "and it falls")

	# The authored vertical lines fade in before their integer displacement begins.
	for language: String in ["jp", "en"]:
		var graph := Library.read(language, "append")
		if not _check(graph.ok, "%s has the installed append script" % language):
			continue
		var beat: Dictionary = {}
		for node: Dictionary in graph.nodes:
			if node.id == "append:0082":
				beat = node
				break
		if not _check(not beat.is_empty(), "%s has the RasterXObject beat" % language):
			continue
		var cues: Array = beat.cues.filter(func(cue: Dictionary) -> bool: return cue.get("id") == 500)
		var static_cues := cues.filter(func(cue: Dictionary) -> bool: return cue.c != "raster")
		_open()
		_stage.play(static_cues)
		_stage.advance(29)
		var still: Image = await _shot()
		_check(_lit(still, Rect2i(0, 0, 1920, 1080)) > 100, "%s lines already visible" % language)
		_open()
		_stage.play(cues)
		_stage.advance(12)
		_check(_stage.picture().layers[500].alpha == 1.0, "%s icon reaches full alpha at tick 12" % language)
		_stage.advance(17)
		_check((await _shot()).get_data() == still.get_data(), "%s tick 29 is visible but stationary" % language)
		_stage.advance(101)
		var waved: Image = await _shot()
		_check(waved.get_data() != still.get_data(), "%s after the ramp its lines are moved" % language)
		_stage.advance(32)
		_check((await _shot()).get_data() != waved.get_data(), "%s the wave continues to travel" % language)
		await _authored_blur(language)
	Library.finish_prefetches()
	_finished = true


func _authored_blur(language: String) -> void:
	var runner := Runner.new(language)
	var step := runner.start("aqu_03_10")
	while step.kind == "line" and step.line.id != "aqu_03_10:0093":
		step = runner.advance()
	if not _check(step.kind == "line" and step.line.id == "aqu_03_10:0093", "%s reaches the installed blur" % language):
		return
	_open()
	_stage.restore(runner.picture())
	_check(_stage.background.row == 704, "%s carries the authored background into the pulse" % language)
	_view.position = Vector2(BLUR_ORIGIN)
	var hud := ColorRect.new()
	hud.position = Vector2(BLUR_ORIGIN + Vector2i(26, 21))
	hud.size = Vector2(8, 11)
	hud.color = Color.MAGENTA
	root.add_child(hud)
	await _blur_frame()

	step = runner.advance()
	_check(step.kind == "line" and step.line.id == "aqu_03_10:0094", "%s activates at the correct beat" % language)
	_stage.play(step.cues)
	_stage.advance(3)
	_check(_stage.blur_level == 23.0 and _stage.blur_zoom == 10.0, "%s reaches the authored 23/256 mix" % language)
	var first := await _blur_frame()
	step = runner.advance()
	_check(step.kind == "line" and step.line.id == "aqu_03_10:0095", "%s starts the overlapping authored shake" % language)
	_stage._screen_shake_random.seed = 502
	_stage.play(step.cues)
	_stage.advance(1)
	var mixed := await _blur_frame()
	var current := _view._blur._raw.get_texture().get_image()
	var affected := 0
	var mismatched := 0
	var shrink := 1984.0 / 2004.0
	for y in range(36, 250, 9):
		for x in range(20, 455, 11):
			var pixel := Vector2i(x, y)
			var half := Vector2(BLUR_SIZE) / 2.0 - Vector2.ONE * 0.5
			var previous := (Vector2(pixel) - half) * shrink + half
			var old := _interpolated(first, previous + Vector2(BLUR_ORIGIN))
			var fresh := current.get_pixelv(pixel)
			if _color_distance(old, fresh) > 3.0 / 255.0:
				affected += 1
			var expected := old.lerp(fresh, 23.0 / 256.0)
			if _color_distance(mixed.get_pixelv(BLUR_ORIGIN + pixel), expected) > 3.0 / 255.0:
				mismatched += 1
	_check(affected > 100 and mismatched == 0, "%s authored blur/shake: %d distinct samples, %d wrong" %
		[language, affected, mismatched])
	_check(mixed.get_pixelv(BLUR_ORIGIN + Vector2i(30, 26)) == Color.MAGENTA
		and mixed.get_pixelv(BLUR_ORIGIN + Vector2i(-5, 26)) == Color.BLACK,
		"%s blur doesn't touch the foreground UI or margins" % language)
	step = runner.advance()
	_check(step.kind == "line" and step.line.id == "aqu_03_10:0096", "%s reaches the original effect stop" % language)
	_stage.play(step.cues)
	_stage.advance(3)
	await _blur_frame()
	_check(_view._blur == null, "%s native off releases all render targets" % language)
	hud.queue_free()
	print("%s aqu_03_10:0094–0096 BlurZoom + shake: %d changed samples, %d mismatches" % [language, affected, mismatched])


func _blur_frame() -> Image:
	_view.refresh(Vector2(BLUR_SIZE))
	await RenderingServer.frame_pre_draw
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _interpolated(image: Image, at: Vector2) -> Color:
	var floor_at := Vector2i(at.floor())
	var fraction := at - Vector2(floor_at)
	return image.get_pixelv(floor_at).lerp(image.get_pixelv(floor_at + Vector2i.RIGHT), fraction.x).lerp(
		image.get_pixelv(floor_at + Vector2i.DOWN).lerp(image.get_pixelv(floor_at + Vector2i.ONE), fraction.x), fraction.y)


func _color_distance(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))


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
