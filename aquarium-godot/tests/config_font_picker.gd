extends SceneTree
## CONFIG font selection through the actual controls. Run with an installed, disposable profile.

const Layout := preload("res://config/config_layout.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const Driver := preload("res://tests/ui_driver.gd")
const MENU := preload("res://config/config_screen.tscn")
const GAME := "user://game"

var _failed := false


func _initialize() -> void:
	create_timer(25.0).timeout.connect(func() -> void:
		printerr("CONFIG font picker: did not finish")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	var layout := Layout.new()
	if not layout.load_assets(GAME, "en"):
		printerr("CONFIG font picker needs installed game assets")
		quit(1)
		return
	var path := "user://font-picker-test-%d.cfg" % OS.get_process_id()
	var settings := Settings.new(path)
	settings.set_value("system_sound_volume", 0)
	InputEvents.map_controller()
	root.content_scale_size = Vector2i(1920, 1080)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	var screen := MENU.instantiate()
	screen.silent = true
	screen.setup(layout, Assets.new(GAME), settings, false)
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var driver := Driver.new(self)
	await driver.frames(3)
	var tab: Control = screen.get_node("Tabs/Row110")
	await driver.press(tab.get_global_rect().get_center())
	var opener: Control = screen.get_node_or_null("Controls/Row262")
	if opener == null:
		_fail("Missing text font button")
		quit(1)
		return
	var preview: Label = screen.get_node("%TextPreview")
	await driver.press(opener.get_global_rect().get_center())
	var popup := screen.get_node_or_null("FontPicker") as PopupMenu
	if not is_instance_valid(popup) or not popup.visible:
		_fail("The centre font button must open a picker")
		quit(1)
		return
	if popup.item_count < 1 or not popup.is_item_checked(0):
		_fail("The imported original is selected by default")
	await driver.key(KEY_ESCAPE)
	if screen.has_node("FontPicker") or not screen.visible or settings.value("text_font_family", "") != "":
		_fail("Escape closes only the picker without writing settings")
	opener.grab_focus()
	await driver.key(KEY_ENTER)
	popup = screen.get_node_or_null("FontPicker") as PopupMenu
	if not is_instance_valid(popup) or not popup.visible:
		_fail("Enter opens the picker with the font button focused")
		quit(1)
		return
	if popup.item_count > 1:
		var choices: PackedStringArray = preview.font_choices()
		var first := choices[1]
		# The native popup receives keyboard events through the window system, not push_input.
		popup.id_pressed.emit(1)
		popup.hide()
		await driver.frames(3)
		if screen.has_node("FontPicker") or Settings.new(path).value("text_font_family", "") != first:
			_fail("Choosing a family in the popup applies and persists it")
		var left: Control = screen.get_node("Controls/Row263")
		var right: Control = screen.get_node("Controls/Row264")
		await driver.press(left.get_global_rect().get_center())
		if settings.value("text_font_family", "") != "":
			_fail("The previous family is the original")
		await driver.press(left.get_global_rect().get_center())
		if settings.value("text_font_family", "") != choices[-1]:
			_fail("The left arrow wraps to the last family")
		await driver.press(right.get_global_rect().get_center())
		if settings.value("text_font_family", "") != "":
			_fail("The right arrow wraps back to the original")
	else:
		if "--require-system" in OS.get_cmdline_user_args():
			_fail("This run requires a system font")
		popup.id_pressed.emit(0)
		popup.hide()
		if settings.value("text_font_family", "") != "":
			_fail("The original remains available without host fonts")
	DirAccess.remove_absolute(path)
	root.remove_child(screen)
	screen.queue_free()
	await process_frame
	print("CONFIG font picker: ", "failed" if _failed else "OK")
	quit(int(_failed))


func _fail(reason: String) -> void:
	_failed = true
	printerr("FAIL: " + reason)
