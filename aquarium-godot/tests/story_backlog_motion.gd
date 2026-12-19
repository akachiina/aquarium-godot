extends SceneTree
## Backlog's content, glyphs and scroll slide share the clock, not the duration.
const Backlog := preload("res://story/story_backlog.gd")
const Settings := preload("res://config/settings.gd")
var failures := 0
var jumps := 0


func _initialize() -> void:
	await process_frame
	var settings := Settings.new("user://test-backlog-motion.cfg")
	var backlog := Backlog.new()
	root.add_child(backlog)
	backlog.hide()
	backlog.set_process(false)
	backlog._rows_clip.hide()
	backlog._settings = settings
	backlog.jump_requested.connect(func(_index: int) -> void: jumps += 1)
	backlog.open([], -1)
	_check(not backlog.visible, "empty history is not shown")
	var activate := InputEventAction.new()
	activate.action = &"ui_accept"
	activate.pressed = true
	for sample: Array in [[0, 16, 12], [50, 8, 6], [100, 1, 1]]:
		var n: int = sample[1]
		var m: int = sample[2]
		settings.set_value("menu_animation_speed", sample[0])
		backlog.open([{"options": ["fixture"], "chosen": 0}], 0)
		backlog._transition.pause()
		_check(backlog._body_ticks == n and backlog._text_ticks == m, "native durations")
		_check(backlog.visible and backlog._background_alpha == 0.0
			and backlog._scroll_offset == 45, "the backdrop and scrollbar begin hidden")
		backlog.handle_event(activate)
		_check(jumps == 0, "no selection during entry")
		backlog._transition.custom_step(m / 60.0)
		_check(backlog._text_alpha == 1.0, "text arrives at its own final tick")
		if m < n:
			_check(backlog._background_alpha < 1.0, "body is still transitioning after glyphs")
			backlog._transition.custom_step((n - m) / 60.0 + 0.00001)
		_check(backlog.is_ready_for_input() and backlog._scroll_offset == 0, "input returns only at the end")
		backlog._close()
		backlog._transition.pause()
		backlog.handle_event(activate)
		_check(jumps == 0 and backlog.visible, "outgoing backlog still guards the story")
		var t := n / 2
		if t > 0:
			backlog._transition.custom_step(t / 60.0)
			_check(is_equal_approx(backlog._background_alpha, 128.0 / 255.0)
				and backlog._scroll_offset == 23 and backlog.visible, "mid-exit body/scroll keep native integer timing")
		if m < n:
			backlog._transition.custom_step((m - t) / 60.0)
			_check(backlog._text_alpha == 0.0 and backlog._background_alpha > 0.0,
				"outgoing glyphs disappear before the backdrop")
			t = m
		backlog._transition.custom_step((n - t) / 60.0 + 0.00001)
		_check(not backlog.visible, "backlog is removed at the end of the exit")
	backlog.queue_free()
	await process_frame
	print("Backlog motion: %d failures" % failures)
	quit(int(failures > 0))


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
