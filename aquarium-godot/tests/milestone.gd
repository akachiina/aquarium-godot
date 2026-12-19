extends SceneTree

const StorySaves := preload("res://story/story_saves.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for path: String in [
		"res://installation/game_installer.gd",
		"res://presentation/sprite_pages.gd",
		"res://app/main.tscn",
	]:
		if not ResourceLoader.exists(path):
			fail("Missing milestone component: " + path)
			return

	var installer: Variant = load("res://installation/game_installer.gd").new()
	var pages: Variant = load("res://presentation/sprite_pages.gd").new()
	if installer.is_installed("user://game"):
		var lazy_visuals := preload("res://story/story_visuals.gd").new()
		if not lazy_visuals.setup("user://game", []) or not lazy_visuals.get("_views").is_empty():
			fail("An empty save menu must not load unrelated story illustrations")
			return
	var cards_script: Script = load("res://story/story_save_cards.gd")
	var old_card := {"saved_at": 1796520745.0}
	if cards_script.format_timestamp(old_card) != "2026/12/06 01:32:25" or cards_script.format_timestamp(
			{"saved_at": old_card.saved_at, "saved_local": "2026-12-05T22:32:25"}) != "2026/12/05 22:32:25":
		fail("Save cards must display the saved local calendar day; old cards keep their original UTC display")
		return
	if installer.is_installed("user://missing"):
		fail("A missing install must launch setup")
		return

	# These checks are about NOW LOADING, which "Loading Indicator" in the profile may have turned off.
	load("res://config/settings.gd").new().set_value("option_158", 158)
	var scene := load("res://app/main.tscn") as PackedScene
	var app := scene.instantiate()
	var save_path := "user://milestone-saves-%d" % OS.get_process_id()
	var saves := StorySaves.new(save_path)
	app.set("_saves", saves)
	root.add_child(app)
	await process_frame

	var spm_path := OS.get_environment("AQUARIUM_TEST_SPM")
	if "--install" in OS.get_cmdline_user_args():
		var original := OS.get_environment("AQUARIUM_ORIGINAL")
		var setup: Control = app.get_node_or_null("InstallScreen")
		if original.is_empty() or setup == null:
			fail("--install requires AQUARIUM_ORIGINAL and a fresh data directory")
			return
		var picker: FileDialog = setup.get_node("%FolderPicker")
		picker.dir_selected.emit("user://missing_source")
		await process_frame
		var choose: BaseButton = setup.get_node("%Choose")
		while choose.disabled:
			await process_frame
		if installer.is_installed("user://game"):
			fail("The installer accepted a missing source folder")
			return
		var install_button: BaseButton = setup.get("_install")
		if not install_button.disabled:
			fail("Install was enabled for a missing source folder")
			return
		picker.dir_selected.emit(original)
		await process_frame
		if install_button.disabled:
			fail("Install stayed disabled for the original folder")
			return
		install_button.pressed.emit()
		var deadline := Time.get_ticks_msec() + 300000
		while is_instance_valid(setup) and choose.disabled and Time.get_ticks_msec() < deadline:
			await process_frame
		if not installer.is_installed("user://game"):
			fail("The app did not finish importing the original game")
			return
		spm_path = "user://game/system/title_button.spm"
	if not spm_path.is_empty():
		if not pages.open(spm_path):
			fail("Could not open the original title button data")
			return
		if pages.bounds(6) != Rect2(1694, 472, 187, 110) \
				or pages.bounds(15) != pages.bounds(6) or pages.regions(6) == pages.regions(15):
			fail("The Start button must have real, distinct OFF and ON compositions")
			return
	if installer.is_installed("user://game"):
		# The original shows NOW LOADING while it gets ready, then the publisher's logo.
		var loading := app.get_node_or_null("LoadingScreen")
		if loading == null or loading.page_at(0.0) != 0 or loading.page_at(2.0) != 2 \
				or loading.page_at(84.0) != 0:
			fail("A ready install must open the original loading screen, two frames to a picture")
			return
		var ready_deadline := Time.get_ticks_msec() + 6000
		while not app.has_node("BootScreen") and Time.get_ticks_msec() < ready_deadline:
			await process_frame
		if app.has_node("LoadingScreen") or app.get("_config_layout") == null:
			fail("The loading screen must stay only until CONFIG is ready")
			return
		if not app.has_node("BootScreen"):
			fail("A ready install must open the publisher screen")
			return
		var skip := InputEventAction.new()
		skip.action = "ui_accept"
		skip.pressed = true
		root.push_input(skip)
		await create_timer(3.0).timeout
		var title: Control = app.get_node_or_null("TitleScreen")
		if title == null:
			fail("The publisher screen did not lead to the title")
			return
		var video := title.get_node("Video")
		if not video.call("has_frame"):
			fail("The title movie did not decode an original frame")
			return
		var first: BaseButton = title.get_node("Buttons/Start")
		var second: BaseButton = title.get_node("Buttons/Continue")
		var menu_deadline := Time.get_ticks_msec() + 3000
		while first.disabled and Time.get_ticks_msec() < menu_deadline:
			await process_frame
		if first.disabled or first.position.y >= second.position.y:
			fail("The title menu must be active and follow the original order: disabled=%s start=%s continue=%s" %
				[first.disabled, first.position, second.position])
			return
		if first.get("_selected"):
			fail("START must not be highlighted on entry without pointer or keyboard input")
			return
		var initial_down := InputEventAction.new()
		initial_down.action = "ui_down"
		initial_down.pressed = true
		root.push_input(initial_down)
		if not first.has_focus() or not first.get("_selected"):
			fail("Keyboard navigation must select START when the title has no focus")
			return
		var final_position := first.position
		first.call("set_entry_tick", 10.0)
		if first.position.x - final_position.x != -46.0:
			fail("The slide did not match the measured 255/465 PC checkpoint")
			return
		first.call("set_entry_tick", 30.0)
		var move := InputEventAction.new()
		move.action = "ui_down"
		move.pressed = true
		first.grab_focus()
		root.push_input(move)
		if not second.has_focus():
			fail("Down did not focus Continue")
			return
		var hover := InputEventMouseMotion.new()
		hover.position = first.get_rect().get_center()
		root.push_input(hover, true)
		if not first.has_focus():
			fail("Hover did not focus Start")
			return
		if not await check_config_preserves_title(app, video):
			return
		second.pressed.emit()
		var empty_load := app.get_node_or_null("SaveMenu") as Control
		if empty_load == null:
			fail("CONTINUE must open LOAD even with no saves")
			return
		var opening_card: Rect2 = empty_load.call("_grid_rect", 0)
		var target_card: Rect2 = empty_load.call("_slot_rect", 0)
		if opening_card.position != target_card.position:
			fail("An opening save card must remain in its final position")
			return
		empty_load.set("_card_speed", 16)
		empty_load.set("_opening_ticks", 4.0)
		if empty_load.call("_card_open_progress", 0) != 48.0 / 256.0 \
				or empty_load.call("_card_open_progress", 2) != 32.0 / 256.0 \
				or empty_load.call("_card_open_progress", 3) != 16.0 / 256.0 \
				or empty_load.call("_card_open_progress", 4) != 0.0:
			fail("Save cards fade in individually on the original integer clock")
			return
		var opening_tabs: Control = empty_load.get("_tab_bar")
		if opening_tabs.position.x >= 0:
			fail("The tab bar must enter from the left, not slide vertically")
			return
		if not await wait_for_panel(empty_load, "_grid_entry"):
			fail("CONTINUE must open LOAD even with no saves")
			return
		move_story_pointer(empty_load, Vector2(1188, 1055))
		await process_frame
		var footer_help := empty_load.get("_help") as Label
		if not footer_help.visible or footer_help.text.is_empty():
			fail("Hovering the SAVE footer must show its original help")
			return
		move_story_pointer(empty_load, Vector2(1445, 1055))
		await create_timer(0.20).timeout
		var footer_buttons: Variant = empty_load.get("_footer_buttons")
		if footer_buttons == null or footer_buttons.size() != 6 \
				or footer_buttons[2].get("_highlight_progress") != 8:
			fail("SAVE/LOAD footer buttons must use the same animated hover feedback as other tabs")
			return
		move_story_pointer(empty_load, Vector2(1188, 1055))
		await process_frame
		click_story(empty_load, Vector2(1188, 1055))
		var status: Variant = empty_load.get("_status")
		if status == null or not status.visible or status.message.is_empty():
			fail("SAVE from the title must explain why saving is unavailable: %s %s %s" % [
				status, status.visible if status != null else false,
				status.message if status != null else "missing",
			])
			return
		click_story(empty_load, Vector2(150, 165))
		status.clear()
		(empty_load.get("_help") as Label).text = ""
		send_action("ui_cancel")
		await menus_left()
		if app.has_node("SaveMenu") or app.get_node_or_null("TitleScreen") != title or not title.visible:
			fail("Selecting an empty slot and pressing BACK must keep the original title")
			return
		second.pressed.emit()
		var title_config_transition := app.get_node_or_null("SaveMenu") as Control
		var title_handoff_deadline := Time.get_ticks_msec() + 2000
		while float(title_config_transition.get("_grid_entry")) < 1.0 and Time.get_ticks_msec() < title_handoff_deadline:
			await process_frame
		click_story(title_config_transition, Vector2(1445, 1055))
		if title_config_transition.visible or app.get_node_or_null("ConfigScreen") == null:
			fail("Title LOAD must hand the live footer to CONFIG in the same click")
			return
		app.call("_close_config")
		var capture := OS.get_environment("AQUARIUM_TEST_CAPTURE")
		if not capture.is_empty():
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().save_png(capture) != OK:
				fail("Could not save the title capture")
				return
		if "--loop" in OS.get_cmdline_user_args():
			var player := video.get_child(0)
			var length := int(player.call("get_length"))
			player.call("set_time", length - 2500, true)
			await create_timer(1.0).timeout
			if length < 100000 or int(player.call("get_time")) < length * 0.8:
				fail("Could not seek the original movie to its final seconds")
				return
			await create_timer(4.0).timeout
			var time_after_loop := int(player.call("get_time"))
			if not player.call("is_playing") or time_after_loop <= 0 or time_after_loop > 15000:
				fail("The original movie did not restart after its final frame: %d ms" % time_after_loop)
				return
		var story_passed := await check_start_route(app, save_path)
		if story_passed:
			story_passed = await check_story_ending(app)
		var choice_path := save_path.path_join("choices")
		if story_passed:
			# The event at the end of the opening can already have an autosave.
			app.set("_saves", StorySaves.new(choice_path))
			story_passed = await check_choice(app)
		for directory: String in [choice_path, save_path]:
			if DirAccess.dir_exists_absolute(directory):
				for file: String in ["slot001.dat", "slot013.dat", "slots.dat", "cards.dat", "chosen.dat"]:
					var path := directory.path_join(file)
					if FileAccess.file_exists(path):
						DirAccess.remove_absolute(path)
				DirAccess.remove_absolute(directory)
		if not story_passed:
			return
	elif not app.has_node("InstallScreen"):
		fail("The normal entry point did not open the installer")
		return
	print("Milestone checks passed")
	quit()


