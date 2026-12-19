extends SceneTree
## Reads back the real StageView's RuleCrossFade from a small viewport. Needs a display.

const Stage := preload("res://story/story_stage.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Visuals := preload("res://story/story_visuals.gd")
const SIZE := Vector2i(96, 96)
const ORIGIN := Vector2i(24, 16)
const OLD := Color8(28, 64, 176)
const NEW := Color8(172, 41, 26)
const OUTSIDE := Color8(11, 103, 52)

var _failures := 0
var _viewport: SubViewport
var _stage: Stage
var _view: StageView


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(152, 128)
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	_rect(_viewport, OUTSIDE, Vector2.ZERO, Vector2(_viewport.size))
	_stage = Stage.new()
	_view = StageView.new()
	_view.show_behind_parent = false
	_view.position = Vector2(ORIGIN)
	_viewport.add_child(_view)
	var visuals := Visuals.new()
	_view.setup(_stage, visuals)
	# Replace only the artwork. The stage normally draws an opaque black background.
	_view._old.draw.disconnect(_view._draw_old)
	_view._new.draw.disconnect(_view._draw_new)
	var rule := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_L8)
	rule.fill_rect(Rect2i(0, 0, 32, SIZE.y), Color.BLACK)
	rule.fill_rect(Rect2i(32, 0, 32, SIZE.y), Color8(128, 128, 128))
	rule.fill_rect(Rect2i(64, 0, 32, SIZE.y), Color.WHITE)
	visuals._rules[1] = ImageTexture.create_from_image(rule)
	_rect(_view._old, OLD, Vector2.ZERO, Vector2(SIZE))
	_rect(_view._new, NEW, Vector2.ZERO, Vector2(96, 48))
	_rect(_view._new, Color(NEW, 0.5), Vector2(0, 56), Vector2(96, 16))
	_stage.play([{"c": "crossfade", "mask": 1, "frames": 30, "wait": true}])

	var frame: Image = await _snapshot()
	_pixel(frame, Vector2i(80, 24), OLD, "At tick 0 the old picture is still visible")
	_stage.advance(15)
	frame = await _snapshot()
	_pixel(frame, Vector2i(16, 24), OLD, "Black rule keeps the old picture")
	_pixel(frame, Vector2i(48, 24), OLD.lerp(NEW, 128.0 / 255.0), "Gray rule mixes the two pictures, not white")
	_pixel(frame, Vector2i(80, 24), NEW, "White rule draws the real new picture")
	_pixel(frame, Vector2i(80, 52), OLD, "A transparent part of the group leaves the old picture")
	_pixel(frame, Vector2i(104, 24), OUTSIDE, "Outside the stage is untouched")

	# The white part must match Godot's ordinary CanvasGroup, including its handling of blended alpha.
	# A solid color alone cannot catch a missing unpremultiply.
	var active: Dictionary = _stage.transition
	active.erase("mask")
	active.elapsed = 30.0
	var ordinary: Image = await _snapshot()
	var translucent := ordinary.get_pixelv(ORIGIN + Vector2i(80, 60))
	_pixel(frame, Vector2i(80, 60), translucent, "White mask preserves the composed translucent child")
	_pixel(frame, Vector2i(48, 60), OLD.lerp(translucent, 128.0 / 255.0), "Gray mask also attenuates composed alpha")
	active["mask"] = 1
	active.elapsed = 15.0
	_stage.advance(15)
	frame = await _snapshot()
	_pixel(frame, Vector2i(16, 24), NEW, "The masked crossfade finishes on the new picture")
	_pixel(frame, Vector2i(80, 84), OUTSIDE, "The old picture no longer covers an empty part")

	# The direct stage must not keep an old blend or disturb the draw subtree on re-entry.
	var display_exits := [0]
	_view._new.tree_exiting.connect(func() -> void: display_exits[0] += 1, CONNECT_ONE_SHOT)
	_stage.play([{"c": "crossfade", "frames": 30, "wait": true}])
	_stage.advance(15)
	frame = await _snapshot()
	_pixel(frame, Vector2i(16, 24), OLD.lerp(NEW, 0.5), "Ordinary fade returns after the direct stage")
	_stage.advance(15)
	frame = await _snapshot()
	_pixel(frame, Vector2i(16, 24), NEW, "Ordinary fade returns to the direct stage")
	if display_exits[0] != 0:
		_failures += 1
		push_error("Toggling compositing must not detach the live display subtree")

	var game_root := OS.get_environment("AQUARIUM_RULE_TEST_GAME")
	if not game_root.is_empty():
		await _test_real_rule(visuals, game_root)
	if _failures == 0:
		print("RuleCrossFade viewport pixels passed")
	quit(1 if _failures else 0)


func _test_real_rule(visuals: Visuals, game_root: String) -> void:
	visuals._root = game_root
	var rule := visuals.rule(8)
	if rule == null:
		_failures += 1
		push_error("Rule08 could not be read from AQUARIUM_RULE_TEST_GAME")
		return
	_stage.play([{"c": "crossfade", "mask": 8, "frames": 30, "wait": true}])
	_stage.advance(15)
	var frame: Image = await _snapshot()
	var rule_image := rule.get_image()
	for sample: Vector2i in [Vector2i(8, 24), Vector2i(48, 24), Vector2i(88, 24)]:
		var at := Vector2i((Vector2(sample) + Vector2(0.5, 0.5)) * Vector2(rule.get_size()) / Vector2(SIZE))
		var alpha := rule_image.get_pixelv(at).r
		_pixel(frame, sample, OLD.lerp(NEW, alpha), "Rule08 samples its actual gray value at %s" % str(sample), 0.035)
	print("Checked installed Rule08 at three interior points")


func _rect(parent: Node, color: Color, position: Vector2, size: Vector2) -> void:
	var rect := ColorRect.new()
	rect.color = color
	rect.position = position
	rect.size = size
	parent.add_child(rect)


func _snapshot() -> Image:
	_view.refresh(Vector2(SIZE))
	await process_frame
	await RenderingServer.frame_post_draw
	return _viewport.get_texture().get_image()


func _pixel(image: Image, local: Vector2i, expected: Color, label: String, tolerance := 0.018) -> void:
	var actual := image.get_pixelv(ORIGIN + local)
	if absf(actual.r - expected.r) > tolerance or absf(actual.g - expected.g) > tolerance \
		or absf(actual.b - expected.b) > tolerance:
		_failures += 1
		push_error("%s: expected %s, saw %s" % [label, str(expected), str(actual)])
