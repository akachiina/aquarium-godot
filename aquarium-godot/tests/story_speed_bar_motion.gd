extends SceneTree
## Run on an installed profile with a display. Render the real panel artwork on black
## and send mouse/touch events through the viewport, advancing its 60 Hz clock by hand.
const Panels := preload("res://story/story_panels.gd")
const Settings := preload("res://config/settings.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Saves := preload("res://story/story_saves.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const Story := preload("res://story/story_screen.tscn")
const Driver := preload("res://tests/ui_driver.gd")
var panel := Panels.new()
var failures := 0
var closes := 0
var glow_draws := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	RenderingServer.set_default_clear_color(Color.BLACK)
	var language := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	var settings := Settings.new("user://test-speed-bar.cfg")
	settings.set_values({"menu_animation_speed": 50, "save_panel": 147, "quick_config_panel": 149,
		"auto_speed": 50, "skip_speed": 50})
	if not panel.setup("user://game", language, settings, ThemeDB.fallback_font):
		printerr("Installed speed bar atlases required")
		panel.free()
		quit(1)
		return
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.set_process(false)
	panel.gui_input.connect(func(event: InputEvent) -> void: panel.handle_event(event))
	panel.speed_closed.connect(func() -> void: closes += 1)
	pointer(Vector2(600, 700))
	panel.set_speed_mode("auto_speed")
	var start := await picture()
	ticks(1)
	var early := await picture()
	touch(Vector2(1665, 1054)) # Above the moving bar; must not close Auto.
	check(closes == 0, "hidden close button cannot be hit through future bounds")
	ticks(3)
	var mid := await picture()
	ticks(4)
	var steady := await picture()
	var start_y := edge(start)
	var end_y := edge(steady)
	check(start_y == -1 and end_y >= 1044 and end_y < 1052, "initially invisible, then settled in the authored strip")
	check(edge(early) == end_y + 28 and edge(mid) == end_y + 10,
		"eight-tick decelerating travel, measured on real art (early/middle/end %s/%s/%s)" % [edge(early), edge(mid), end_y])
	var sx := 1420
	var color := steady.get_pixel(sx, 1050)
	check(color.v > 0.6 and absf(early.get_pixel(sx, 1078).v - color.v * 0.125) < 0.055
		and absf(mid.get_pixel(sx, 1060).v - color.v * 0.5) < 0.055, "opacity fades independently of position")
	touch(Vector2(1665, 1054))
	check(closes == 1, "settled close button receives a viewport touch")
	touch(Vector2(1600, 1054)) # Unpin Auto, but not Skip.
	pointer(Vector2(1150, 1065))
	ticks(4)
	var exiting := await picture()
	check(edge(exiting) == end_y + 26, "left of the original activation strip does not keep Auto open")
	pointer(Vector2(1500, 1050))
	ticks(1)
	var reversed := await picture()
	check(edge(reversed) >= end_y + 19 and edge(reversed) <= end_y + 21,
		"interrupting exit restarts eased travel from the current position")
	pointer(Vector2(600, 700))
	panel.set_speed_mode("skip_speed")
	ticks(8)
	var skip := await picture()
	check(edge(skip) != -1, "Skip has its own default pin even after Auto was unpinned")
	panel.set_speed_mode("")
	ticks(4)
	check(edge(await picture()) != -1, "outgoing Skip art survives mode deactivation")
	ticks(4)
	check(edge(await picture()) == -1, "outgoing bar gone at the end")
	panel._glow.draw.connect(func() -> void: glow_draws += 1)
	pointer(Vector2(1490, 1060))
	ticks(8)
	pointer(panel._control_bounds(panel.CONTROL_ROWS.find(10)).get_center())
	ticks(4)
	await RenderingServer.frame_post_draw
	check(glow_draws > 0, "hover still redraws the focused button")
	pointer(Vector2(600, 700))
	ticks(12)
	await RenderingServer.frame_post_draw
	glow_draws = 0
	for i in 12:
		ticks(1)
		await RenderingServer.frame_post_draw
	check(glow_draws == 0, "idle highlight requested %d unnecessary draws in 12 rendered frames" % glow_draws)
	panel.queue_free()
	await process_frame
	await reopened_pin(language, settings, false)
	await reopened_pin(language, Settings.new("user://test-speed-bar.cfg"), true)
	await story_inputs(language, settings)
	print("Speed bar motion ", language, ": ", failures, " failures")
	quit(int(failures != 0))


func reopened_pin(language: String, settings: Settings, expected: bool) -> void:
	panel = Panels.new()
	if not panel.setup("user://game", language, settings, ThemeDB.fallback_font):
		check(false, "reopen installed panels")
		panel.free()
		return
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.set_process(false)
	panel.set_speed_mode("auto_speed")
	ticks(8) # No pointer in the bottom edge; only the pin could show the art.
	check((edge(await picture()) >= 0) == expected, "pin retained in-session but not across fresh settings")
	panel.queue_free()
	await process_frame


func story_inputs(language: String, settings: Settings) -> void:
	var story := Story.instantiate()
	story.first_scene = "aqu_01_05"
	story.begin_on_ready = false # Restore past the chapter video to its first unlocked dialogue.
	settings.set_values({"auto_speed": 0, "skip_speed": 0, "skip_mode": 280,
		"menu_animation_speed": 50, "text_speed": 100, "tooltips": 192, "autosave_at_events": 0})
	var saves := Saves.new("user://test-speed-bar-saves")
	if not story.setup(Assets.new("user://game"), settings, language, saves):
		check(false, "real story setup")
		story.free()
		return
	root.add_child(story)
	story.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var runner := Runner.new(language)
	runner.start(story.first_scene)
	runner.advance()
	check(story.restore(runner.snapshot(true)), "restore real playable beat past the chapter video")
	var ui := Driver.new(self)
	var until := Time.get_ticks_msec() + 10000
	while (not story.settled() or story.presenting()) and Time.get_ticks_msec() < until:
		await process_frame
	var live: Control = story.get_node("Panels")
	check(live.is_visible_in_tree(), "authored story panel is available")
	for row: int in [10, 11]:
		await ui.move(Vector2(800, 800))
		await ui.move(Vector2(1490, 1060))
		var timeout := Time.get_ticks_msec() + 3000
		while live.get("_control_progress") < 0.999 and Time.get_ticks_msec() < timeout:
			await process_frame
		var index: int = live.CONTROL_ROWS.find(row)
		var bounds: Rect2 = live._control_bounds(index)
		await ui.press(bounds.get_center())
		var mode := "auto_speed" if row == 10 else "skip_speed"
		check(story.get("_speed_mode") == mode, "original control button activates " + mode)
		await ui.move(Vector2(1500, 1054)) # Auto is unpinned: reveal it before touching Close.
		await ui.seconds(0.2)
		touch(Vector2(1665, 1054))
		check(story.get("_speed_mode") == "", "viewport touch of the speed bar closes " + mode)
	story.queue_free()
	await ui.frames(3)
	Visuals.release()
	Assets.release()
	saves.cards.finish()
	Library.finish_prefetches()


func pointer(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	root.push_input(event, true)


func touch(at: Vector2) -> void:
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = at
		event.pressed = pressed
		root.push_input(event, true)


func ticks(count: int) -> void:
	for _i in count:
		panel._process(1.0 / 60.0)


func picture() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func edge(image: Image) -> int:
	for y in range(1044, 1080):
		for x in range(1320, 1460, 4):
			if image.get_pixel(x, y).v > 0.025:
				return y
	return -1


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", what)