func check_config_preserves_title(app: Control, video: Control) -> bool:
	var title := app.get_node("TitleScreen") as Control
	var player := video.get_child(0)
	var time_before := int(player.call("get_time"))
	var config_button := title.get_node("Buttons/Config") as BaseButton
	config_button.pressed.emit()
	if DisplayServer.get_name() != "headless":
		var opening_deadline := Time.get_ticks_msec() + 2000
		var intermediate_frames := 0
		while Time.get_ticks_msec() < opening_deadline:
			await RenderingServer.frame_post_draw
			var config := app.get_node_or_null("ConfigScreen")
			if config == null:
				continue
			var alpha: float = config.get_node("%Backdrop").modulate.a
			if alpha >= 1.0:
				break
			if alpha > 0.05 and alpha < 0.95:
				intermediate_frames += 1
		if intermediate_frames < 2:
			fail("CONFIG must render multiple intermediate fade frames; saw %d" % intermediate_frames)
			return false
	await create_timer(0.6).timeout
	if not app.has_node("ConfigScreen") or app.get_node("TitleScreen") != title:
		fail("CONFIG must open over the existing title, not replace it")
		return false
	if video.get_child(0) != player or not player.call("is_playing"):
		fail("Opening CONFIG must keep the original movie and music playing")
		return false
	(app.get_node("ConfigScreen/Back") as BaseButton).pressed.emit()
	await create_timer(0.04).timeout
	var closing := app.get_node_or_null("ConfigScreen") as Control
	if closing == null or closing.get_node("%Backdrop").modulate.a >= 1.0 or closing.modulate.a != 1.0:
		fail("Leaving CONFIG fades its background independently before removing it")
		return false
	await create_timer(0.6).timeout
	if app.has_node("ConfigScreen") or app.get_node("TitleScreen") != title:
		fail("Leaving CONFIG must restore the existing title")
		return false
	if video.get_child(0) != player or not player.call("is_playing"):
		fail("Leaving CONFIG must not restart the original movie and music")
		return false
	if int(player.call("get_time")) <= time_before:
		fail("The title movie must continue advancing through CONFIG")
		return false
	return true


## SAVE/LOAD fades before it goes: waits for any menu that is on its way out.
func menus_left() -> void:
	var deadline := Time.get_ticks_msec() + 4000
	# A load goes on behind its transition after the menu is gone.
	while Time.get_ticks_msec() < deadline and (root.find_child("LoadTransition", true, false) != null
			or root.find_children("*", "Control", true, false).any(
				func(node: Node) -> bool: return node.has_method("fade_out") and node.get("_closing") == true)):
		await process_frame


## History accepts BACK only after its entry; it keeps the story covered until its exit ends.
func dismiss_backlog(backlog: Control) -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while not backlog.call("is_ready_for_input") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not backlog.call("is_ready_for_input"):
		fail("Backlog never finished its entry")
		return false
	send_action("ui_cancel")
	deadline = Time.get_ticks_msec() + 2000
	while backlog.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	if backlog.visible:
		fail("Backlog never finished its exit")
		return false
	return true


