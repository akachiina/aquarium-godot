extends SceneTree
## Run with a disposable user profile. The optional "ui" case needs installed PACs.
const Capture := preload("res://diagnostics/performance_capture.gd")
const Tools := preload("res://diagnostics/performance_tools.gd")
const Driver := preload("res://tests/ui_driver.gd")
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		push_error(why)

func _run() -> void:
	var cap := Capture.new()
	check(not cap.frame(10), "disabled sampling has no effects")
	cap.start(1000)
	check(cap.frame(1000), "first callback does not invent a frame but collects counters")
	var now := 1000
	for i in 97:
		now += 16667
		cap.frame(now)
	now += 34999
	cap.frame(now)
	now += 100123
	cap.frame(now)
	now += 3_000_001
	cap.frame(now)
	var r := cap.report(now)
	check(r.frame_intervals == 100 and r.p50_upper_ms == 17 and r.p95_upper_ms == 17 and r.p99_upper_ms == 101, "full-run quantile upper bounds")
	check(r.over_16_667_ms == 3 and r.over_33_333_ms == 3 and r.at_least_100_ms == 2, "thresholds use raw microseconds")
	check(r.histogram_upper_ms.get(">2000") == 1 and r.worst_foreground_intervals.size() == 3 and r.worst_foreground_intervals[0].usec == 3_000_001, "rare late callbacks retain their timestamps for correlation")
	check(absf(float(r.max_ms) - 3000.001) < 0.0001, "overflow interval remains measurable")
	cap.story_step("aqu_02_11:0015", [{"c":"icon"}, {"c":"private-name.png"}])
	cap.cue_run(&"icon")
	cap.worker_completed(900, 6000) # began before capture
	cap.worker_completed(1200, 6200)
	cap.span(&"texture_upload_call", 5000)
	cap.accept_input(now + 1)
	now += 4_000_000
	cap.frame(now)
	var spike: Dictionary = cap.report(now).worst_foreground_intervals.front()
	check(spike.last_beat == "aqu_02_11:0015" and spike.incoming_cue_types == [&"icon"] and spike.executed_cues.icon == 1, "script context and executed cue classes survive worst-frame retention")
	check(not spike.operations.has("worker_image_build") and cap.report(now).operation_totals.worker_image_build.calls == 1 and cap.report(now).longest_worker_image_build.start_ms == 0.2, "worker elapsed is not charged to the collecting frame or another capture")
	check(spike.operations.texture_upload_call.usec == 5000 and spike.accepted_inputs == 1, "work completed before the next callback belongs to its interval")
	cap.story_step("/private/example:1234", [])
	check(cap.beat.is_empty(), "non-script identifiers never enter diagnostics")
	cap.reset_clock()
	now += 10_000_000
	cap.frame(now)
	check(cap.report(now).frame_intervals == 101, "background gap is not counted as a frame")
	for i in 140:
		cap.mark(&"title_attached", now + i)
		cap.sample(now + i, {"scene_nodes": i, "engine_allocator_bytes": null})
	r = cap.report(now+140)
	check(r.events.size() == 128 and r.samples.size() == 90 and r.events_discarded == 12 and r.samples_discarded == 50, "bounded event and counter retention")
	check(r.sample_peaks.scene_nodes == 139 and not r.sample_peaks.has("engine_allocator_bytes"), "available/unknown counters are distinct")
	if "ui" in OS.get_cmdline_user_args():
		await _ui()
	print("Performance diagnostics: ", failures, " failures")
	quit(int(failures > 0))

