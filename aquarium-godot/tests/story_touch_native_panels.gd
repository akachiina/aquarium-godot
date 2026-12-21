extends SceneTree
## Exercise in-place scaling with the installed JP and EN atlases.
const Panels := preload("res://story/story_panels.gd")
const Settings := preload("res://config/settings.gd")
const PanelButton := Panels.PanelButton
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for language in ["jp", "en"]:
		var settings := Settings.new("user://native-touch-%s-%d.cfg" % [language, Time.get_ticks_usec()])
		settings.set_values({"quick_config_panel": 148, "save_panel": 146, "text_speed": 50})
		var panel := Panels.new()
		panel.size = Panels.SCREEN
		root.add_child(panel)
		panel.set_process(false)
		if not panel.setup("user://game", language, settings, ThemeDB.fallback_font):
			printerr("Native atlas unavailable: ", language)
			quit(2)
			return
		var control: Rect2 = panel._control_bounds(2)
		panel.set_touch_layout({"panel_reveal": "hold"})
		check(panel.adapted_touch() and panel._quick_transform() == Transform2D.IDENTITY,
			"Hold alone retains touch capture and stock art")
		panel.set_touch_layout({"panel_reveal": "hold", "panel_size": "large", "touch_targets": "roomy"})
		check(panel.closed_touch_rail(Vector2(600, 1040)) == PanelButton.NONE, "No new launcher area")
		for region in [[Vector2(25, 760), PanelButton.QUICK], [Vector2(1100, 1045), PanelButton.CONTROL],
				[Vector2(1880, 540), PanelButton.SAVE]]:
			var p: Vector2 = region[0]
			check(panel.closed_touch_rail(p) == region[1], "Hold targets the original edge")
			check(not panel.handle_event(touch(p, true), true) and panel._touch_rail == PanelButton.NONE,
				"Panel input cannot open a rail directly with a tap in hold mode")
		panel.reveal_touch_rail(PanelButton.QUICK, Vector2(25,760))
		panel._quick_progress = 1.0
		var start: Vector2 = panel._quick_hit_rect(5).get_center()
		var drag := InputEventScreenDrag.new()
		drag.position = start + Vector2(95, 0)
		check(panel._quick_hit_rect(5).size.x > panel._quick.bounds(5, panel._quick_origin()).size.x,
			"Visual and target geometry both grow")
		panel.handle_event(touch(start, true), true)
		panel.handle_event(drag, true)
		check(settings.value("text_speed") == 50, "A drag is preview-only")
		var cancel := touch(drag.position, false)
		cancel.canceled = true
		panel.handle_event(cancel, true)
		check(settings.value("text_speed") == 50, "Interrupted drag does not commit")
		panel.reveal_touch_rail(PanelButton.QUICK, Vector2(25,760))
		panel.handle_event(touch(start, true), true)
		panel.handle_event(drag, true)
		panel.handle_event(touch(drag.position, false), true)
		check(settings.value("text_speed") == panel._slider_value(5, drag.position.x) and settings.value("text_speed") > 50,
			"Release commits through the inverse of the visual slider transform")
		var far := Vector2(710, 315)
		check(panel.handle_event(touch(far, true), true), "Outside touch is captured")
		check(panel._touch_rail == PanelButton.QUICK and panel.handle_event(touch(far, false), true)
			and panel._touch_rail == PanelButton.NONE, "Outside release dismisses without passing to the story")
		panel._quick_progress = 0
		panel._save_progress = 1.0
		panel.reveal_touch_rail(PanelButton.SAVE, Vector2(1900, 540))
		var slots: Array[int] = []
		panel.slot_requested.connect(func(i: int, _save: bool): slots.append(i))
		for index in range(1, Panels.SAVE_ROWS + 1):
			var rect: Rect2 = panel._save_hit_rect(index)
			check(rect.size.y > 68, "Save tile grows")
			check(panel._adaptive_target(rect.get_center()) == Vector2i(PanelButton.SAVE, index), "Slot in the original order")
			if index < Panels.SAVE_ROWS:
				check(not rect.intersects(panel._save_hit_rect(index + 1)), "Adjacent slot art/hit cores do not overlap")
		var slot: Vector2 = panel._save_hit_rect(7).get_center()
		panel.handle_event(touch(slot, true), true)
		check(slots.is_empty(), "Save waits for release")
		panel.handle_event(touch(slot, false), true)
		check(slots == [7], "Native slot command is retained")
		panel.set_touch_layout({})
		check(panel._control_bounds(2) == control and panel._control_transform() == Transform2D.IDENTITY
			and panel._touch_rail == PanelButton.NONE, "Device handoff restores stock geometry")
		panel.free()
	print("Native touch panels: %d failures" % failures)
	quit(int(failures != 0))


func touch(p: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = p
	event.pressed = pressed
	return event


func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