func accept_event() -> InputEventAction:
	var event := InputEventAction.new()
	event.action = "ui_accept"
	event.pressed = true
	return event


## A press while the picture is still changing finishes it, as the player would.
## Gets to the text: the click ends the waits it may end, and the transitions are waited for.
func settle(story: Control, advance: InputEvent) -> void:
	await process_frame
	var deadline := Time.get_ticks_msec() + 20000
	while (story.get("waiting") or story.call("presenting")) and Time.get_ticks_msec() < deadline:
		if not story.get("waiting"):
			root.push_input(advance)
		await process_frame
	await process_frame


## After the last line the story either moves to the next scene or says what is missing; it never
## drops the player back to the title.
func check_story_ending(app: Control) -> bool:
	app.call("_start_story")
	await process_frame
	var story: Control = app.get("_screen")
	var runner: RefCounted = story.get("_runner")
	while runner.advance(false).kind == "line" and runner.scene_name() == "aqu_01_01" \
			and runner.advance(false).line.id.begins_with("aqu_01_01:"):
		runner.advance()
	story.call("_show_current", true)
	while story.get("waiting"):
		await process_frame
	await process_frame
	var last: String = runner.lines.back().id
	var expected: Dictionary = runner.advance(false)
	root.push_input(accept_event())
	await process_frame
	while story.get("waiting"):
		await process_frame
	await process_frame
	if last != "aqu_01_01:0233" or app.get("_screen") != story:
		fail("Advancing past the opening must stay in the story: " + last)
		return false
	if expected.kind == "stop" and (str(story.get("_notice")).is_empty() or runner.lines.back().id != last):
		fail("Where the story cannot go on it must say why and stay on the line")
		return false
	if expected.kind == "line" and runner.lines.back().id != "aqu_01_02:0000":
		fail("The opening must lead into aqu_01_02")
		return false
	return true


## The menu, as the player meets it: it waits whatever the mode, and survives backlog and save.
func check_choice(app: Control) -> bool:
	var settings: RefCounted = app.get("_settings")
	var saves: RefCounted = app.get("_saves")
	settings.call("set_values", {"skip_mode": 278, "option_295": false, "option_300": false, "option_205": 205,
		"autosave_at_events": 0}) # this part counts the autosaves of menus; story_flow.gd covers the event start
	app.call("_start_story")
	await process_frame
	var story: Control = app.get("_screen")
	var runner: RefCounted = story.get("_runner")
	# Skipping draws none of what the script writes to the global progress, but records it: the gallery picture
	# of beat 10 and the lines passed (the real progress file of the profile, never a save's business).
	var progress: RefCounted = app.get("_progress")
	story.call("_set_speed_mode", "skip_speed")
	var passing := Time.get_ticks_msec() + 20000
	while runner.lines.size() < 14 and Time.get_ticks_msec() < passing:
		await process_frame
	story.call("_set_speed_mode", "")
	if not progress.call("cg_unlocked", 87) or not progress.call("is_read", "aqu_01_01:0012", "en") \
			or progress.call("is_read", "aqu_02_01:0001", "en"):
		fail("Skipping must record the unlocks and the lines read")
		return false
	while runner.advance(false).kind == "line":
		runner.advance()
	story.call("_show_current", true)
	while story.get("waiting"):
		await process_frame
	await process_frame
	var menu := story.get_node_or_null("Choice") as Control
	var before_menu: Dictionary = story.call("snapshot")
	if not saves.call("peek", 121).is_empty():
		fail("No autosave exists before a menu was met")
		return false
	story.call("_set_speed_mode", "skip_speed")
	if not await wait_for_menu(story, menu):
		return false
	var panels := story.get_node("Panels")
	var made: Dictionary = saves.call("peek", 121).get("snapshot", {})
	if made != story.call("snapshot") or not saves.call("peek", 122).is_empty():
		fail("Reaching a menu makes one autosave of it")
		return false
	if story.get("_speed_mode") != "skip_speed" or not str(panels.get("_speed_key")).is_empty():
		fail("Skip waits at the menu, with its bar away")
		return false
	click_story(story, menu.call("layout", menu.get("_texts"))[0].get_center())
	await settle(story, accept_event())
	if not runner.choice.is_empty() or story.get("_speed_mode") != "skip_speed" or panels.get("_speed_key") != "skip_speed":
		fail("Skip goes on after the choice")
		return false
	story.call("_set_speed_mode", "")

	# Auto waits too: it never answers the menu, and goes on after the player does.
	settings.call("set_values", {"text_speed": 100, "auto_speed": 100})
	if not story.call("restore", before_menu):
		fail("The line before the menu must load")
		return false
	story.call("_set_speed_mode", "auto_speed")
	if not await wait_for_menu(story, menu):
		return false
	await create_timer(1.0).timeout
	if runner.choice.get("id") != "aqu_01_02:c00" or story.get("_speed_mode") != "auto_speed":
		fail("Auto stops at the menu until the player answers")
		return false
	click_story(story, menu.call("layout", menu.get("_texts"))[0].get_center())
	await settle(story, accept_event())
	var reached: String = runner.lines.back().id
	var deadline := Time.get_ticks_msec() + 20000
	while runner.lines.back().id == reached and Time.get_ticks_msec() < deadline:
		await process_frame
	if runner.lines.back().id == reached:
		fail("Auto goes on after the choice")
		return false
	story.call("_set_speed_mode", "")

	# With the preferences set, each mode ends at the menu.
	for pair: Array in [["auto_speed", "option_295"], ["skip_speed", "option_300"]]:
		settings.call("set_value", pair[1], true)
		story.call("restore", before_menu)
		story.call("_set_speed_mode", pair[0])
		if not await wait_for_menu(story, menu):
			return false
		if not str(story.get("_speed_mode")).is_empty():
			fail("%s must turn the mode off at the menu" % pair[1])
			return false
		story.call("_on_control_pressed", 8 if pair[0] == "auto_speed" else 9)
		if not str(story.get("_speed_mode")).is_empty():
			fail("A mode cannot be started on a menu")
			return false
		settings.call("set_value", pair[1], false)

	# Loading and jumping back to a menu make no autosave; turning the preference off stops them.
	var count := func() -> int:
		var total := 0
		for slot in range(121, 145):
			total += int(not saves.call("peek", slot).is_empty())
		return total
	var made_so_far: int = count.call()
	var at_menu: Dictionary = story.call("snapshot")
	story.call("restore", at_menu)
	settings.call("set_value", "option_205", 206)
	story.call("restore", before_menu)
	story.call("_finish_line")
	root.push_input(accept_event())
	await settle(story, accept_event())
	if count.call() != made_so_far or made_so_far != 4:
		fail("Autosaves: one per menu reached by playing, none on load or when disabled (%d, %d)" % [made_so_far, count.call()])
		return false

	click_story(story, Vector2(960, 200), MOUSE_BUTTON_WHEEL_UP)
	await process_frame
	var backlog := story.get_node("Backlog") as Control
	if not backlog.visible:
		fail("The backlog opens over the menu")
		return false
	if not await dismiss_backlog(backlog):
		return false
	await process_frame

	# Keys and controller, the port's own addition: they move the same light the pointer does.
	send_action("ui_accept")
	await process_frame
	if runner.choice.is_empty() or menu.get("_hovered") != 0:
		fail("A first press only shows which option a second one would take")
		return false
	send_action("ui_down")
	if menu.get("_hovered") != 1:
		fail("Down lights the next option")
		return false
	send_action("ui_up")
	if menu.get("_hovered") != 0:
		fail("Up lights the previous option")
		return false
	send_action("ui_up")
	await process_frame
	if not backlog.visible:
		fail("Up past the first option opens the backlog")
		return false
	if not await dismiss_backlog(backlog):
		return false
	await process_frame
	send_action("ui_down")
	send_action("ui_down")
	send_action("ui_down")
	await process_frame
	if menu.get("_hovered") != -1 or not panels.call("has_key_focus"):
		fail("Down past the last option reaches the control panel")
		return false
	send_action("ui_down")
	if menu.get("_hovered") != -1:
		fail("While the panel has the keys the menu leaves them alone")
		return false
	send_action("ui_cancel")
	await menus_left()
	await process_frame
	for value: float in [0.8, 0.9, 1.0]:
		var tilt := InputEventJoypadMotion.new()
		tilt.axis = JOY_AXIS_LEFT_Y
		tilt.axis_value = value
		root.push_input(tilt)
	if menu.get("_hovered") != 0:
		fail("A held stick moves one option, not one per event")
		return false

	var boxes: Array = menu.call("layout", menu.get("_texts"))
	move_story_pointer(story, boxes[1].get_center())
	var over: int = menu.get("_hovered")
	move_story_pointer(story, Vector2(200, 150))
	if over != 1 or menu.get("_hovered") != -1:
		fail("The box under the pointer, and only it, is lit")
		return false
	send_action("ui_down")
	send_action("ui_down")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	root.push_input(pad)
	await settle(story, accept_event())
	if not runner.choice.is_empty() or menu.visible or runner.lines.back().menus[0].chosen != 1:
		fail("The controller takes the lit option")
		return false
	send_action("ui_up")
	await process_frame
	var rows: Array = story.call("_backlog_rows")
	var asked: int = rows.size() - 2
	if rows[asked].get("chosen") != 1 or rows[asked].options.size() != 2:
		fail("The backlog lists the menu before the line it led to")
		return false
	if not await dismiss_backlog(backlog):
		return false
	await process_frame
	if not story.call("restore", at_menu) or not menu.visible:
		fail("A save made at the menu opens at the menu")
		return false
	if menu.get("_seen") != [true, true]:
		fail("An option taken before is shown as such")
		return false
	click_story(story, boxes[0].get_center())
	await settle(story, accept_event())
	if not runner.choice.is_empty():
		fail("A click on a box takes that option")
		return false
	# The script's own return to the title (LoadScript "Title.bin") asks nothing: the title comes back by itself,
	# although the menu's "return to title" button asks (option_245).
	settings.call("set_value", "option_245", 245) # the question is on
	story.call("restore", before_menu)
	story.set("_title_pending", true)
	var returning := Time.get_ticks_msec() + 5000
	while app.get("_screen") == story and Time.get_ticks_msec() < returning:
		await process_frame
	if app.get("_screen") == story or app.get("_screen").name != "BootScreen":
		fail("The script's end must run the publisher entrance without a question")
		return false
	app.get("_screen")._skip()
	if app.get_node_or_null("TitleScreen") == null:
		fail("Skipping the publisher after an ending goes to the title")
		return false
	return true


