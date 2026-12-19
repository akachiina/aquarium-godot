extends SceneTree
## Inject touch through the viewport, including the mouse events Godot generates.
## The backlog remains visible beneath Quick Jump during both presses and releases.
const Main := preload("res://app/main.tscn")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("Quick Jump touch: skipped (no installed game)")
		quit()
		return
	var settings := Settings.new()
	settings.set_values({"option_189": 190, "option_235": 235, "option_193": 193, "ui_language": "en", "tooltips": 191, "autosave_at_events": 0, "option_205": 206, "confirm_exit": 243})
	var app := Main.instantiate()
	app._saves = Saves.new("user://test-quick-jump-touch")
	root.add_child(app)
	if not check(await _until(func() -> bool: return app._screen != null and app._screen.name == "BootScreen"),
			"App boots"):
		await _done(app)
		return
	if not check(app._start_story({}, "aqu_01_01", "en"), "real English story initialized"):
		await _done(app)
		return
	if DisplayServer.get_name() != "headless":
		root.size = Vector2i(1440, 648) # 20:9 window, with the same letterbox/touch transform as a phone
	check(Input.emulate_mouse_from_touch, "Godot's project touch-to-mouse path is active")
	var story: Control = app._screen
	await _until(func() -> bool: return story.settled() and not story.presenting())
	var first_id: String = story._runner.lines.front().id
	for _i: int in 3:
		story._runner.advance()
	story._show_current(true)
	await _until(story.settled)
	var last_id: String = story._runner.lines.back().id
	check(last_id != first_id, "fixture has an earlier real beat to jump to")
	var panels := story.get_node("Panels")
	var help := panels.get_node("Help") as Label
	for index in panels.CONTROL_ROWS.size():
		if str(panels._rows[panels.CONTROL_ROWS[index]][6]).strip_edges() == "Opens the backlog.":
			panels._control_focus = index
			break
	await _until(func() -> bool: return help.visible, 1000)
	check(help.visible and help.text.strip_edges() == "Opens the backlog.", "story tooltip is visible before opening Backlog")
	story.run_command(4)
	await process_frame
	check(not help.visible, "story tooltip does not bleed through Backlog")
	var backlog := story.get_node("Backlog") as Control
	check(await _until(backlog.is_ready_for_input), "Backlog completes its entrance before accepting a tap")
	var modal := story.get_node("Confirmation") as Control
	backlog._pointer = backlog._button_rect(4).get_center()
	backlog._pointer_active = true
	await process_frame
	await process_frame
	check(backlog._help.visible, "Backlog shows EXIT's own tooltip before the question")
	story._on_backlog_system(4)
	await process_frame
	check(modal.visible and not backlog._help.visible, "Backlog EXIT does not leave its tooltip above the question")
	await _until(modal.is_ready_for_input)
	modal.answer(false)
	await _until(func() -> bool: return not modal.visible)
	var answers: Array[bool] = []
	modal.answered.connect(func(yes: bool, _skip: bool) -> void: answers.append(yes))
	for accepted: bool in [false, true]:
		backlog._select(0)
		var entry_y: float = backlog._entries[0].top - backlog._offset + 22.0
		await _tap(backlog.get_global_transform() * Vector2(830, entry_y))
		if not check(await _until(func() -> bool: return modal.visible, 1000), "tap a past line to open Quick Jump"):
			break
		check(await _until(modal.is_ready_for_input), "Quick Jump accepts touch after the native fade")
		check(backlog.visible, "backlog is still drawn underneath the confirmation")
		check(not help.visible, "story tooltip stays hidden during Quick Jump")
		var target := modal.get_node("Yes" if accepted else "No") as BaseButton
		var before := answers.size()
		await _tap(target.get_global_rect().get_center())
		if not check(await _until(func() -> bool: return not modal.visible, 850),
				"touch %s closes the modal" % target.name):
			# Red-path cleanup only. The assertion above tests viewport input, not a direct call.
			modal.answer(false)
			await _until(func() -> bool: return not modal.visible, 1000)
			continue
		check(answers.size() == before + 1 and answers.back() == accepted, "one answer for the actual tap")
		if not accepted:
			check(backlog.visible and story._runner.lines.back().id == last_id, "NO keeps backlog and story position")
			check(app._notice().message != "Quick Jump successful.", "canceling Quick Jump does not show a success notice")
		else:
			await _until(story.settled)
			check(not backlog.visible and story._runner.lines.back().id == first_id, "YES jumps to the chosen beat")
			check(app._notice().message == "Quick Jump successful.", "successful Quick Jump uses the shared notice")
	await _until(func() -> bool: return help.visible, 1000)
	check(help.visible, "story tooltips can show again after Quick Jump")
	await _done(app)


func _tap(logical: Vector2) -> void:
	var physical := root.get_final_transform() * logical
	for pressed: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.index = 0
		touch.position = physical
		touch.pressed = pressed
		Input.parse_input_event(touch)
		Input.flush_buffered_events()
		await process_frame
		await create_timer(0.06).timeout


func _until(condition: Callable, milliseconds := 16000) -> bool:
	var end := Time.get_ticks_msec() + milliseconds
	while not condition.call() and Time.get_ticks_msec() < end:
		await process_frame
	return condition.call()


func check(ok: bool, note: String) -> bool:
	if not ok:
		failures += 1
		push_error(note)
	return ok


func _done(app: Node) -> void:
	app.queue_free()
	await process_frame
	print("Quick Jump touch: ", failures, " failures")
	quit(int(failures > 0))