func _ui() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		check(false, "installed game is required for requested UI exercise")
		return
	# Do not touch any existing capture, startup setting, or profile used by a player.
	if FileAccess.file_exists(Tools.REPORT) or FileAccess.file_exists(Tools.NEXT_LAUNCH):
		check(false, "use a disposable profile with no prior diagnostic report")
		return
	var ui := Driver.new(self)
	root.size = Vector2i(1920, 1080)
	var app = (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(app)
	await ui.seconds(0.6)
	app._settings.set_value("ui_language", "jp" if "jp" in OS.get_cmdline_user_args() else "en")
	app._title()
	await ui.seconds(2.2)
	var tools: Tools = app._diagnostics
	check(not tools.capture.active and not tools.is_processing() and not FileAccess.file_exists(Tools.REPORT), "opt-in is off, no polling or file")
	var corner := Vector2(1790, 105)
	_touch(corner, true)
	_touch(corner, false)
	await ui.frames(2)
	check(tools._dialog == null, "ordinary taps never open diagnostics")
	_touch(corner, true)
	await ui.seconds(2.1)
	_touch(corner, false)
	await ui.frames(4)
	if not is_instance_valid(tools._dialog) or not tools._dialog.visible:
		check(false, "real touch through title viewport did not open developer tools")
		app.queue_free()
		await process_frame
		return
	var box: AcceptDialog = tools._dialog
	await _button(box, tools._capture_btn)
	check(tools.capture.active and tools.is_processing(), "recording starts via dialog button")
	await ui.frames(3)
	box.hide()
	# parse_input_event enters at the window boundary; viewport.push_input is already downstream.
	for down: bool in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = root.get_final_transform() * Vector2(400, 150)
		touch.pressed = down
		Input.parse_input_event(touch)
		Input.flush_buffered_events()
		await ui.frames(1)
	await ui.seconds(5.2)
	app._config(false)
	await ui.seconds(0.4)
	app._close_config()
	await ui.seconds(0.2)
	check(app._start_story({}, "", "jp" if "jp" in OS.get_cmdline_user_args() else "en"), "real opening loads")
	await ui.seconds(2)
	for i in 5:
		await ui.press(Vector2(950, 480))
		await ui.seconds(0.2)
	check(not tools.capture.beat.is_empty(), "real story position recorded, without its dialogue")
	check(tools.capture.totals.has(&"accepted_input_to_post_draw"), "viewport input is correlated with a completed draw callback")
	check(tools.capture.totals.has(&"view_refresh_call"), "real stage application is timed")
	app._title()
	await ui.seconds(2)
	tools.open_tools()
	await ui.frames(2)
	await _button(box, tools._capture_btn)
	if not FileAccess.file_exists(Tools.REPORT):
		check(false, "report missing after stop")
		app.queue_free()
		await process_frame
		return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Tools.REPORT))
	check(not tools.capture.active and not tools.is_processing() and data.get("frame_intervals", 0) > 0, "stopping saves valid frame intervals")
	check(not data.get("samples", []).is_empty() and data.samples[0].values.has("cache_retained"), "runtime report includes live cache counters")
	check(data.samples.any(func(s): return s.values.window_input.exclusive_popup)
		and data.samples.any(func(s): return not s.values.window_input.exclusive_popup and s.values.window_input.down >= 1 and s.values.window_input.up >= 1),
		"window sample distinguishes modal ownership and records real taps outside the popup")
	check(data.events.any(func(e): return e.event == "config_open_begin") and data.events.any(func(e): return e.event == "config_attached"), "real CONFIG transition is instrumented")
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		await _button(box, tools._copy_btn)
		check(DisplayServer.clipboard_get() == FileAccess.get_file_as_string(Tools.REPORT), "clipboard export equals stored JSON")
	await _button(box, tools._arm_btn)
	check(FileAccess.file_exists(Tools.NEXT_LAUNCH), "one-shot launch was armed")
	app.queue_free()
	await process_frame
	var next := Tools.new()
	root.add_child(next)
	await ui.frames(3)
	check(next.capture.active and not FileAccess.file_exists(Tools.NEXT_LAUNCH), "next run consumes marker and captures")
	next.queue_free()
	await process_frame

func _button(box: Window, button: Button) -> void:
	# Embedded windows receive hit tests from the containing viewport.
	check(box.is_embedded(), "test expects embedded game dialogs")
	var point := Vector2(box.position) + button.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	await process_frame
	for pressed: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.position = point
		ev.global_position = point
		ev.pressed = pressed
		root.push_input(ev, true)
		await process_frame
	await process_frame

func _touch(pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 0
	ev.position = pos
	ev.pressed = pressed
	root.push_input(ev, true)
