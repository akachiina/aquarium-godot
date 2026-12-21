extends SceneTree
## Checks hit padding against original atlas positions rather than a redesigned layout.
const Geometry := preload("res://story/touch_panel_layout.gd")
const Panels := preload("res://story/story_panels.gd")
const Settings := preload("res://config/settings.gd")
const Gestures := preload("res://story/touch_gestures.gd")
const InputEvents := preload("res://presentation/input_events.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var rects: Array[Rect2] = [Rect2(0, 0, 40, 30), Rect2(47, 0, 40, 30)]
	check(Geometry.hit(rects, Vector2(48, 10), Vector2(20, 12)) == 1, "Native artwork takes priority over expanded neighbor")
	check(Geometry.hit(rects, Vector2(44, 34), Vector2(20, 12)) == 1, "Nearest control owns the expanded gap")
	swipe_checks()
	var settings := Settings.new("user://qol-layout-test-%d.cfg" % OS.get_process_id())
	settings.set_values({"quick_config_panel": 148, "save_panel": 146})
	var panel := Panels.new()
	panel.size = Panels.SCREEN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not panel.setup("user://game", "en", settings, ThemeDB.fallback_font):
		printerr("Original UI assets not installed for the test")
		panel.free()
		quit(2)
		return
	root.add_child(panel)
	panel.set_process(false)
	InputEvents.map_controller()
	var slots: Array[int] = []
	var denials: Array[String] = []
	var controls: Array[int] = []
	panel.slot_requested.connect(func(slot: int, save: bool) -> void:
		if save:
			slots.append(slot))
	panel.control_pressed.connect(func(id: int) -> void: controls.append(id))
	panel.slot_failed.connect(func(key: String, _slot: int) -> void: denials.append(key))

	var rail := Vector2(1845, 485)
	check(panel.closed_touch_rail(rail) == Panels.PanelButton.NONE, "Stock Save edge remains narrow")
	panel.set_touch_layout({"touch_targets":"roomy", "hand":"left", "panel_layout":"compact"})
	check(panel.closed_touch_rail(rail) == Panels.PanelButton.SAVE, "Larger target opens original Save edge")
	check(panel.closed_touch_rail(Vector2(20, 485)) != Panels.PanelButton.SAVE, "Retired handedness cannot relocate Save")
	check(panel.handle_event(finger(rail, true)) and panel._touch_rail == Panels.PanelButton.NONE, "Edge tap owns contact until release")
	check(panel.handle_event(finger(rail, false)) and panel._touch_rail == Panels.PanelButton.SAVE, "Release opens original panel")
	panel._save_progress = 1.0
	check(panel._save_x() == Panels.SAVE_X, "Original Save panel does not move")
	check(panel._save_mark(6).x == panel._save_mark(0).x and panel._save_mark(6).y > panel._save_mark(0).y,
		"All Save slots stay in their original column")
	var target := panel._save_mark(6) + Vector2(-12, 33)
	check(panel._adaptive_target(target) == Vector2i(Panels.PanelButton.SAVE, 7), "Touch target extends beyond slot sprite")
	panel.handle_event(finger(target, true))
	check(slots.is_empty(), "Slot waits for release")
	panel.handle_event(finger(target, false))
	check(slots == [7], "Expanded target preserves slot identity")
	panel.handle_event(finger(target, true))
	panel.handle_event(drag(target - Vector2(70, 0)))
	panel.handle_event(finger(target, false))
	check(slots == [7], "Drag away and back cannot save")
	var slot_11 := Vector2(1870, panel._save_hit_rect(11).get_center().y)
	var slot_12 := Vector2(slot_11.x, panel._save_hit_rect(12).get_center().y)
	panel.handle_event(finger(target, true))
	panel.handle_event(drag(slot_11))
	check(panel.preview_slot() == 11, "Scrub reaches slot 11 from the wider rail")
	panel.handle_event(drag(slot_12))
	check(panel.preview_slot() == 12, "Scrub reaches slot 12 without selecting page navigation")
	panel.handle_event(finger(slot_12, false))
	check(panel.preview_slot() == 12 and slots == [7], "Scrub leaves a preview but never saves")
	var card_point := panel._preview_rect(12).get_center()
	check(panel.handle_event(finger(card_point, true)) and panel.handle_event(finger(card_point, false)),
		"Tapping the read-only preview does not propagate to the story")
	panel.handle_event(finger(slot_11, true))
	panel.handle_event(finger(slot_11, false))
	check(slots == [7, 11], "A new deliberate tap still activates slot 11")
	var next_page := panel._save_nav(1) + Vector2(18, 20)
	for i in 10:
		panel.handle_event(finger(next_page, true))
		panel.handle_event(finger(next_page, false))
	check(panel._save_page == 10, "Original next-page arrow reaches Auto bank")
	var protected := panel._save_mark(0) + Vector2(18, 30)
	panel.handle_event(finger(protected, true))
	panel.handle_event(finger(protected, false))
	check(slots == [7, 11] and denials.has("MSG_SAVE_PROTECT"), "Larger touch does not override save protection")

	panel.reveal_touch_rail(Panels.PanelButton.QUICK, Vector2(30, 975))
	panel._quick_progress = 1.0
	var slider := panel._quick.bounds(5, panel._quick_origin())
	var start := Vector2(slider.get_center().x, slider.position.y - 4)
	check(not slider.has_point(start) and panel._adaptive_target(start) == Vector2i(Panels.PanelButton.QUICK, 5),
		"Quick Config slider accepts a press just off the track")
	panel.handle_event(finger(start, true))
	check(panel._slider_drag == 5, "Expanded slider captures its own contact")
	panel.handle_event(drag(Vector2(slider.end.x - 12, start.y)))
	panel.handle_event(finger(Vector2(slider.end.x - 12, start.y), false))
	check(panel._slider_drag == -1 and slots == [7, 11], "Slider release cannot trigger Save")

	panel.reveal_touch_rail(Panels.PanelButton.CONTROL, Vector2(950, 1010))
	panel._control_progress = 1.0
	var original := panel._control_bounds(2)
	var padded := Vector2(original.get_center().x, original.position.y - 8.0)
	check(not original.has_point(padded) and panel._adaptive_target(padded) == Vector2i(Panels.PanelButton.CONTROL, 2),
		"Original lower toolbar gains an invisible hit area")
	panel.handle_event(finger(padded, true))
	panel.handle_event(finger(padded, false))
	check(controls == [5], "Larger hit area calls the original Replay voice action")
	panel.set_touch_layout({})
	check(not panel.adapted_touch() and panel._control_bounds(2) == original and panel._save_x() == Panels.SAVE_X,
		"Switching device leaves original panel geometry intact")
	var key := InputEventKey.new()
	key.keycode = KEY_DOWN
	key.pressed = true
	check(panel.handle_event(key) and panel.has_key_focus(), "Keyboard focus survives device switch")
	panel.free()
	print("Touch layout: %d failures" % failures)
	quit(int(failures > 0))

func swipe_checks() -> void:
	var gestures := Gestures.new()
	var start := Vector2(500, 500)
	var finish := start + Vector2(49, 0)
	gestures.feed(finger(start, true), 0.0)
	check(gestures.feed(finger(finish, false), 0.2) == -1, "Stock swipe threshold is unchanged")
	gestures.feed(finger(start, true), 1.0, true)
	check(gestures.feed(finger(finish, false), 1.2, true) == Gestures.SLOT_RIGHT, "Assisted swipe uses the same shortcut with less travel")
	gestures.feed(finger(start, true), 2.0, true)
	gestures.claim()
	check(gestures.feed(finger(finish, false), 2.2, true) == -1, "A panel-owned drag cannot trigger a story shortcut")
	gestures.feed(finger(start, true), 3.0, true)
	check(gestures.feed(finger(start + Vector2(12, 0), false), 3.2, true) == -1, "Small tap jitter is not a shortcut")

func finger(point: Vector2, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.pressed = pressed
	return event

func drag(point: Vector2) -> InputEventScreenDrag:
	var event := InputEventScreenDrag.new()
	event.position = point
	return event

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
