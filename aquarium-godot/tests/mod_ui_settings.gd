extends SceneTree
const Ui := preload("res://mods/ui/mod_ui.gd")
var failures := 0
var presses := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)

func run() -> void:
	var ui := Ui.new()
	var owner := VBoxContainer.new()
	root.add_child(owner)
	var action := ui.make_footer_action("Apply", func(): presses += 1)
	owner.add_child(action)
	action.grab_focus()
	var notice := ui.make_notice()
	owner.add_child(notice)
	check(ui.show_notice(notice, "First", 0.02), "start timed notice")
	check(ui.show_notice(notice, "Second"), "replace timed with persistent")
	await create_timer(0.05).timeout
	check(notice.visible and notice.text == "Second" and notice.accessibility_name == "Second", "replacement survives old timeout")
	check(root.gui_get_focus_owner() == action, "notice stole focus")
	for down: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"ui_accept"
		event.pressed = down
		root.push_input(event, true)
	check(presses == 1, "focused footer action not activated exactly once")
	check(ui.show_notice(notice, "Temporary", 0.02), "restart timed notice")
	await create_timer(0.1).timeout
	check(not notice.visible, "notice did not expire")
	check(ui.show_notice(notice, "Persistent") and ui.dismiss_notice(notice) and not notice.visible, "dismiss persistent")
	check(ui.show_notice(notice, "Leaving", 0.1), "start before teardown")
	owner.queue_free()
	await process_frame
	await process_frame
	check(not is_instance_valid(notice), "status survives its owner")
	print("MOD_UI_SETTINGS failures=", failures)
	quit(1 if failures else 0)
