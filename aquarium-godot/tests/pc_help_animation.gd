extends SceneTree
## Read the shared CHelpChip animation without depending on frame scheduling.
const Help := preload("res://presentation/pc_help.gd")
const Settings := preload("res://config/settings.gd")
const BOUNDS := Rect2(220, 120, 125, 34)
const SPACE := Vector2(640, 360)
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var settings := Settings.new("user://test-pc-help.cfg")
	settings.set_value("menu_animation_speed", 50)
	var tip := Help.new()
	root.add_child(tip)
	tip.setup("user://game", ThemeDB.fallback_font, settings)
	tip.present("Open the backlog", BOUNDS, SPACE, 1)
	var place := tip.position
	_check(tip.visible and tip.scale == Vector2.ONE * (288.0 / 256.0) and tip.modulate.a == 0.0,
		"a fresh help chip begins transparent and enlarged")
	_check(tip.pivot_offset == tip.size / 2.0, "the scale center is the chip's center")
	tip._process(1.0 / 60.0)
	_check(tip.scale == Vector2.ONE * (281.0 / 256.0) and tip.modulate.a == 56.0 / 256.0,
		"one tick uses the native integer scale and alpha")
	for tick in 3:
		# Every-frame calls while the pointer stays on one control must not restart the tween.
		tip.present("Open the backlog", BOUNDS, SPACE, 1)
		tip._process(1.0 / 60.0)
	_check(tip.position == place and tip.scale == Vector2.ONE * (265.0 / 256.0)
		and tip.modulate.a == 184.0 / 256.0, "the fourth tick remains anchored with triangular easing")
	for tick in 4:
		tip._process(1.0 / 60.0)
	_check(tip.modulate.a == 1.0 and tip.scale == Vector2.ONE and not tip.is_processing(),
		"the stationary hold draws at natural size and stops updating")
	tip.present("Open the backlog", BOUNDS, SPACE, 2)
	_check(tip.modulate.a == 0.0, "another control restarts even when the localized label is the same")
	tip.present("", Rect2(), SPACE)
	_check(not tip.visible and not tip.is_processing(), "losing selection removes the chip immediately")
	settings.set_value("menu_animation_speed", 100)
	tip.present("LOAD", BOUNDS, SPACE)
	tip._process(1.0 / 60.0)
	_check(tip.visible and tip.modulate.a == 1.0 and not tip.is_processing(),
		"maximum menu speed still uses one native tick")
	tip.queue_free()
	await process_frame
	print("PC tooltip animation: %d failures" % _failures)
	quit(int(_failures > 0))


func _check(ok: bool, note: String) -> void:
	if not ok:
		_failures += 1
		push_error(note)
