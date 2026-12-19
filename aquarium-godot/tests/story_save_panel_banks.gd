extends SceneTree
## Send the same touch/mouse events as the story through a viewport carrying the installed Save Panel.
const Main := preload("res://app/main.tscn")
const Runner := preload("res://story/story_runner.gd")
const Driver := preload("res://tests/ui_driver.gd")
const Panels := preload("res://story/story_panels.gd")
const Cards := preload("res://story/story_save_cards.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Visuals := preload("res://story/story_visuals.gd")
var panel := Panels.new()
var failures := 0
var actions := []
var denials := []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	var language := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	var settings := Settings.new("user://test-panel-%d.cfg" % OS.get_process_id())
	settings.set_values({"ui_language": language, "save_panel": 146, "option_150": 150})
	var saves := Saves.new("user://test-panel-%d" % OS.get_process_id())
	var visuals := Visuals.new()
	if not panel.setup("user://game", language, settings, ThemeDB.fallback_font):
		printerr("Installed save artwork required")
		panel.free()
		quit(1)
		return
	panel.save_cards = Cards.new(panel.save_atlas(), saves, ThemeDB.fallback_font, visuals, language)
	panel.new_icon = Panels.load_atlas("user://game", "newicon", language)
	root.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.set_process(false)
	panel.gui_input.connect(func(event: InputEvent) -> void:
		if panel.handle_event(event):
			panel.accept_event())
	panel.slot_failed.connect(func(key: String, slot: int) -> void: denials.append([key, slot]))
	panel.slot_lock_requested.connect(saves.toggle_lock)
	panel.slot_requested.connect(func(slot: int, save: bool) -> void: actions.append([slot, save]))
	await panel_pin_art(language)
	await preview_lifecycle()
	move(Vector2(1900, 55))
	ticks(10)
	check(await matches_plate(Color.WHITE), "manual empty slot uses white art")
	click(MOUSE_BUTTON_MIDDLE, 94)
	move(Vector2(1900, 55))
	ticks(10)
	check(await matches_plate(Color8(85, 180, 231)), "middle-click marks a manual slot blue")
	click(MOUSE_BUTTON_LEFT, 94)
	check(denials.pop_back() == ["MSG_SAVE_PROTECT", 0] and actions.is_empty(), "protected manual write rejected before confirmation")
	click(MOUSE_BUTTON_MIDDLE, 94)
	click(MOUSE_BUTTON_LEFT, 94)
	check(actions.pop_back() == [1, true], "unlocked slot reuses manual save")
	for i in 10:
		click(MOUSE_BUTTON_WHEEL_DOWN, 55)
	move(Vector2(1900, 94))
	check(panel.preview_slot() == 121, "scroll reaches Auto 1")
	click(MOUSE_BUTTON_RIGHT, 94)
	check(denials.pop_back() == ["MSG_SAVE_NOTFOUND_SAVENO", 121], "empty Auto reports missing slot")
	click(MOUSE_BUTTON_MIDDLE, 94)
	check(denials.pop_back() == ["MSG_SAVE_CANT_REMOVE_PROTECT", 0], "Auto cannot be unlocked")
	var touch := InputEventScreenTouch.new()
	touch.position = Vector2(1900, 94)
	touch.pressed = true
	root.push_input(touch, true)
	touch.pressed = false
	root.push_input(touch, true)
	check(denials.pop_back() == ["MSG_SAVE_PROTECT", 0] and actions.is_empty()
		and saves.stored(121).is_empty(), "touch does not write, confirm or load a protected slot")
	move(Vector2(1900, 55))
	ticks(12)
	check(await matches_plate(Color8(85, 180, 231)), "Auto slots are blue even without any save")
	click(MOUSE_BUTTON_LEFT, 1000)
	move(Vector2(1900, 94))
	check(panel.preview_slot() == 133, "Auto 13 on the next page")
	click(MOUSE_BUTTON_LEFT, 1000)
	click(MOUSE_BUTTON_WHEEL_DOWN, 55)
	move(Vector2(1900, 940))
	check(panel.preview_slot() == 156, "last page ends at Quick 12")
	move(Vector2(1900, 55))
	ticks(12)
	check(await matches_plate(Color8(85, 180, 231)), "Quick bank uses protected blue artwork")
	click(MOUSE_BUTTON_LEFT, 30)
	move(Vector2(1900, 94))
	check(panel.preview_slot() == 133, "up arrow returns to Auto 13")
	panel.free()
	saves.cards.finish()
	visuals.let_go()
	await story_load(language)
	Visuals.release()
	Assets.release()
	print("Save Panel banks ", language, ": ", failures, " failures")
	quit(int(failures != 0))


func preview_lifecycle() -> void:
	var position := Vector2(1900, 94)
	var touch := InputEventScreenTouch.new()
	touch.position = position
	touch.pressed = true
	root.push_input(touch, true)
	ticks(18)
	check(panel.preview_slot() == 1, "finger reveals and previews the first slot")
	touch.pressed = false
	root.push_input(touch, true)
	check(not panel.has_key_focus() and panel.preview_slot() == -1,
		"releasing the screen leaves no hover or keyboard focus")
	var drag := InputEventScreenDrag.new()
	touch.pressed = true
	touch.position = Vector2(1900, 55)
	root.push_input(touch, true)
	drag.position = position
	root.push_input(drag, true)
	ticks(4)
	check(panel.preview_slot() == 1, "drag over first tab previews it")
	drag.position = Vector2(1500, 590)
	root.push_input(drag, true)
	check(panel.preview_slot() == -1, "dragging to story dismisses the preview before release")
	touch.position = drag.position
	touch.pressed = false
	root.push_input(touch, true)
	ticks(16)
	move(Vector2(1900, 55))
	ticks(16)
	await RenderingServer.frame_post_draw
	var outside := Vector2i(1235, 100)
	var background := root.get_texture().get_image().get_pixelv(outside)
	move(position)
	ticks(1)
	await RenderingServer.frame_post_draw
	var expanding_edge := root.get_texture().get_image().get_pixelv(outside)
	check(expanding_edge.r > background.r + 0.05, "opening plate reaches beyond its settled left edge")
	ticks(16)
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().get_pixelv(outside).is_equal_approx(background),
		"settled plate contracts back to the stock bounds")
	check(panel._previews.size() == 1 and panel._previews[0].opacity() == 1.0, "card reaches full opacity")
	move(position + Vector2(0, 77))
	ticks(1)
	if panel._previews.size() == 2:
		check(panel._previews[0].closing and panel._previews[0].opacity() == 248.0 / 256.0
			and panel._previews[1].opacity() == 56.0 / 256.0,
			"slot replacement overlaps a one-tick exit and a distinct eight-tick entrance")
	else:
		check(false, "two independent cards on slot replacement")
	move(Vector2(1500, 590))
	ticks(10)
	check(panel._previews.is_empty(), "interrupting entrance and leaving the tabs frees all cards")
	move(position)
	ticks(20)
	panel.set_obscured(true)
	panel.set_obscured(false)
	panel.set_process(false)
	ticks(10)
	check(panel.preview_slot() == -1 and panel._previews.is_empty(), "menu round trip does not resurrect hover")
	var key := InputEventKey.new()
	key.keycode = KEY_RIGHT
	key.pressed = true
	panel.handle_event(key)
	ticks(10)
	check(panel.has_key_focus() and panel.preview_slot() == 1, "keyboard opens the first slot")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_DPAD_DOWN
	pad.pressed = true
	panel.handle_event(pad)
	check(panel.preview_slot() == 2, "controller changes the preview independently of the last pointer")
	move(Vector2(1400, 500))
	ticks(10)
	check(not panel.has_key_focus() and panel.preview_slot() == -1, "mouse takes ownership from directional focus")
	await process_frame