## Waits for a speed mode to carry the story to its menu.
func wait_for_menu(story: Control, menu: Control) -> bool:
	var deadline := Time.get_ticks_msec() + 20000
	while not menu.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	if not menu.visible:
		fail("The first choice must show its menu")
		return false
	return true


func check_start_route(app: Control, save_path: String) -> bool:
	var japanese := "--story-jp" in OS.get_cmdline_user_args()
	app.get("_settings").set_value("ui_language", "jp" if japanese else "en")
	# The pixel oracle below measures story typography, not the asynchronous opening autosave.
	# story_opening_language.gd checks the real autosave/notification; check_choice also enables it below.
	app.get("_settings").set_values({"text_speed": 50, "option_205": 206, "autosave_at_events": 0})
	var title := app.get_node("TitleScreen") as Control
	(title.get_node("Buttons/Start") as BaseButton).pressed.emit()
	var deadline := Time.get_ticks_msec() + 4500
	while not app.has_node("OpeningLanguage/OpeningLanguageChoice") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not app.has_node("OpeningLanguage/OpeningLanguageChoice"):
		fail("START must first show the script language choice")
		return false
	var opening_menu := app.get_node("OpeningLanguage/OpeningLanguageChoice")
	while opening_menu.call("is_entering"):
		await process_frame
	send_action("ui_up" if japanese else "ui_down")
	send_action("ui_accept")
	deadline = Time.get_ticks_msec() + 3000
	while not app.has_node("StoryScreen") and Time.get_ticks_msec() < deadline:
		await process_frame
	var story := app.get_node_or_null("StoryScreen") as Control
	if story == null:
		fail("START must open the original story instead of showing a placeholder")
		return false
	# The first screen is built on workers; the story begins when it can be drawn whole.
	while story.get("waiting"):
		await process_frame
	var first := "──辺りは一面、火の海だった。" if japanese \
		else "—Everything was engulfed in a raging sea of fire. "
	if story.call("current_text") != first:
		fail("START must begin with the first line from the installed original script")
		return false
	var advance := InputEventAction.new()
	advance.action = "ui_accept"
	advance.pressed = true
	var graphical := DisplayServer.get_name() != "headless"
	if not story.call("presenting"):
		fail("The opening must wait for its scripted pause before the first line")
		return false
	await settle(story, advance)
	if graphical:
		deadline = Time.get_ticks_msec() + 1800
		while float(story.get("_reveal_ticks")) < 8.0 and Time.get_ticks_msec() < deadline:
			await process_frame
		if not await check_opening_frame(app, 1, true):
			return false
	var touch := InputEventScreenTouch.new()
	touch.position = story.size * 0.5
	touch.pressed = true
	root.push_input(touch, true)
	var emulated_click := InputEventMouseButton.new()
	emulated_click.position = touch.position
	emulated_click.button_index = MOUSE_BUTTON_LEFT
	emulated_click.device = InputEvent.DEVICE_ID_EMULATION
	emulated_click.pressed = true
	root.push_input(emulated_click, true)
	if story.call("current_text") != first:
		fail("A tap and its emulated click must complete the reveal only once")
		return false
	if graphical and not await check_opening_frame(app, 1):
		return false
	root.push_input(advance)
	await settle(story, advance)
	var second: Array = ["追い詰められた２人は、もう覚悟を決めていた。"] if japanese else [
			"Driven to the edge, the two had resigned themselves",
			"to their fates... ",
		]
	if Array(story.call("rendered_text_lines")) != second:
		fail("The next narration must use the original localized text and line breaks")
		return false
	if graphical:
		root.push_input(advance)
		if not await check_opening_frame(app, second.size(), false, not japanese):
			return false
	else:
		root.push_input(advance)
	root.push_input(advance)
	await settle(story, advance)
	var voice := story.get_node_or_null("Audio/Voice") as AudioStreamPlayer
	var fire := story.get_node_or_null("Audio/Loop1") as AudioStreamPlayer
	var treize := "「くっ、火に囲まれてしまった。もう逃げ場はない」" if japanese \
		else "\"Ugh, the fire...! We're completely trapped...\nThere's no escape...!\" "
	if story.call("current_text") != treize or not check_opening_audio(voice, "CharacterVoice", "20000.ogg"):
		fail("The third opening beat must play Treize's original voice with his localized dialogue")
		return false
	if not check_opening_audio(fire, "Effects", "fire02#.ogg"):
		fail("The original fire effect must continue under the dialogue on the Effects bus")
		return false
	if graphical:
		await process_frame
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var cg_pixel := frame.get_pixelv(Vector2i(Vector2(frame.get_size()) * Vector2(0.42, 0.35)))
		if cg_pixel.get_luminance() < 0.1:
			fail("The first voiced line must already show the cliff illustration")
			return false
	if story.call("current_speaker") != ("トーレス" if japanese else "Treize"):
		fail("The first voiced beat must carry the original speaker label")
		return false
	if not story.has_method("current_ink") or story.call("current_ink").r <= story.call("current_ink").g:
		fail("Treize's dialogue must use the character color rather than the narration ink")
		return false
	var stage: RefCounted = story.get("_stage")
	var camera_start := float(stage.get("background").x)
	await process_frame
	await process_frame
	await process_frame
	if float(stage.get("background").x) <= camera_start:
		fail("The first cliff CG must move after it appears")
		return false
	var fire_stream := fire.stream
	root.push_input(advance)
	root.push_input(advance)
	var emilie := "「ごめんなさい……私が、道ならぬ恋を願ってしまったから……」" if japanese \
		else "\"I'm sorry... It's all because I yearned for this forbidden love...\" "
	voice = story.get_node_or_null("Audio/Voice") as AudioStreamPlayer # the previous voice fades on another player
	if story.call("current_text") != emilie or not check_opening_audio(voice, "CharacterVoice", "10000.ogg"):
		fail("The fourth opening beat must play Emilie's original voice with her localized dialogue")
		return false
	if fire.stream != fire_stream or not fire.playing:
		fail("Advancing dialogue must preserve the fire effect")
		return false
	var embedded_menu := story.get_node("SaveMenu") as Control
	embedded_menu.call("open", true)
	move_story_pointer(story, Vector2(1445, 1055))
	await process_frame
	var embedded_help := embedded_menu.get("_help") as Label
	if not embedded_help.visible:
		fail("The SAVE menu footer must show its tooltip before opening CONFIG")
		return false
	var outgoing_wallpaper: Texture2D = embedded_menu.call("wallpaper")
	click_story(embedded_menu, Vector2(1445, 1055))
	var from_save_config := app.get_node_or_null("ConfigScreen")
	if from_save_config == null or embedded_menu.visible or embedded_help.is_visible_in_tree():
		fail("The SAVE footer hands off immediately, without leaving its menu or tooltip active")
		return false
	var previous_wallpaper := from_save_config.get_node_or_null("PreviousWallpaper") as TextureRect
	if previous_wallpaper == null or previous_wallpaper.texture != outgoing_wallpaper:
		fail("CONFIG must transition over the old SAVE wallpaper")
		return false
	if (from_save_config.get_node("Config") as Control).modulate.a != 1.0 \
			or (from_save_config.get_node("Config") as Control).position.y != 1034.0:
		fail("CONFIG must keep already-visible footer buttons in place")
		return false
	var config_instance_id := from_save_config.get_instance_id()
	send_action("ui_cancel")
	var config_back_deadline := Time.get_ticks_msec() + 2000
	while app.has_node("ConfigScreen") and Time.get_ticks_msec() < config_back_deadline:
		await process_frame
	if app.has_node("ConfigScreen") or embedded_menu.visible or not story.is_processing_input():
		fail("Back from CONFIG restores story input without the former SAVE menu")
		return false
	var panels := story.get_node("Panels")
	move_story_pointer(story, Vector2(1640, 1048))
	if not await wait_for_panel(panels, "_control_progress"):
		return false
	move_story_pointer(story, Vector2(1640, 1060))
	await process_frame
	var panel_help := panels.get_node_or_null("Help")
	if panel_help == null or not panel_help.visible or panel_help.text.is_empty():
		fail("Hovering the in-story CONFIG button must show its original help text")
		return false
	embedded_menu.call("open", true)
	await process_frame
	if panel_help.is_visible_in_tree():
		fail("Opening SAVE must hide the underlying control panel tooltip")
		return false
	embedded_menu.call("_close")
	await menus_left()
	move_story_pointer(story, Vector2(960, 440))
	var down := InputEventJoypadButton.new()
	down.button_index = JOY_BUTTON_DPAD_DOWN
	down.pressed = true
	root.push_input(down)
	if not await wait_for_panel(panels, "_control_progress"):
		return false
	click_story(story, Vector2(910, 1060))
	if story.get_node("Panels").visible:
		fail("The Close button must temporarily hide the story interface")
		return false
	click_story(story, Vector2(960, 500))
	if not story.get_node("Panels").visible or story.call("current_text") != emilie:
		fail("Restoring the hidden interface must consume the click")
		return false
	root.push_input(down)
	if not await wait_for_panel(panels, "_control_progress"):
		return false
	click_story(story, Vector2(1640, 1060))
	await process_frame
	var config := app.get_node_or_null("ConfigScreen")
	if config == null:
		fail("The story CONFIG request must open the existing CONFIG screen")
		return false
	if config.get_instance_id() != config_instance_id:
		fail("Reopening CONFIG must reuse its prepared controls")
		return false
	var sound_tab := config.get_node("Tabs/Row111") as BaseButton
	sound_tab.pressed.emit()
	await create_timer(0.35).timeout
	var prior_menu: Node
	for mode in ["Load", "Save"]:
		var footer := config.get_node(mode) as BaseButton
		if footer.disabled:
			fail("In-story CONFIG must enable %s" % mode)
			return false
		footer.pressed.emit()
		var menu := app.get_node_or_null("SaveMenu")
		if menu == null or menu.get("_save") != (mode == "Save"):
			fail("CONFIG must open the same slot menu in %s mode" % mode)
			return false
		if menu.get("_cards") != embedded_menu.get("_cards") \
				or menu.get("_background")[0] != embedded_menu.get("_background")[0]:
			fail("CONFIG must reuse the story's prepared SAVE/LOAD assets")
			return false
		if not menu.has_method("shared_assets") or not embedded_menu.has_method("shared_assets") \
				or menu.call("shared_assets") != embedded_menu.call("shared_assets"):
			fail("SAVE/LOAD instances must share an explicit asset bundle")
			return false
		if float(menu.get("_entry")) != 1.0 or (menu.get("_footer_bar") as Control).position.y != 0.0:
			fail("SAVE/LOAD must keep the existing footer open when entered from CONFIG")
			return false
		var names := ["Save", "Load", "Config", "Title", "Exit", "Back"]
		var menu_footer: Array = menu.get("_footer_buttons")
		for i in names.size():
			var config_rect: Rect2 = (config.get_node(names[i]) as Control).get_global_rect()
			var menu_rect: Rect2 = (menu_footer[i] as Control).get_global_rect()
			if not config_rect.position.is_equal_approx(menu_rect.position):
				fail("The %s footer must not shift between CONFIG and SAVE/LOAD: %s vs %s" % [
					names[i], config_rect.position, menu_rect.position])
				return false
		if prior_menu != null and menu != prior_menu:
			fail("Switching between CONFIG and SAVE/LOAD must reuse the existing menu")
			return false
		prior_menu = menu
		if mode == "Save":
			var before_mix: Variant = menu.get("_save_mix")
			menu.call("open", false)
			if menu.get("_save") or before_mix == null or float(menu.get("_save_mix")) != float(before_mix) \
					or float(menu.get("_entry")) != 1.0:
				fail("Switching SAVE to LOAD must crossfade content without reopening the bars")
				return false
			menu.call("_process", 1.0 / 60.0)
			var mid_mix := float(menu.get("_save_mix"))
			if mid_mix >= float(before_mix):
				fail("The SAVE background must fade toward LOAD")
				return false
			menu.call("open", true)
			if float(menu.get("_save_mix")) != mid_mix:
				fail("Rapidly reversing the transition must not jump between backgrounds")
				return false
			app.get("_settings").set_value("option_245", 245)
			if not await wait_for_panel(menu, "_grid_entry"):
				return false
			var menu_buttons: Array = menu.get("_footer_buttons")
			move_story_pointer(menu, Vector2(1320, 1055))
			await create_timer(0.20).timeout
			if menu_buttons[1].disabled or menu_buttons[1].get("_highlight_progress") != 8:
				fail("LOAD must glow when it is available from SAVE")
				return false
			move_story_pointer(menu, Vector2(1188, 1055))
			await create_timer(0.20).timeout
			if not menu_buttons[0].disabled or menu_buttons[0].get("_highlight_progress") != 0:
				fail("The active SAVE footer must not glow")
				return false
			click_story(menu, Vector2(1578, 1055))
			var prompt := menu.get("_confirmation") as Control
			if not is_instance_valid(prompt) or not prompt.is_visible_in_tree():
				fail("TITLE from SAVE must ask before leaving an active story")
				return false
			if not await confirmation_ready(prompt):
				return false
			send_action("ui_cancel")
			await prompt.answered
			await menus_left()
			if not menu.visible or story.call("current_text") != emilie:
				fail("Dismissing the TITLE confirmation must keep SAVE and the current story")
				return false
			app.get("_settings").set_value("option_217", 218)
			click_story(menu, Vector2(1450, 165))
			if app.get("_saves").peek(3).get("snapshot", {}).get("beat") != story.call("snapshot").beat:
				fail("The CONFIG SAVE menu must write the active story beat")
				return false
			menu.set("_operation", 0)
			app.get("_settings").set_value("option_229", 229)
			menu.call("_activate_slot", 3)
			menu.call("_activate_slot", 2)
			if not prompt.visible or prompt.get_node("Artwork").texture == null:
				fail("MOVE must show the original in-game confirmation")
				return false
			var prompt_atlas: RefCounted = prompt.get("_atlas")
			var move_art: AtlasTexture = prompt_atlas.region_texture(prompt_atlas.first_page(4))
			var actual_art: AtlasTexture = prompt.get_node("Artwork").texture
			if actual_art.atlas != move_art.atlas:
				fail("MOVE must display the original Move save data artwork, not Quicksave")
				return false
			if not await confirmation_ready(prompt):
				return false
			send_action("ui_cancel")
			await prompt.answered
			await menus_left()
			if not app.get("_saves").peek(2).is_empty() or app.get("_saves").peek(3).is_empty():
				fail("Canceling MOVE must leave both slots unchanged")
				return false
			menu.set("_operation", 1)
			app.get("_settings").set_value("option_231", 231)
			menu.call("_activate_slot", 3)
			var delete_art: AtlasTexture = prompt_atlas.region_texture(prompt_atlas.first_page(5))
			actual_art = prompt.get_node("Artwork").texture
			if not prompt.visible or actual_art.atlas != delete_art.atlas:
				fail("DELETE must show the original Delete save data artwork")
				return false
			if not await confirmation_ready(prompt):
				return false
			send_action("ui_cancel")
			await prompt.answered
			await menus_left()
			menu.set("_operation", 2)
			menu.call("_activate_slot", 3)
			var editor := menu.get_node_or_null("SlotComment") as TextEdit
			if editor == null or not editor.visible or not editor.has_selection():
				fail("EDIT must select the existing text directly inside the save card")
				return false
			editor.text = "New comment"
			send_action("ui_cancel")
			await menus_left()
			if app.get("_saves").peek(3).get("comment", "") != "":
				fail("Canceling in-card EDIT must not change the saved comment")
				return false
			menu.call("_activate_slot", 3)
			editor = menu.get_node_or_null("SlotComment") as TextEdit
			if editor == null:
				fail("EDIT must reopen the comment editor")
				return false
			editor.text = "New comment"
			send_action("ui_accept")
			if app.get("_saves").peek(3).get("comment", "") != "New comment":
				fail("Confirming in-card EDIT must persist the comment")
				return false
		send_action("ui_cancel")
		await menus_left()
		if not config.visible or not sound_tab.get("active") or story.call("current_text") != emilie:
			fail("BACK from SAVE/LOAD must preserve the current CONFIG tab and story")
			return false
	root.push_input(advance)
	if story.call("current_text") != emilie or story.is_processing_input():
		fail("CONFIG must block story input while the overlay is open")
		return false
	app.call("_close_config")
	await process_frame
	if app.get_node_or_null("StoryScreen") != story or story.call("current_text") != emilie \
			or not story.is_processing_input():
		fail("Closing story CONFIG must return to the same story instance and beat")
		return false
	var settings: RefCounted = app.get("_settings")
	settings.call("set_values", {"quick_config_panel": 148, "save_panel": 146, "text_speed": 50})
	move_story_pointer(story, Vector2(0, 850))
	if not await wait_for_panel(panels, "_quick_progress"):
		return false
	click_story(story, Vector2(212, 829))
	if settings.call("value", "text_speed") != 75:
		fail("Quick Config must write text speed to the same settings as CONFIG")
		return false
	click_story(story, Vector2(30, 1050))
	if settings.call("value", "quick_config_panel") != 149:
		fail("The Quick Config hide checkbox must disable its edge panel")
		return false
	move_story_pointer(story, Vector2(1919, 100))
	if not await wait_for_panel(panels, "_save_progress"):
		return false
	move_story_pointer(story, Vector2(1900, 94))
	if not panels.has_method("preview_slot") or panels.call("preview_slot") != 1:
		fail("Hovering the first empty slot must activate its preview")
		return false
	click_story(story, Vector2(1900, 1000))
	move_story_pointer(story, Vector2(1900, 94))
	if panels.call("preview_slot") != 13 or story.call("current_text") != emilie:
		fail("Save Panel scrolling must reveal the next page without advancing the story")
		return false
	settings.call("set_values", {"quick_config_panel": 148, "text_speed": 50})
	var saved_beat: String = story.call("current_text")
	if not story.has_method("snapshot"):
		fail("The opening must expose a restorable story position")
		return false
	var snapshot: Dictionary = story.call("snapshot")
	var heard: Array = []
	var listener := func(_name: Variant, _seconds: Variant = null) -> void: heard.append(_name)
	stage.connect("sound_requested", listener)
	story.call("restore", snapshot)
	stage.disconnect("sound_requested", listener)
	if not heard.is_empty() or stage.call("busy") or story.get_node("Audio").call("voice_playing"):
		fail("Loading must rebuild the screen without replaying sounds, voices or animations")
	send_action("ui_cancel")
	await menus_left()
	var complete := snapshot.duplicate()
	complete.text_complete = true
	story.call("restore", complete)
	send_action("ui_right")
	move_story_pointer(story, Vector2(1900, 94))
	click_story(story, Vector2(1550, 115))
	if story.call("current_text") != saved_beat:
		fail("Clicking a visible save preview must not advance the story")
		return false
	settings.call("set_value", "save_panel", 147)
	send_action("ui_accept")
	var next_beat: String = story.call("current_text")
	if next_beat == saved_beat or not next_beat.contains("divine retribution" if not japanese else "隠れ家"):
		fail("Disabling a focused Save Panel must return input to the story")
		return false
	settings.call("set_value", "save_panel", 146)
	if not story.call("restore", snapshot) or story.call("current_text") != saved_beat:
		fail("Restoring an opening snapshot must restore its original text")
		return false
	send_action("ui_accept")
	send_action("ui_accept")
	if story.call("current_text") != next_beat:
		fail("A restored story must advance to the same next beat")
		return false
	settings.call("set_values", {"option_219": 220, "option_225": 226,
		"option_227": 228, "option_245": 246})
	click_story(story, Vector2(1900, 94))
	if not story.call("restore", snapshot):
		return false
	click_story(story, Vector2(1900, 94), MOUSE_BUTTON_RIGHT)
	await menus_left()
	if story.call("current_text") != next_beat:
		fail("Right-clicking a saved slot must restore its exact story beat")
		return false
	send_action("ui_down")
	if not await wait_for_panel(panels, "_control_progress"):
		return false
	click_story(story, Vector2(1504, 1060))
	if not story.get_node("SaveMenu").visible:
		fail("The Control Panel's LOAD button must show the slot list")
		return false
	click_story(story, Vector2(448, 57))
	if not await wait_for_panel(story.get_node("SaveMenu"), "_grid_entry"):
		return false
	click_story(story, Vector2(150, 165), MOUSE_BUTTON_MIDDLE)
	var disk_saves := StorySaves.new(save_path)
	if not disk_saves.peek(13).get("locked", false) or disk_saves.write(13, snapshot):
		fail("A locked slot must reject overwrites after reopening the store")
		return false
	if disk_saves.write(121, snapshot) or disk_saves.write(145, snapshot):
		fail("Manual saves must leave the Auto and Quick slots reserved")
		return false
	if not disk_saves.write(1, snapshot) or not disk_saves.edit_comment(1, "test") \
			or not disk_saves.move_slot(1, 2):
		fail("The slot store must save, edit and move an unlocked slot")
		return false
	disk_saves = StorySaves.new(save_path)
	if not disk_saves.peek(1).is_empty() or disk_saves.peek(2).get("comment") != "test" \
			or not disk_saves.delete_slot(2) or not StorySaves.new(save_path).peek(2).is_empty():
		fail("Slot edits, moves and deletions must survive reopening the store")
		return false
	click_story(story, Vector2(150, 165))
	await menus_left()
	if story.get_node("SaveMenu").visible or story.call("current_text") != next_beat:
		fail("Loading a locked slot must still resume its saved story beat")
		return false
	# Loading closes the rails. Wait until TITLE is reachable by the pointer again.
	var title_point := Vector2(1776, 1060)
	move_story_pointer(story, title_point)
	if not await wait_for_panel(panels, "_control_progress"):
		return false
	click_story(story, title_point)
	var returning := Time.get_ticks_msec() + 4000
	while app.get("_screen") == story and Time.get_ticks_msec() < returning:
		await process_frame
	if app.get("_screen").name == "BootScreen":
		app.get("_screen")._skip()
	var resumed_title := app.get_node_or_null("TitleScreen")
	if resumed_title == null:
		fail("The Control Panel's TITLE button must return to the title")
		return false
	var store: StorySaves = app.get("_saves")
	var newer := {"version": 1, "scene": "usual_dream", "beat": "treize_trapped", "text_complete": true}
	if not store.write(1, newer) or store.newest_slot() != 1:
		fail("Could not prepare a newer save to verify explicit slot selection")
		return false
	settings.call("set_value", "option_219", 219)
	(resumed_title.get_node("Buttons/Continue") as BaseButton).pressed.emit()
	await process_frame
	var title_load := app.get_node_or_null("SaveMenu") as Control
	if title_load == null or app.has_node("StoryScreen"):
		fail("CONTINUE must open LOAD without resuming a slot automatically")
		return false
	if title_load.get("_tab_buttons").size() != 16 or title_load.get("_grid_entry") >= 1.0:
		fail("LOAD must have all thirteen tabs and three tools, and animate its slot grid")
		return false
	title_load.call("_select_page", 1)
	var first_moving: Rect2 = title_load.call("_grid_rect", 0)
	var last_moving: Rect2 = title_load.call("_grid_rect", 11)
	if first_moving.position != (title_load.call("_slot_rect", 0) as Rect2).position \
			or last_moving.position != (title_load.call("_slot_rect", 11) as Rect2).position:
		fail("Changing pages must not move the save cards")
		return false
	title_load.call("_select_page", 0)
	move_story_pointer(title_load, Vector2(150, 165))
	await create_timer(0.20).timeout
	var glow := title_load.get_node_or_null("CardGlow") as Control
	if glow == null or glow.modulate.r <= 0.0:
		fail("Hovering a slot must animate the shared additive thumbnail feedback")
		return false
	click_story(title_load, Vector2(448, 57))
	if not await wait_for_panel(title_load, "_grid_entry"):
		return false
	click_story(title_load, Vector2(150, 165))
	var confirmation := title_load.get("_confirmation") as Control
	if not confirmation.visible or app.has_node("StoryScreen"):
		fail("Choosing a filled slot must wait for the original confirmation")
		return false
	var yes := confirmation.get_node("Yes") as BaseButton
	if not await confirmation_ready(confirmation):
		return false
	click_story(title_load, yes.get_rect().get_center())
	await confirmation.answered
	await process_frame
	await menus_left()
	var resumed_story := app.get_node_or_null("StoryScreen")
	if resumed_story == null or resumed_story.call("current_text") != next_beat:
		fail("Choosing a slot from CONTINUE must restore that saved beat")
		return false
	var last_cliff: Dictionary = resumed_story.call("snapshot")
	last_cliff.beat = "emilie_yes"
	last_cliff.text_complete = true
	if not resumed_story.call("restore", last_cliff):
		fail("The whole voiced cliff sequence must be reachable")
		return false
	await settle(resumed_story, accept_event()) # until the loaded screen is there
	send_action("ui_accept")
	await settle(resumed_story, accept_event())
	if resumed_story.call("current_speaker") != "" or resumed_story.call("current_text") == "":
		fail("The cliff exchange must proceed to its closing narration")
		return false
	send_action("ui_accept")
	send_action("ui_accept")
	await settle(resumed_story, accept_event())
	if resumed_story.call("current_speaker") != ("テオ" if japanese else "Theo"):
		fail("The cliff story must lead into Theo's scene")
		return false
	var before_language: Dictionary = resumed_story.call("snapshot")
	resumed_story.emit_signal("config_requested")
	settings.call("set_value", "ui_language", "en" if japanese else "jp")
	await process_frame
	await process_frame
	app.call("_close_config")
	var after_language: Dictionary = resumed_story.call("snapshot")
	if after_language.beat != before_language.beat \
			or resumed_story.call("current_speaker") != ("テオ" if japanese else "Theo") \
			or resumed_story.call("save_menu_assets").language != ("en" if japanese else "jp"):
		fail("Changing CONFIG language must update the interface without changing the active script")
		return false
	send_action("ui_up")
	var backlog := resumed_story.get_node_or_null("Backlog")
	if backlog == null or not backlog.visible:
		fail("Up must open the original backlog over the current story beat")
		return false
	if not await dismiss_backlog(backlog):
		return false
	if backlog.visible or resumed_story.call("snapshot").beat != before_language.beat:
		fail("Closing backlog must preserve the active story beat")
		return false
	settings.call("set_values", {"text_speed": 100, "auto_speed": 100})
	send_action("ui_down")
	if not await wait_for_panel(resumed_story.get_node("Panels"), "_control_progress"):
		return false
	click_story(resumed_story, Vector2(1150, 1060))
	await create_timer(0.9).timeout
	if resumed_story.call("snapshot").beat == before_language.beat:
		fail("Auto Mode must advance finished unvoiced dialogue after its delay")
		return false
	click_story(resumed_story, Vector2(960, 500), MOUSE_BUTTON_RIGHT)
	await menus_left()
	var sleep: Dictionary = resumed_story.call("snapshot")
	sleep.beat = "theo_wishes_for_a_dream"
	sleep.text_complete = true
	if not resumed_story.call("restore", sleep):
		fail("The opening must reach Theo falling asleep")
		return false
	deadline = Time.get_ticks_msec() + 5000
	while resumed_story.get("waiting") and Time.get_ticks_msec() < deadline:
		await process_frame
	if resumed_story.get("waiting"):
		fail("The restored dream did not finish loading")
		return false
	send_action("ui_accept")
	await settle(resumed_story, accept_event())
	var dream_ambience := resumed_story.get_node_or_null("Audio/Loop2") as AudioStreamPlayer
	if not check_opening_audio(dream_ambience, "Effects", "sea01#.ogg"):
		fail("Entering the beach dream must start the original wave ambience")
		return false
	settings.call("set_values", {"text_speed": 50, "skip_mode": 278})
	send_action("ui_down")
	if not await wait_for_panel(resumed_story.get_node("Panels"), "_control_progress"):
		return false
	click_story(resumed_story, Vector2(1210, 1060))
	sleep.text_complete = false
	if not resumed_story.call("restore", sleep) or resumed_story.call("snapshot").text_complete:
		fail("Loading a partially revealed beat must cancel Skip Mode without completing the text")
		return false
	return true


