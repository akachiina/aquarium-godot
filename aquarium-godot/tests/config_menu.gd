extends SceneTree

var _mouse_at := Vector2.ZERO


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var settings_script := load("res://config/settings.gd") as Script
	if settings_script == null:
		fail("CONFIG needs a reusable settings store")
		return
	var settings: Variant = settings_script.new("user://config-menu-test.cfg")
	settings.set_value("system_sound_volume", 0)
	if not AudioServer.is_bus_mute(AudioServer.get_bus_index("SystemSound")):
		fail("System sound at zero must mute the live audio bus")
		return
	settings.set_value("system_sound_volume", 60)
	var reopened: Variant = settings_script.new("user://config-menu-test.cfg")
	if reopened.value("system_sound_volume") != 60:
		fail("Closing and reopening must preserve the value")
		return
	if "--installed" in OS.get_cmdline_user_args() and not await check_installed_menu():
		return
	print("CONFIG checks passed")
	quit()


func fail(message: String) -> void:
	push_error(message)
	quit(1)


func check_installed_menu() -> bool:
	load("res://config/settings.gd").new().set_value("option_158", 158) # NOW LOADING shown, whatever the profile says
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(app)
	var deadline_boot := Time.get_ticks_msec() + 6000
	while app.has_node("LoadingScreen") and Time.get_ticks_msec() < deadline_boot:
		await process_frame
	var boot := app.get_node_or_null("BootScreen")
	if boot == null:
		fail("The test needs an installed copy of the original game")
		return false
	app.get("_settings").set_value("ui_language", "en")
	boot.call("_leave")
	var deadline := Time.get_ticks_msec() + 6000
	while not app.has_node("TitleScreen/Buttons/Config") and Time.get_ticks_msec() < deadline:
		await process_frame
	var config_button: BaseButton = app.get_node_or_null("TitleScreen/Buttons/Config")
	if config_button == null:
		fail("Missing title CONFIG button")
		return false
	while config_button.disabled and Time.get_ticks_msec() < deadline:
		await process_frame
	if app.get("_config_layout") == null:
		fail("CONFIG assets must be prepared before the title menu is ready")
		return false
	var prepared: RefCounted = app.get("_config_layout")
	if prepared.loaded_tab_pages() != 1:
		fail("Only the first tab's page is loaded ahead: %d" % prepared.loaded_tab_pages())
		return false
	if prepared.get("backdrop") == null or prepared.get("sample_background") == null:
		fail("CONFIG must prepare both large backgrounds before the screen opens")
		return false
	config_button.pressed.emit()
	deadline = Time.get_ticks_msec() + 6000
	while not app.has_node("ConfigScreen") and Time.get_ticks_msec() < deadline:
		await process_frame
	var screen: Control = app.get_node_or_null("ConfigScreen")
	if screen == null:
		fail("Activating CONFIG must open its real scene")
		return false
	if screen.get_node("Tabs").modulate.a != 0.0 or screen.get_node("Title").modulate.a != 0.0 \
			or screen.get_node("%Backdrop").modulate.a >= 1.0:
		fail("CONFIG body, tabs and footer start their independent fades")
		return false
	if screen.get_node("Tabs").position.x >= 0.0 \
			or screen.get_node("%Page").position.x != 0.0 \
			or screen.get_node("%Page").modulate.a >= 1.0 \
			or screen.get_node("Title").position.y <= 1034.0:
		fail("CONFIG tabs must enter from the left while the bottom bar rises")
		return false
	var fading_body: Array[Control] = [screen.get_node("%Page")]
	screen.call("_set_bar_opening", 4.0, fading_body, 8)
	if not is_equal_approx(fading_body[0].modulate.a, 0.5) \
			or fading_body[0].position.x != 0.0:
		fail("CONFIG must stay in place at the middle of its fade")
		return false
	await create_timer(0.6).timeout
	if screen.get_node("Tabs").modulate.a != 1.0 or screen.get_node("Title").modulate.a != 1.0:
		fail("CONFIG tab and system bars must finish their opening fade")
		return false
	if screen.get_node("%Page").modulate.a != 1.0:
		fail("CONFIG must finish its opening fade")
		return false
	if screen.get_node("Tabs").position.x != 0.0 \
			or screen.get_node("%Page").position.x != 0.0 \
			or screen.get_node("Title").position.y != 1034.0:
		fail("CONFIG, tabs and bottom bar must settle at their final positions")
		return false
	await process_frame
	await process_frame
	var longest := 0.0
	for tab: int in [4, 1, 8, 2, 7, 3, 6, 5, 0]:
		var before := Time.get_ticks_usec()
		screen._open_tab(tab)
		await process_frame
		longest = maxf(longest, (Time.get_ticks_usec() - before) / 1000.0)
		for rest in 5: # a player does not change tabs on consecutive frames
			await process_frame
		if screen.get_node("%Page").texture == null or prepared.loaded_tab_pages() > 2:
			fail("Tab %d: its page is shown and no more than two are kept: %d" % [tab, prepared.loaded_tab_pages()])
			return false
	if longest > 33.4:
		fail("Changing tabs must not cost a frame: %.1f ms" % longest)
		return false
	var cursor := app.get_node_or_null("GameCursor") as TextureRect
	if cursor == null or cursor.texture == null or cursor.size != Vector2(36, 50):
		fail("The game cursor must use its 36×50 SPM region in the scaled game canvas")
		return false
	var controller_tab := screen.get_node("Tabs/Row115") as BaseButton
	var options: RefCounted = app.get("_settings")
	options.call("set_value", "quick_config_panel", 149)
	var quick_enable := screen.get_node("Controls/Row148") as Control
	send_mouse_motion(quick_enable.get_global_rect().get_center())
	var ui_sample := screen.get_node("%GameSample")
	if not ui_sample.has_method("preview_value") or ui_sample.call("preview_value", "quick_config_panel") != 148 \
			or options.call("value", "quick_config_panel") != 149:
		fail("Hovering Enable must preview Quick Config without changing the user's setting")
		return false
	options.call("set_value", "quick_config_panel", 148)
	var tab_center := controller_tab.get_global_rect().get_center()
	send_mouse_motion(tab_center)
	var help := screen.get_node("%Help") as Label
	if not help.visible:
		fail("Hovering the Controller tab must show its original help")
		return false
	var help_position := help.position
	send_mouse_motion(tab_center + Vector2(25, 10))
	if help.position != help_position:
		fail("Help must stay anchored to the hovered control as the mouse moves within it")
		return false
	var keyboard_tab := screen.get_node("Tabs/Row112") as BaseButton
	if not check_checkbox_highlight(screen.get_node("Tabs/Row116") as BaseButton):
		return false
	send_mouse_motion(keyboard_tab.get_global_rect().get_center())
	if keyboard_tab.get("highlight_opacity") == null:
		fail("CONFIG buttons need the original gradual highlight state")
		return false
	keyboard_tab.call("_animate_highlight")
	for tick in range(8):
		keyboard_tab.call("_tick_highlight")
	var pulse_start: float = keyboard_tab.get("highlight_opacity")
	var pulse_low := pulse_start
	var pulse_high := pulse_start
	for tick in range(64):
		keyboard_tab.call("_tick_highlight")
		pulse_low = minf(pulse_low, keyboard_tab.get("highlight_opacity"))
		pulse_high = maxf(pulse_high, keyboard_tab.get("highlight_opacity"))
	if pulse_low > 0.01 or pulse_high < 0.99 \
			or not is_equal_approx(pulse_start, keyboard_tab.get("highlight_opacity")):
		fail("Hover and focus must keep pulsing through the original 64-tick sine cycle")
		return false
	var captures_dir := OS.get_environment("AQUARIUM_CONFIG_CAPTURES")
	if not captures_dir.is_empty():
		for tick in range(16):
			keyboard_tab.call("_tick_highlight")
		await capture_state(captures_dir, "tab-pulse-a")
		for tick in range(32):
			keyboard_tab.call("_tick_highlight")
		await capture_state(captures_dir, "tab-pulse-b")
	send_mouse_motion(Vector2(50, 1050))
	keyboard_tab.call("_animate_highlight")
	for tick in range(8):
		keyboard_tab.call("_tick_highlight")
	if keyboard_tab.get("highlight_opacity") != 0.0:
		fail("Leaving a tab must fade its highlight back out")
		return false
	var footer_title := screen.get_node("Title") as BaseButton
	send_mouse_motion(footer_title.get_global_rect().get_center())
	footer_title.call("_animate_highlight")
	for tick in range(24):
		footer_title.call("_tick_highlight")
	footer_title.queue_redraw()
	await process_frame
	if footer_title.self_modulate != Color.WHITE:
		fail("Footer hover must preserve the original sprite colors without tinting or brightening")
		return false
	var disabled_config := screen.get_node("Config") as BaseButton
	send_mouse_motion(disabled_config.get_global_rect().get_center())
	disabled_config.call("_animate_highlight")
	for tick in range(8):
		disabled_config.call("_tick_highlight")
	if not disabled_config.disabled or disabled_config.get("_highlight_progress") != 0:
		fail("The disabled CONFIG footer must not glow on hover")
		return false
	if not help.visible or help.text.is_empty():
		fail("The disabled CONFIG footer must still display its help")
		return false
	var enabled_load := screen.get_node("Load") as BaseButton
	send_mouse_motion(enabled_load.get_global_rect().get_center())
	enabled_load.call("_animate_highlight")
	for tick in range(8):
		enabled_load.call("_tick_highlight")
	if enabled_load.disabled or enabled_load.get("_highlight_progress") != 8:
		fail("The enabled LOAD footer must glow like the other footer buttons")
		return false
	send_mouse_motion(footer_title.get_global_rect().get_center())
	footer_title.call("_animate_highlight")
	for tick in range(8):
		footer_title.call("_tick_highlight")
	if DisplayServer.get_name() != "headless":
		footer_title.set_process(false)
		footer_title.set("_highlight_phase", 47)
		footer_title.call("_tick_highlight")
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var bounds := footer_title.get_global_rect()
		var scale_factor := Vector2(image.get_size()) / Vector2(1920, 1080)
		var region := Rect2i(Vector2i(bounds.position * scale_factor), Vector2i(bounds.size * scale_factor))
		var low := image.get_region(region).get_data()
		footer_title.set("_highlight_phase", 15)
		footer_title.call("_tick_highlight")
		await RenderingServer.frame_post_draw
		var high := root.get_texture().get_image().get_region(region).get_data()
		footer_title.set_process(true)
		if low == high:
			fail("Footer focus must visibly change between highlight phases")
			return false
	if not OS.get_environment("AQUARIUM_CONFIG_CAPTURES").is_empty():
		await capture_state(OS.get_environment("AQUARIUM_CONFIG_CAPTURES"), "footer-hover")
	var settings: RefCounted = app.get("_settings")
	var captures := OS.get_environment("AQUARIUM_CONFIG_CAPTURES")
	if not captures.is_empty():
		await capture_state(captures, "tooltip")
	var game_sample := screen.get_node_or_null("%GameSample") as Control
	if game_sample == null or not game_sample.visible:
		fail("GAME must show the UI sample inside the original page frame")
		return false
	var exit_hide := screen.get_node_or_null("Controls/Row554") as BaseButton
	if exit_hide == null:
		fail("GAME is missing the original Exit message buttons")
		return false
	exit_hide.pressed.emit()
	if settings.call("value", "exit_message") != 0 or not exit_hide.get("active"):
		fail("Exit message must store the table's option value and highlight the choice")
		return false
	(screen.get_node("Controls/Row553") as BaseButton).pressed.emit()
	var japanese := screen.get_node_or_null("Controls/Row561") as BaseButton
	if japanese == null:
		fail("GAME is missing the Japanese language button")
		return false
	japanese.pressed.emit()
	await process_frame
	var localized: Control = app.get_node_or_null("ConfigScreen")
	if localized == screen or settings.call("value", "ui_language") != "jp" \
			or not localized.get_node("Controls/Row561").get("active") \
			or (localized.get_node("%EntryVoice") as AudioStreamPlayer).playing:
		fail("Selecting Japanese must reload CONFIG without replaying its entry voice")
		return false
	if localized.get_node("%Backdrop").modulate.a != 1.0 \
			or localized.get_node("%Page").modulate.a != 1.0 \
			or localized.get_node("Title").position.y != 1034.0:
		fail("Changing language must keep CONFIG fully visible with the footer in place")
		return false
	(localized.get_node("Tabs/Row110") as BaseButton).pressed.emit()
	if localized.get_node("%TextPreview").text != "これはサンプルメッセージです。":
		fail("TEXT must read its sample from the selected UI language")
		return false
	(localized.get_node("Tabs/Row107") as BaseButton).pressed.emit()
	(localized.get_node("Controls/Row562") as BaseButton).pressed.emit()
	await process_frame
	screen = app.get_node_or_null("ConfigScreen")
	for row in range(107, 116):
		var tab := screen.get_node_or_null("Tabs/Row%d" % row) as BaseButton
		if tab == null:
			fail("Missing original CONFIG tab %d" % row)
			return false
		tab.pressed.emit()
		if row == 108:
			var checkbox := screen.get_node("Controls/Row197") as BaseButton
			if not check_checkbox_highlight(checkbox):
				return false
			var jump := screen.get_node_or_null("Controls/Row558") as BaseButton
			if jump == null or not jump.get("active"):
				fail("SYSTEM must default to skipping event starts as specified in buttonex.dat")
				return false
			(screen.get_node("Controls/Row557") as BaseButton).pressed.emit()
			if settings.call("value", "jump_events") != 1:
				fail("SYSTEM must save the stop-at-events choice from the extra table")
				return false
			jump.pressed.emit()
		if screen.get_node("Controls").get_child_count() == 0:
			fail("CONFIG tab %d had no descriptor controls" % row)
			return false
		if row >= 112:
			var assignment := screen.get_node_or_null("Controls/Assignments")
			var expected_slots: int = [82, 8, 10, 15][row - 112]
			if assignment == null or assignment.get_node("Palette").get_child_count() != 28 \
					or assignment.get_node("Slots").get_child_count() != expected_slots:
				fail("Tab %d must have the original command palette and %d slots" % [row, expected_slots])
				return false
		if row == 113:
			var system_cursor := screen.get_node("Controls/Row482") as BaseButton
			var game_cursor := screen.get_node("Controls/Row478") as BaseButton
			system_cursor.pressed.emit()
			if settings.call("value", "mouse_cursor") != 482 or game_cursor.get("active"):
				fail("MOUSE must select either the game cursor or the system cursor")
				return false
			game_cursor.pressed.emit()
		if row == 115:
			var slot: Control = screen.get_node("Controls/Assignments/Slots/Slot0")
			if slot.position != Vector2(381, 332) or slot.size != Vector2(90, 90) \
					or slot.get("command") != 23 or screen.has_node("Controls/Row521"):
				fail("CONTROLLER must show the real Left-Click slot where the PC places it")
				return false
		if not captures.is_empty():
			send_mouse_motion(Vector2(50, 1050))
			await create_timer(0.85 if row == 110 else 0.25).timeout
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().save_png(captures.path_join("%d.png" % row)) != OK:
				fail("Could not save CONFIG tab %d" % row)
				return false
	if not await check_assignments(screen):
		return false
	(screen.get_node("Tabs/Row109") as BaseButton).pressed.emit()
	await reset_current_tab(screen)
	var all_animations := screen.get_node("Controls/Row255") as HSlider
	all_animations.value = 64.0
	for row in range(256, 260):
		if screen.get_node("Controls/Row%d" % row).value != 64.0:
			fail("All animations must update the four individual speed controls")
			return false
	await reset_current_tab(screen)
	(screen.get_node("Tabs/Row111") as BaseButton).pressed.emit()
	if not captures.is_empty():
		var voice_direction := screen.get_node("Controls/Row320") as BaseButton
		var voice_center := voice_direction.get_global_rect().get_center()
		send_mouse_motion(voice_center)
		send_mouse_button(voice_center, MOUSE_BUTTON_LEFT, true)
		send_mouse_button(voice_center, MOUSE_BUTTON_LEFT, false)
		await capture_state(captures, "sound-hover")
		voice_direction.pressed.emit()
	var slider := screen.get_node_or_null("Controls/Row312") as HSlider
	if slider == null:
		fail("System sound needs its original slider")
		return false
	await process_frame
	send_mouse_motion(Vector2(50, 1050))
	send_mouse_motion(slider.get_global_rect().get_center())
	var feedback: RefCounted = slider.get("_feedback")
	var glow_deadline := Time.get_ticks_msec() + 750
	while feedback.get("progress") != 8 and Time.get_ticks_msec() < glow_deadline:
		await process_frame
	if feedback.get("progress") != 8:
		fail("CONFIG sliders must animate the shared thumb glow on hover: rect=%s hovered=%s strength=%s" % [
			slider.get_global_rect(), root.gui_get_hovered_control(), feedback.get("progress"),
		])
		return false
	var slider_center := slider.get_global_rect().get_center()
	var outside := slider_center + Vector2(0, 80)
	var initial_value := slider.value
	send_mouse_button(slider_center, MOUSE_BUTTON_LEFT, true)
	send_mouse_motion(outside, MOUSE_BUTTON_MASK_LEFT)
	slider.release_focus()
	await create_timer(0.18).timeout
	var lit_during_drag: bool = feedback.get("progress") == 8
	send_mouse_button(outside, MOUSE_BUTTON_LEFT, false)
	slider.value = initial_value
	if not lit_during_drag:
		fail("The thumb glow must follow an active drag outside the slider")
		return false
	var before := slider.value
	slider.value = 0.0
	var system_sound := AudioServer.get_bus_index("SystemSound")
	if not AudioServer.is_bus_mute(system_sound):
		fail("The original slider did not mute system sounds")
		return false
	slider.value = 40.0
	if not is_equal_approx(AudioServer.get_bus_volume_db(system_sound), linear_to_db(0.4)):
		fail("The original slider did not apply the requested live volume")
		return false
	var sample: AudioStreamPlayer = screen.get_node("%Sample")
	for preview_button: Array in [[305, "Music"], [307, "Effects"], [309, "CharacterVoice"],
			[313, "SystemSound"], [315, "SystemVoice"]]:
		(screen.get_node("Controls/Row%d" % preview_button[0]) as BaseButton).pressed.emit()
		if not sample.playing or sample.stream == null or sample.bus != StringName(preview_button[1]):
			fail("SOUND did not play the original %s sample on its bus" % preview_button[1])
			return false
		await process_frame
	var capture := OS.get_environment("AQUARIUM_CONFIG_CAPTURE")
	if not capture.is_empty():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(capture)
	(screen.get_node("Tabs/Row116") as BaseButton).pressed.emit()
	var confirm := screen.get_node_or_null("%Confirmation") as Control
	if confirm == null or not confirm.visible or not (confirm.get_node("Artwork") as TextureRect).texture is AtlasTexture:
		fail("Reset must show the original localized confirmation artwork")
		return false
	var yes := confirm.get_node("Yes") as BaseButton
	var no := confirm.get_node("No") as BaseButton
	if yes.get("base_texture") == null or no.get("base_texture") == null:
		fail("YES and NO must keep their original gray sprites visible outside focus")
		return false
	if no.size != Vector2(280, 81) or no.position != Vector2(972, 500) or confirm.modulate.a >= 1.0:
		fail("Reset must fade in with NO positioned and sized by button.dat and the SPM")
		return false
	if not captures.is_empty():
		await create_timer(0.25).timeout
		await capture_state(captures, "reset-dialog")
		if confirm.modulate.a != 1.0 or no.position != Vector2(972, 500):
			fail("The reset dialogue must fade in without moving its artwork")
			return false
	if not await confirmation_ready(confirm):
		return false
	if not check_checkbox_highlight(confirm.get_node("DoNotShowAgain") as BaseButton):
		return false
	if not check_checkbox_highlight(yes) or not check_checkbox_highlight(no):
		return false
	var yes_center := yes.get_global_rect().get_center()
	send_mouse_motion(yes_center)
	await process_frame
	var hovered := root.gui_get_hovered_control()
	if hovered != yes or not yes.has_focus():
		fail("YES must receive the real mouse hover and focus, got %s" % [
			hovered.get_path() if hovered != null else "no control",
		])
		return false
	send_mouse_button(yes_center, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(yes_center, MOUSE_BUTTON_LEFT, false)
	await Signal(confirm, "answered")
	if slider.value != 75.0:
		fail("Reset did not restore the default system-sound volume")
		return false
	if not await check_confirmation_mouse(screen):
		return false
	if not await check_confirmation_after_drag(screen):
		return false
	(screen.get_node("Tabs/Row111") as BaseButton).pressed.emit()
	slider = screen.get_node("Controls/Row312") as HSlider
	slider.value = before
	(screen.get_node("Tabs/Row110") as BaseButton).pressed.emit()
	var preview: Label = screen.get_node("%TextPreview")
	if not preview.visible or preview.text.is_empty():
		fail("TEXT did not show the live sample")
		return false
	var preview_font := preview.get_theme_font("font") as FontVariation
	if preview.text != "This is a sample text." or preview_font == null \
			or not preview_font.base_font is FontFile:
		fail("TEXT must show the original sample and use the font from the game files")
		return false
	var color_picker := screen.get_node_or_null("Controls/TextColor") as BaseButton
	var red := screen.get_node("Controls/Row287") as HSlider
	if color_picker == null or color_picker.item_count != 6 or color_picker.text != "Other":
		fail("TEXT must offer the original character colors and start on Other")
		return false
	color_picker.pressed.emit()
	var color_list := color_picker.get("item_list") as Node
	if color_list == null or not color_list.get("visible") or color_list is PopupPanel \
			or color_list.get_child_count() != 6 or color_picker.get("artwork") == null:
		fail("The color selector must use the original dropdown artwork instead of Godot's popup")
		return false
	if not captures.is_empty():
		(color_list.get_node("Item1") as Control).grab_focus()
		await capture_state(captures, "color-dropdown")
	color_picker.close()
	if color_list.get("visible"):
		fail("Closing the original color list must hide its six items")
		return false
	var other_red := red.value
	color_picker.pressed.emit()
	(color_list.get_node("Item1") as BaseButton).pressed.emit()
	var aqua_red := red.value
	if color_picker.text != "Aqua" or aqua_red <= other_red:
		fail("Choosing Aqua must load Aqua's RGB values from the original table")
		return false
	red.value = 42.0
	color_picker.select(5)
	color_picker.item_selected.emit(5)
	if red.value != other_red:
		fail("Editing Aqua's color must preserve Other's color")
		return false
	color_picker.select(1)
	color_picker.item_selected.emit(1)
	if red.value != 42.0:
		fail("The dropdown must restore the edited color when reselecting a character")
		return false
	(screen.get_node("Controls/Row290") as BaseButton).pressed.emit()
	if red.value != aqua_red:
		fail("Restore must reset the selected character to its original color")
		return false
	var text_speed := screen.get_node("Controls/Row261") as HSlider
	text_speed.value = 100.0
	if preview.visible_characters != -1 and preview.visible_characters != preview.text.length():
		fail("TEXT at maximum speed must display the full sample immediately")
		return false
	await reset_current_tab(screen)
	(screen.get_node("Title") as BaseButton).pressed.emit()
	if not confirm.visible:
		fail("Title must honor the OTHER tab's return confirmation preference")
		return false
	if not await confirmation_ready(confirm):
		return false
	send_mouse_button(Vector2(970, 650), MOUSE_BUTTON_RIGHT, true)
	send_mouse_button(Vector2(970, 650), MOUSE_BUTTON_RIGHT, false)
	await Signal(confirm, "answered")
	if confirm.visible or not is_instance_valid(screen):
		fail("Right-click must dismiss the confirmation and stay in CONFIG")
		return false
	send_mouse_button(Vector2(970, 650), MOUSE_BUTTON_RIGHT, true)
	send_mouse_button(Vector2(970, 650), MOUSE_BUTTON_RIGHT, false)
	deadline = Time.get_ticks_msec() + 4000
	while app.has_node("ConfigScreen") and Time.get_ticks_msec() < deadline:
		await process_frame
	if app.has_node("ConfigScreen") or app.get_node_or_null("TitleScreen") == null:
		fail("CONFIG back did not return to title")
		return false
	config_button = app.get_node("TitleScreen/Buttons/Config")
	deadline = Time.get_ticks_msec() + 4000
	while config_button.disabled and Time.get_ticks_msec() < deadline:
		await process_frame
	config_button.pressed.emit()
	deadline = Time.get_ticks_msec() + 4000
	while not app.has_node("ConfigScreen") and Time.get_ticks_msec() < deadline:
		await process_frame
	var reopened: Control = app.get_node_or_null("ConfigScreen")
	if reopened == null:
		fail("CONFIG must be reopenable after returning to title")
		return false
	(reopened.get_node("Exit") as BaseButton).pressed.emit()
	var quit_confirmation := reopened.get_node("%Confirmation") as Control
	if not await confirmation_ready(quit_confirmation):
		return false
	(quit_confirmation.get_node("Yes") as BaseButton).pressed.emit()
	await Signal(quit_confirmation, "answered")
	var farewell := app.get_node_or_null("GameExit/ExitMessage") as TextureRect
	if farewell == null or not farewell.visible or farewell.texture == null:
		fail("Exit with the GAME message enabled must show the original farewell before quitting")
		return false
	app.queue_free()
	# Let the audio mixer release stopped streams before shutting down the test tree.
	await create_timer(0.1).timeout
	return true


func check_checkbox_highlight(checkbox: BaseButton) -> bool:
	send_mouse_motion(checkbox.get_global_rect().get_center())
	checkbox.call("_animate_highlight")
	for tick in range(8):
		checkbox.call("_tick_highlight")
	for tick in range(64):
		if checkbox.get("highlight_opacity") != 1.0:
			fail("%s must keep its highlight steady while hovered" % checkbox.get_path())
			return false
		checkbox.call("_tick_highlight")
	return true


func check_confirmation_after_drag(screen: Control) -> bool:
	(screen.get_node("Tabs/Row112") as BaseButton).pressed.emit()
	var command := screen.get_node("Controls/Assignments/Palette/Command11") as Control
	var from := command.get_global_rect().get_center()
	send_mouse_motion(from)
	send_mouse_button(from, MOUSE_BUTTON_LEFT, true)
	send_mouse_motion(from - Vector2(24, 0), MOUSE_BUTTON_MASK_LEFT)
	(screen.get_node("Tabs/Row116") as BaseButton).pressed.emit()
	var confirm := screen.get_node("%Confirmation") as Control
	var yes := confirm.get_node("Yes") as BaseButton
	var yes_center := yes.get_global_rect().get_center()
	send_mouse_motion(yes_center, MOUSE_BUTTON_MASK_LEFT)
	send_mouse_button(yes_center, MOUSE_BUTTON_LEFT, false)
	await process_frame
	# The release that ended the old drag is not a click on YES. The next
	# complete press/release must work without reopening the dialog.
	if not await confirmation_ready(confirm):
		return false
	send_mouse_button(yes_center, MOUSE_BUTTON_LEFT, true)
	send_mouse_button(yes_center, MOUSE_BUTTON_LEFT, false)
	var frames := 0
	while confirm.visible and frames < 120:
		await process_frame
		frames += 1
	if confirm.visible:
		var hovered := root.gui_get_hovered_control()
		fail("The first complete YES click after an assignment drag must not be lost: drag=%s hovered=%s focus=%s answering=%s pressed=%s modal=%s/%s yes=%s/%s/%s" % [
			root.gui_get_drag_data(), hovered.get_path() if hovered != null else "none",
			yes.has_focus(), confirm.get("_answering"), yes.button_pressed,
			confirm.modulate, confirm.mouse_filter, yes.modulate, yes.mouse_filter, yes.is_visible_in_tree(),
		])
		return false
	return true


func check_confirmation_mouse(screen: Control) -> bool:
	var confirm := screen.get_node("%Confirmation") as Control
	var yes := confirm.get_node("Yes") as BaseButton
	var no := confirm.get_node("No") as BaseButton
	var responses: Array = []
	var record := func(accepted: bool, _skip: bool) -> void: responses.append(accepted)
	confirm.answered.connect(record)
	for iteration in range(6):
		var target := yes if iteration % 2 == 0 else no
		var point := target.get_global_rect().get_center()
		# Open with the pointer already above the choice, before the fade has finished.
		send_mouse_motion(point)
		(screen.get_node("Tabs/Row116") as BaseButton).pressed.emit()
		await process_frame
		var hovered := root.gui_get_hovered_control()
		if not target.has_focus():
			confirm.answered.disconnect(record)
			fail("Opening reset above a choice must focus it without mouse movement: iteration=%d hovered=%s" % [
				iteration, hovered.get_path() if hovered != null else "none",
			])
			return false
		if not await confirmation_ready(confirm):
			return false
		send_mouse_button(point, MOUSE_BUTTON_LEFT, true)
		send_mouse_button(point, MOUSE_BUTTON_LEFT, false)
		var frames := 0
		while responses.size() == iteration and frames < 120:
			await process_frame
			frames += 1
		if responses.size() != iteration + 1 or responses[iteration] != (iteration % 2 == 0):
			confirm.answered.disconnect(record)
			fail("A real click on YES/NO was lost during reset iteration %d" % iteration)
			return false
	confirm.answered.disconnect(record)
	return true


func check_assignments(screen: Control) -> bool:
	(screen.get_node("Tabs/Row114") as BaseButton).pressed.emit()
	var touch_slot: Control = screen.get_node("Controls/Assignments/Slots/Slot0")
	var touch_command: Control = screen.get_node("Controls/Assignments/Palette/Command11")
	send_mouse_motion(touch_command.get_global_rect().get_center())
	if touch_command.get("highlight_opacity") == null:
		fail("Command tiles need the shared hover highlight")
		return false
	touch_command.call("_animate_highlight")
	for tick in range(8):
		touch_command.call("_tick_highlight")
	var command_low := 1.0
	var command_high := 0.0
	for tick in range(64):
		touch_command.call("_tick_highlight")
		command_low = minf(command_low, touch_command.get("highlight_opacity"))
		command_high = maxf(command_high, touch_command.get("highlight_opacity"))
	if command_low > 0.01 or command_high < 0.99:
		fail("Command tiles must keep pulsing while hovered")
		return false
	for tick in range(64):
		if touch_command.get("highlight_opacity") >= 0.95:
			break
		touch_command.call("_tick_highlight")
	touch_command.queue_redraw()
	await process_frame
	if touch_command.self_modulate != Color.WHITE:
		fail("Command hover must preserve the original sprite colors without tinting or brightening")
		return false
	if DisplayServer.get_name() != "headless":
		touch_command.set_process(false)
		touch_command.set("_highlight_phase", 47)
		touch_command.call("_tick_highlight")
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var bounds := touch_command.get_global_rect()
		var factor := Vector2(image.get_size()) / Vector2(1920, 1080)
		var region := Rect2i(Vector2i(bounds.position * factor), Vector2i(bounds.size * factor))
		var low := image.get_region(region).get_data()
		touch_command.set("_highlight_phase", 15)
		touch_command.call("_tick_highlight")
		await RenderingServer.frame_post_draw
		var high := root.get_texture().get_image().get_region(region).get_data()
		touch_command.set_process(true)
		if low == high:
			fail("Command hover must visibly change between highlight phases")
			return false
	if not OS.get_environment("AQUARIUM_CONFIG_CAPTURES").is_empty():
		await capture_state(OS.get_environment("AQUARIUM_CONFIG_CAPTURES"), "command-hover")
	send_mouse_motion(Vector2(970, 650))
	var source_point := touch_command.get_global_rect().get_center()
	var touch_target := touch_slot.get_global_rect().get_center()
	send_mouse_motion(source_point)
	send_mouse_button(source_point, MOUSE_BUTTON_LEFT, true)
	send_mouse_motion(source_point - Vector2(24, 0), MOUSE_BUTTON_MASK_LEFT)
	send_mouse_motion(touch_target, MOUSE_BUTTON_MASK_LEFT)
	var neighbor := touch_command.get_parent().get_node("Command10") as Control
	if neighbor.self_modulate.r >= touch_command.self_modulate.r or touch_slot.self_modulate != Color.WHITE:
		fail("Dragging must darken the other palette tiles and leave the target slots unchanged")
		return false
	var ghost := screen.get_node_or_null("Controls/Assignments/DragPreview") as Control
	if ghost == null or not ghost.visible or not is_equal_approx(ghost.self_modulate.a, 0.75) \
			or ghost.get_global_rect().get_center().distance_to(touch_target) > 25.0:
		fail("The translucent command must follow the pointer during a drag: %s vs %s" % [
			[ghost.get_global_rect(), ghost.self_modulate.a] if ghost != null else "missing", touch_target,
		])
		return false
	var captures := OS.get_environment("AQUARIUM_CONFIG_CAPTURES")
	if not captures.is_empty():
		await capture_state(captures, "assignment-drag")
	send_mouse_button(touch_target, MOUSE_BUTTON_LEFT, false)
	if touch_slot.get("command") != 11:
		fail("TOUCH must accept a command dropped onto a gesture slot")
		return false
	await reset_current_tab(screen)
	(screen.get_node("Tabs/Row115") as BaseButton).pressed.emit()
	var controller_slot: Control = screen.get_node("Controls/Assignments/Slots/Slot0")
	var controller_command: Control = screen.get_node("Controls/Assignments/Palette/Command11")
	var controller_center := controller_command.get_global_rect().get_center()
	send_mouse_button(controller_center, MOUSE_BUTTON_MIDDLE, true)
	send_mouse_button(controller_center, MOUSE_BUTTON_MIDDLE, false)
	var controller := InputEventJoypadButton.new()
	controller.button_index = JOY_BUTTON_A
	controller.pressed = true
	root.push_input(controller, true)
	if controller_slot.get("command") != 11:
		fail("CONTROLLER must capture the pressed controller button in assignment mode")
		return false
	await reset_current_tab(screen)
	(screen.get_node("Tabs/Row112") as BaseButton).pressed.emit()
	var palette := screen.get_node("Controls/Assignments/Palette")
	var slots := screen.get_node("Controls/Assignments/Slots")
	var slot: Control = slots.get_node("Slot0")
	var target := slot.get_global_rect().get_center()
	var source: Control = palette.get_node("Command11")
	drag_command(source.get_global_rect().get_center(), target)
	if slot.get("command") != 11:
		fail("Dragging a command onto F1 must assign it via viewport input")
		return false
	(screen.get_node("Tabs/Row113") as BaseButton).pressed.emit()
	var mouse_middle: Control = screen.get_node("Controls/Assignments/Slots/Slot1")
	source = screen.get_node("Controls/Assignments/Palette/Command11")
	var source_center := source.get_global_rect().get_center()
	send_mouse_button(source_center, MOUSE_BUTTON_MIDDLE, true)
	send_mouse_button(source_center, MOUSE_BUTTON_MIDDLE, false)
	var blank := Vector2(970, 650)
	send_mouse_button(blank, MOUSE_BUTTON_MIDDLE, true)
	send_mouse_button(blank, MOUSE_BUTTON_MIDDLE, false)
	if mouse_middle.get("command") != 11:
		fail("MOUSE must capture a middle button after entering assignment mode")
		return false
	await reset_current_tab(screen)
	(screen.get_node("Tabs/Row112") as BaseButton).pressed.emit()
	slot = screen.get_node("Controls/Assignments/Slots/Slot0")
	if slot.get("command") != 11:
		fail("Reopening KEYBOARD must keep the assigned F1 command")
		return false
	send_mouse_button(target, MOUSE_BUTTON_MIDDLE, true)
	send_mouse_button(target, MOUSE_BUTTON_MIDDLE, false)
	if slot.get("command") != 0:
		fail("Middle-click must remove the assigned F1 command")
		return false
	source = screen.get_node("Controls/Assignments/Palette/Command12")
	source_center = source.get_global_rect().get_center()
	send_mouse_button(source_center, MOUSE_BUTTON_MIDDLE, true)
	send_mouse_button(source_center, MOUSE_BUTTON_MIDDLE, false)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_F1
	key.pressed = true
	root.push_input(key, true)
	if slot.get("command") != 12:
		fail("Keyboard capture must assign the command to the pressed physical key")
		return false
	var next_slot := screen.get_node("Controls/Assignments/Slots/Slot1") as Control
	drag_command(target, next_slot.get_global_rect().get_center())
	var persisted := ConfigFile.new()
	if persisted.load("user://settings.cfg") != OK \
			or persisted.get_value("preferences", "input_5_0", -1) != 0 \
			or persisted.get_value("preferences", "input_5_1", -1) != 12:
		fail("Moving an assignment must persist both the cleared source and the new destination")
		return false
	drag_command(next_slot.get_global_rect().get_center(), blank)
	if next_slot.get("command") != 0:
		fail("Dragging a keyboard assignment to blank space must remove it")
		return false
	await reset_current_tab(screen)
	if slot.get("command") != 18:
		fail("Reset must restore Panic Mode to F1")
		return false
	if DisplayServer.get_name() != "headless":
		var video := screen.get_parent().get_node("TitleScreen/Video") as Control
		var command := screen.get_node("Controls/Assignments/Palette/Command11") as Control
		video.hide()
		screen.modulate.a = 0.0
		await RenderingServer.frame_post_draw
		var fading_out := root.get_texture().get_image()
		slot.hide()
		command.hide()
		await RenderingServer.frame_post_draw
		var hidden := root.get_texture().get_image()
		var factor := Vector2(hidden.get_size()) / Vector2(1920, 1080)
		for tile: Control in [slot, command]:
			var bounds := tile.get_global_rect()
			var region := Rect2i(Vector2i(bounds.position * factor), Vector2i(bounds.size * factor))
			if fading_out.get_region(region).get_data() != hidden.get_region(region).get_data():
				fail("Assignment tile %s must fade completely with CONFIG" % tile.name)
				return false
		slot.show()
		command.show()
		screen.modulate.a = 1.0
		video.show()
	await process_frame
	return true


func drag_command(from: Vector2, to: Vector2) -> void:
	send_mouse_motion(from)
	send_mouse_button(from, MOUSE_BUTTON_LEFT, true)
	send_mouse_motion(from - Vector2(24, 0), MOUSE_BUTTON_MASK_LEFT)
	send_mouse_motion(to, MOUSE_BUTTON_MASK_LEFT)
	send_mouse_button(to, MOUSE_BUTTON_LEFT, false)


func capture_state(directory: String, state: String) -> void:
	await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png(directory.path_join(state + ".png")) != OK:
		fail("Could not save CONFIG state " + state)


func send_mouse_motion(position: Vector2, mask: int = 0) -> void:
	root.warp_mouse(position)
	var event := InputEventMouseMotion.new()
	event.position = position
	event.relative = position - _mouse_at
	event.button_mask = mask
	_mouse_at = position
	root.push_input(event, true)


func send_mouse_button(position: Vector2, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = button
	event.pressed = pressed
	_mouse_at = position
	root.push_input(event, true)


func reset_current_tab(screen: Control) -> void:
	(screen.get_node("Tabs/Row116") as BaseButton).pressed.emit()
	var confirm := screen.get_node("%Confirmation") as Control
	if confirm.visible and await confirmation_ready(confirm):
		(confirm.get_node("Yes") as BaseButton).pressed.emit()
		await Signal(confirm, "answered")


func confirmation_ready(dialog: Control) -> bool:
	var deadline := Time.get_ticks_msec() + 2000
	while not dialog.call("is_ready_for_input") and Time.get_ticks_msec() < deadline:
		await process_frame
	if not dialog.call("is_ready_for_input"):
		fail("Confirmation did not finish opening")
		return false
	return true