func story_load(language: String) -> void:
	var settings := Settings.new()
	settings.set_values({"ui_language": language, "option_189": 190, "option_193": 193,
		"save_panel": 146, "option_205": 206, "option_207": 208, "option_211": 212,
		"option_227": 228, "autosave_at_events": 0})
	var app := Main.instantiate()
	app._saves = Saves.new("user://panel-live-%d" % OS.get_process_id())
	root.add_child(app)
	if not await until(func() -> bool:
		if app._screen != null and app._screen.name == "BootScreen":
			app._screen._leave()
		return app._screen != null and app._screen.name == "TitleScreen"):
		check(false, "boot to title")
		app.queue_free()
		return
	var runner := Runner.new(language)
	runner.start("aqu_01_01")
	runner.advance()
	var first := runner.snapshot(true)
	runner.advance()
	var second := runner.snapshot(true)
	check(first.beat != second.beat and app._saves.autosave(second), "seed a genuine different Auto 1 beat")
	app._start_story(first)
	if not await until(func() -> bool: return app._screen != null and app._screen.name == "StoryScreen" \
			and app._screen.settled() and not app._screen.presenting()):
		check(false, "start playable story")
		app.queue_free()
		return
	var live: Panels = app._screen.get_node("Panels")
	var ui := Driver.new(self)
	await ui.move(Vector2(1900, 55))
	await until(func() -> bool: return live._save_progress == 1.0)
	for i in 10:
		await ui.wheel(Vector2(1900, 55), false)
	await ui.move(Vector2(1900, 94))
	check(live.preview_slot() == Saves.AUTO_FIRST, "actual story input reaches Auto 1")
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.position = Vector2(1900, 94)
		event.pressed = pressed
		root.push_input(event, true)
		await process_frame
	check(app._screen.snapshot().beat == first.beat and app._saves.peek(Saves.AUTO_FIRST).snapshot == second
		and not app._screen.get_node("Confirmation").visible and not app._notice().message.is_empty(),
		"actual story rejects protected touch with notice, without advancing, overwriting or opening confirmation")
	await ui.press(Vector2(1900, 94), MOUSE_BUTTON_RIGHT)
	check(await until(func() -> bool: return app._screen.snapshot().beat == second.beat \
			and not app.has_node("LoadTransition")), "right-click loads the chosen Auto beat through real transition")
	app.queue_free()
	await ui.frames(3)


