extends SceneTree
## Run with --script res://tests/mod_menu_preview.gd. Pass -- --test to exercise actions.
const Locales := preload("res://mods/mod_locale.gd")
const PublicUi := preload("res://mods/ui/mod_ui.gd")
const Menu := preload("res://mods/ui/mod_menu.tscn")
var events: Array = []
var errors := 0

func _initialize() -> void:
	call_deferred("_run")

func _expect(condition: bool, description: String) -> void:
	if not condition:
		push_error(description)
		errors += 1

func _icon() -> Texture2D:
	var badge := Image.new()
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96"><rect width="96" height="96" rx="19" fill="#6eb7de"/><path fill="none" stroke="white" stroke-width="5" stroke-linecap="round" d="M48 30v44m-10-34h20M26 59c1 10 11 17 22 17s21-7 22-17"/><circle cx="48" cy="23" r="7" fill="none" stroke="white" stroke-width="5"/></svg>'
	badge.load_svg_from_string(svg)
	return ImageTexture.create_from_image(badge)

func _run() -> void:
	var menu = Menu.instantiate()
	menu.configure([
		{"id":"example.harbor", "title":"Harbor Lights", "icon":_icon(), "description":"A synthetic scene with a custom shader.", "version":"1.0.0", "enabled":false, "loaded":false},
		{"id":"example.locale", "title":"Sample language", "version":"0.1.0", "enabled":true, "loaded":false},
	], true)
	root.add_child(menu)
	await process_frame
	await process_frame
	if "--focus" in OS.get_cmdline_user_args():
		for button in menu.find_children("*", "BaseButton", true, false):
			if button.get("text") == "Enable on next start": button.grab_focus()
	if "--fallback" in OS.get_cmdline_user_args():
		menu._list.get_child(1).pressed.emit()
	if "--diagnostics" in OS.get_cmdline_user_args():
		menu._tab_buttons[1].pressed.emit()
	if "--settings" in OS.get_cmdline_user_args():
		menu._tab_buttons[2].pressed.emit()
	if not "--test" in OS.get_cmdline_user_args(): return
	var opened_diagnostics: Array = []
	menu.diagnostics_requested.connect(func(id): opened_diagnostics.append(id))
	menu._tab_buttons[1].pressed.emit()
	_expect(menu._pages[1].visible and not menu._pages[0].visible, "Diagnostics tab must replace Installed")
	for button in menu._diagnostic_rows.find_children("*", "BaseButton", true, false):
		button.pressed.emit()
		break
	_expect(opened_diagnostics == ["example.harbor"], "Diagnostics must act on the displayed package")
	menu._tab_buttons[2].pressed.emit()
	_expect(menu._pages[2].visible and not menu._pages[1].visible, "Settings tab must replace Diagnostics")
	menu._tab_buttons[0].pressed.emit()
	_expect(menu._pages[0].visible and not menu._pages[2].visible, "Installed tab must restore package details")
	var toggle: BaseButton
	for node in menu.find_children("*", "BaseButton", true, false):
		if node.get("text") == "Enable on next start": toggle = node
	_expect(toggle != null, "The inactive package must offer activation")
	menu.activation_requested.connect(func(id, enabled): events.append([id, enabled]))
	if toggle:
		toggle.grab_focus()
		Input.action_press("ui_accept")
		await process_frame
		Input.action_release("ui_accept")
		await process_frame
		if not menu._dialog.visible:
			# Synthetic action state is polled by gameplay, but native GUI consumes events.
			var press := InputEventAction.new()
			press.action = "ui_accept"
			press.pressed = true
			root.push_input(press)
			press = press.duplicate()
			press.pressed = false
			root.push_input(press)
			await process_frame
		_expect(menu._dialog.visible and events.is_empty(), "First activation must wait for the trust dialog")
		menu._dialog.get_ok_button().pressed.emit()
		await process_frame
		_expect(events == [["example.harbor", true]], "Confirmation must identify the selected mod")
	_expect(menu._list.get_child_count() == 2, "Both packages must appear")
	var locales := Locales.new()
	_expect(locales.register("org.example.ui", "qaa-menu", "Synthetic", {"aquarium.mod_menu.settings": "TEST SETTINGS"}, {}),
		"register synthetic interface strings")
	menu.free()
	var translated := Menu.instantiate()
	translated.initial_tab = 2
	translated.translate_mod_ui = func(key: String, fallback: String): return locales.resolve_ui("qaa-menu", key, fallback)
	translated.configure([], true)
	root.add_child(translated)
	_expect(translated._tab_buttons[2].text == "TEST SETTINGS" and translated._pages[2].visible
		and translated._tab_buttons[0].text == "INSTALLED", "translated shell preserves fallback and current tab")
	translated.free()
	var kit := PublicUi.new()
	var panel := kit.make_panel()
	var layout := VBoxContainer.new()
	panel.add_child(layout)
	root.add_child(panel)
	var heading := kit.make_section("Control example")
	var slider := kit.make_slider()
	var list := kit.make_list()
	layout.add_child(heading)
	layout.add_child(slider)
	layout.add_child(list)
	list.add_item("One")
	list.add_item("Two")
	var changes: Array[float] = []
	slider.value_changed.connect(func(value: float): changes.append(value))
	slider.max_value = 3
	slider.step = 1
	slider.grab_focus()
	for down in [true, false]:
		var event := InputEventAction.new()
		event.action = "ui_right"
		event.pressed = down
		root.push_input(event)
	await process_frame
	_expect(changes == [1.0] and slider.has_focus(), "kit slider responds through native keyboard events")
	_expect(kit.set_caption(heading, "セクション", "ja-JP") and heading.accessibility_name == "セクション",
		"kit sections accept live localized captions")
	_expect(list.get_item_count() == 2 and slider.theme == list.theme and panel.theme == list.theme,
		"author-native list and slider use the shared reusable theme")
	var confirmed: Array[String] = []
	var dialog := kit.make_confirmation("Test", "Continue?", func(): confirmed.append("yes"))
	panel.add_child(dialog)
	dialog.popup_centered()
	await process_frame
	_expect(dialog.visible and dialog.get_cancel_button().has_focus() and confirmed.is_empty(),
		"new confirmation starts focused on cancel without treating opening as consent")
	dialog.confirmed.emit()
	_expect(confirmed == ["yes"], "public confirmation forwards the confirmed action")
	panel.free()
	print("MOD MENU preview: %d failures" % errors)
	quit(int(errors != 0))
