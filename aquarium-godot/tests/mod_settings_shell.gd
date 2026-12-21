extends SceneTree
## Exercise the host shell used when a package opens settings from MOD MENU.

const Shell := preload("res://mods/ui/mod_settings_shell.gd")
const Kit := preload("res://mods/ui/ui_kit.gd")
var failures := 0
var returns := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	root.size = Vector2i(1280, 720)
	var contents := VBoxContainer.new()
	var label := Label.new()
	label.text = "A mod's settings"
	contents.add_child(label)
	var page := Shell.new()
	page.back_requested.connect(func() -> void: returns += 1)
	page.setup(contents, null, "Settings", "VOLTAR", Callable())
	root.add_child(page)
	for _frame in 4:
		await process_frame

	var background: Control = page.get_node("MenuBackdrop")
	var panel: PanelContainer = page.get_node("Paper")
	var scroll: ScrollContainer = page.get_node("Paper/Insets/SettingsScroll")
	var back: Button = page.get_node("Footer/Back")
	var bounds := Rect2(Vector2.ZERO, page.size)
	var back_rect := back.get_global_rect()
	check(background.get_rect() == bounds and background.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"Menu backdrop fills the shell and leaves input alone")
	check((panel.get_theme_stylebox("panel") as StyleBoxFlat).bg_color == Color.WHITE and
		label.get_theme_color("font_color") == Kit.INK, "Game-colored content sheet keeps package text readable")
	check(contents.get_parent() == scroll and scroll.follow_focus and bounds.encloses(scroll.get_global_rect()),
		"Package settings remain scrollable and inside the sheet")
	check(bounds.encloses(back_rect) and back_rect.size.x < 200 and back_rect.position.y > page.size.y - 70
		and back_rect.end.x > page.size.x - 30 and back.has_focus(), "Back is a focused, compact footer tab")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var paper := image.get_pixelv(Vector2i(Vector2(image.get_size()) * Vector2(0.8, 0.75)))
		check(paper.r > 0.98 and paper.g > 0.98 and paper.b > 0.98, "Native settings sheet renders white")

	back.pressed.emit()
	check(returns == 1, "Back button returns through host navigation")
	var event := InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	root.push_input(event, true)
	check(returns == 2, "Cancel uses the same route, including Android Back")
	page.queue_free()
	await process_frame
	print("Mod settings shell: %d failures" % failures)
	quit(int(failures > 0))


func check(ok: bool, why: String) -> void:
	if not ok:
		failures += 1
		printerr(why)