func wait_for_panel(panels: Node, progress: StringName) -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while float(panels.get(progress)) < 1.0:
		if Time.get_ticks_msec() >= deadline:
			fail("The story panel did not finish opening: %s" % progress)
			return false
		await process_frame
	return true


func send_action(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	root.push_input(event)


func move_story_pointer(story: Control, point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point * story.size / Vector2(1920, 1080)
	root.push_input(motion, true)


func click_story(story: Control, point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var click := InputEventMouseButton.new()
	click.position = point * story.size / Vector2(1920, 1080)
	click.button_index = button
	click.pressed = true
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)


func check_opening_audio(player: AudioStreamPlayer, bus: StringName, filename: String) -> bool:
	var expected := AudioStreamOggVorbis.load_from_file("user://game/%s/%s" % [
		"se" if bus == &"Effects" else "voice", filename,
	])
	return player != null and player.playing and player.bus == bus and player.stream != null \
		and expected != null and is_equal_approx(player.stream.get_length(), expected.get_length())


func check_opening_frame(app: Control, line_count: int, partial := false, english_second := false) -> bool:
	app.set_process(false)
	app.get_node("GameCursor").hide()
	await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	app.set_process(true)
	var columns: Array[Vector2i] = []
	var on_line := false
	var peak := 0.0
	for y in image.get_height():
		var left := image.get_width()
		var right := -1
		for x in image.get_width():
			var pixel := image.get_pixel(x, y)
			peak = maxf(peak, pixel.r)
			if maxf(pixel.r, maxf(pixel.g, pixel.b)) > 0.08:
				left = mini(left, x)
				right = x
		if right >= 0:
			if absf(float(y) / image.get_height() - 0.5) > 0.065:
				fail("Opening must be black outside its centered text; found artwork at row %d" % y)
				return false
			if not on_line:
				columns.append(Vector2i(left, right))
			else:
				var span := columns.back() as Vector2i
				columns[-1] = Vector2i(mini(span.x, left), maxi(span.y, right))
		on_line = right >= 0
	if columns.size() != line_count:
		fail("Expected %d centered text lines, saw %d" % [line_count, columns.size()])
		return false
	if partial:
		if columns[0].y >= image.get_width() * 0.64:
			fail("The opening must render a partial reveal before showing the complete sentence")
			return false
		return true
	if peak < 0.85:
		fail("The original opening text has a bright white outline; peak %.3f" % peak)
		return false
	if english_second:
		var width := float(columns[0].y - columns[0].x) / image.get_width()
		if width < 0.49 or width > 0.52:
			fail("The second opening sentence must match the PC text width, got %.3f" % width)
			return false
	for span in columns:
		if absf(float(span.x + span.y) / (2.0 * image.get_width()) - 0.5) > 0.025:
			fail("Each opening line must be horizontally centered: %s in width %d" % [
				span, image.get_width(),
			])
			return false
	return true


func fail(message: String) -> void:
	push_error(message)
	quit(1)


func confirmation_ready(dialog: Control) -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while not dialog.call("is_ready_for_input") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not dialog.call("is_ready_for_input"):
		fail("Confirmation did not finish opening")
		return false
	return true
