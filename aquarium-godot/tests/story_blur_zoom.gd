extends SceneTree
## Compatibility renderer oracle: sampling earlier frames is not the same as sampling more
## pixels from the current one. These generated colors contain no installed game art.

const Stage := preload("res://story/story_stage.gd")
const View := preload("res://story/story_stage_view.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Commands := preload("res://installation/story_commands.gd")
const SIZE := Vector2i(320, 180)
const ORIGIN := Vector2i(83, 41)
const SAMPLE := Vector2i(120, 90)
const LEVEL := 23.0 / 256.0

var _stage := Stage.new()
var _view := View.new()
var _raw := ColorRect.new()
var _marker := ColorRect.new()
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("(skipped: BlurZoom needs a renderer)")
		quit()
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(500, 300)
	var background := ColorRect.new()
	background.color = Color(0.17, 0.83, 0.37)
	background.size = Vector2(root.size)
	root.add_child(background)
	_view.setup(_stage, Visuals.new())
	_view.show_behind_parent = false
	_view.position = Vector2(ORIGIN)
	root.add_child(_view)
	_raw.color = Color.RED
	_raw.size = Vector2(SIZE)
	_view._new.add_child(_raw)
	_view.refresh(Vector2(SIZE))
	await _frame()

	_start()
	var first := await _frame()
	_pixel(first, SAMPLE, Color.RED, "First active frame seeds the surface in full")
	_raw.color = Color.BLUE
	var second := await _frame()
	_pixel(second, SAMPLE, Color.RED.lerp(Color.BLUE, LEVEL), "Second active frame remembers red")
	# History must also advance when the content doesn't call refresh() again.
	var third := await _frame()
	_pixel(third, SAMPLE, Color.RED.lerp(Color.BLUE, 1.0 - pow(1.0 - LEVEL, 2.0)),
		"One recurrence per rendered frame")
	_pixel(third, Vector2i(-3, 10), background.color, "Backdrop outside translated stage is untouched")

	_stop()
	var stopped := await _frame()
	_pixel(stopped, SAMPLE, Color.BLUE, "Disabling removes the afterimage immediately")
	_raw.color = Color.BLACK
	_marker.color = Color.WHITE
	_marker.position = Vector2(300, 50)
	_marker.size = Vector2(1, 80)
	_raw.add_child(_marker)
	_start()
	_pixel(await _frame(), Vector2i(300, 90), Color.WHITE, "New effect drops previous history")
	_marker.hide()
	var enlarged := await _frame()
	# Zoom is in 1920x1080 stage pixels: 20/1984 growth shifts this stripe's center from
	# 300.5 to 301.916. At x=301.5, linear sampling recovers ~59% of the old stripe.
	_pixel(enlarged, Vector2i(301, 90), Color(0.54, 0.54, 0.54), "Growth is centered on the stage, not the window", 0.08)
	_pixel(enlarged, Vector2i(300, 90), Color.BLACK, "Previous sample isn't left at its old location", 0.05)
	_raw.color = Color.YELLOW
	_view.refresh(Vector2(245, 138))
	var resized := await _frame()
	_pixel(resized, SAMPLE, Color.YELLOW, "Resizing an active effect seeds the new surface")
	_pixel(resized, Vector2i(263, 90), background.color, "Resizing clips to the new stage")
	var saved := _stage.state()
	_raw.color = Color.CYAN
	_stage.restore(saved)
	_view.refresh(Vector2(245, 138))
	_pixel(await _frame(), SAMPLE, Color.CYAN, "Restoring active → active does not import old pixels")
	_raw.color = Color.BLACK
	_stop()
	_pixel(await _frame(), SAMPLE, Color.BLACK, "Second off also restores the raw stage")
	print("BlurZoom temporal rendering: %d failures" % _failures)
	quit(1 if _failures else 0)


func _start() -> void:
	_stage.play([Commands.cue(0xFF, [10, 10, 10, 0])])
	_stage.advance(6)
	_view.refresh(Vector2(SIZE))


func _stop() -> void:
	_stage.play([Commands.cue(0xFF, [10, 0, 0, 0])])
	_stage.advance(6)
	_view.refresh(Vector2(SIZE))


func _frame() -> Image:
	await RenderingServer.frame_pre_draw
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _pixel(image: Image, local: Vector2i, expected: Color, message: String, tolerance := 0.02) -> void:
	var seen := image.get_pixelv(ORIGIN + local)
	if absf(seen.r - expected.r) > tolerance or absf(seen.g - expected.g) > tolerance \
			or absf(seen.b - expected.b) > tolerance:
		_failures += 1
		push_error("%s: expected %s, saw %s" % [message, expected, seen])
