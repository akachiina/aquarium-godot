extends SceneTree
## The original check window enters its input handler only after the opening fade.
const Assets := preload("res://presentation/game_assets.gd")
const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Scene := preload("res://config/config_screen.tscn")
const InputEvents := preload("res://presentation/input_events.gd")

var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func mouse(target: Control, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = target.get_global_rect().get_center()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	root.push_input(e, true)


func click(target: Control) -> void:
	mouse(target, true)
	mouse(target, false)


func _run() -> void:
	root.size = Vector2i(1920, 1080)
	InputEvents.map_controller()
	var settings := Settings.new("user://test-confirmation-entry.cfg")
	settings.set_values({"ui_language":"en", "save_panel":147, "menu_animation_speed":50, "confirm_reset":233})
	var layout := Layout.new()
	if not layout.load_assets("user://game", "en"):
		quit(2)
		return
	var screen := Scene.instantiate()
	screen.setup(layout, Assets.new("user://game"), settings, false)
	root.add_child(screen)
	await process_frame
	var modal = screen.get_node("%Confirmation")
	var yes: Control = modal.get_node("Yes")
	var skip: Control = modal.get_node("DoNotShowAgain")
	var outcomes := []
	modal.answered.connect(func(accepted: bool, skip_next: bool): outcomes.append([accepted, skip_next]))
	(screen.get_node("Tabs/Row116") as BaseButton).pressed.emit()
	check(modal.visible and modal._fade_ticks == 8, "Reset opens with eight native ticks at speed 50")
	for pressed: bool in [true, false]:
		var escape := InputEventAction.new()
		escape.action = &"ui_cancel"
		escape.pressed = pressed
		root.push_input(escape, true)
		var joy := InputEventJoypadButton.new()
		joy.button_index = JOY_BUTTON_B
		joy.pressed = pressed
		root.push_input(joy, true)
	click(skip)
	click(yes)
	check(not skip.get("active"), "Early checkbox press must not change the preference")
	check(not modal._answering, "Early cancel, controller and YES must not answer")
	mouse(yes, true)
	await modal._fade.finished
	mouse(yes, false)
	check(outcomes.is_empty() and modal.visible and not modal._answering, "Release alone cannot activate YES after the fade")
	check(settings.value("save_panel") == 147, "Early input must leave settings unchanged")
	if modal.visible and not modal._answering:
		click(skip)
		click(yes)
		if modal._answering:
			await modal.answered
	check(outcomes == [[true, true]], "First complete post-fade YES must answer once with checkbox selected")
	check(settings.value("save_panel") == 146 and settings.value("confirm_reset") == 234, "Accepted reset restores tab defaults and saves skip preference")
	await process_frame
	root.remove_child(screen)
	screen.free()
	print("Confirmation entry: ", failures, " failures")
	quit(1 if failures else 0)