func until(condition: Callable) -> bool:
	var end := Time.get_ticks_msec() + 18000
	while not condition.call() and Time.get_ticks_msec() < end:
		await process_frame
	return condition.call()


## Compare the opaque pixels that distinguish the two stock atlas cells, after real input.
func panel_pin_art(language: String) -> void:
	var local := preload("res://presentation/localized_paths.gd")
	for side: bool in [true, false]:
		var file := "savebarbuttonmenu.png" if side else "controlbarbutton (2).png"
		var texture := Assets.ui_image(local.image("user://game", language, file))
		var atlas := texture.get_image()
		var open_cell := Vector2i(0, 150) if side else Vector2i(794, 380)
		var closed_cell := Vector2i(0, 100) if side else Vector2i(854, 380)
		var at := Vector2i(1880, 1040) if side else Vector2i(824, 1043)
		var bounds := Vector2i(40, 40) if side else Vector2i(52, 37)
		var nearby := Vector2(1900, 55) if side else Vector2(825, 1030)
		for state in 3:
			var locked := state == 1
			# Unlock deliberately suppresses re-opening until the pointer leaves the strip.
			move(Vector2(500, 500))
			ticks(16)
			move(nearby)
			ticks(16)
			await RenderingServer.frame_post_draw
			var screen := root.get_texture().get_image()
			var matches := 0
			var total := 0
			for y in bounds.y:
				for x in bounds.x:
					var offset := Vector2i(x, y)
					var open := atlas.get_pixelv(open_cell + offset)
					var closed := atlas.get_pixelv(closed_cell + offset)
					if minf(open.a, closed.a) < 0.99 or absf(open.g - closed.g) < 0.05:
						continue
					var actual := screen.get_pixelv(at + offset).g
					if absf(actual - (closed.g if locked else open.g)) < 0.008:
						matches += 1
					total += 1
			check(total > 8 and matches == total,
				"panel %s pin %s: %d/%d distinguishing art pixels" % [side, locked, matches, total])
			if state != 2:
				move(Vector2(at) + Vector2(20, 20))
				# At its trough a correctly focused button is indistinguishable from its idle art.
				ticks(8)
				ticks(posmod(16 - panel._glow_feedback.phase, 64))
				await RenderingServer.frame_post_draw
				var hot := root.get_texture().get_image()
				var lit := 0
				for y in bounds.y:
					for x in bounds.x:
						var point := at + Vector2i(x, y)
						if hot.get_pixelv(point).g > screen.get_pixelv(point).g + 0.02:
							lit += 1
				check(lit > 10, "hover brightens the live pin without replacing it: %d pixels" % lit)
				for pressed in [true, false]:
					var event := InputEventMouseButton.new()
					event.position = Vector2(at) + Vector2(20, 20)
					event.global_position = event.position
					event.button_index = MOUSE_BUTTON_LEFT
					event.pressed = pressed
					root.push_input(event, true)


func matches_plate(expected: Color) -> bool:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var result := image.get_pixel(1885, 70)
	return result.to_html(false) == expected.to_html(false)


func move(point: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.global_position = point
	root.push_input(event, true)


func click(button: MouseButton, y: int) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = Vector2(1900, y)
		event.global_position = event.position
		event.button_index = button
		event.pressed = pressed
		root.push_input(event, true)


func ticks(count: int) -> void:
	for i in count:
		panel._process(1.0 / 60.0)


func check(ok: bool, what: String) -> void:
	if not ok:
		printerr("FAIL: ", what)
		failures += 1
