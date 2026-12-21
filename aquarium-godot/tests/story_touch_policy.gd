extends SceneTree

const Policy := preload("res://story/touch_policy.gd")
const Panels := preload("res://story/story_panels.gd")
const Settings := preload("res://config/settings.gd")
const Story := preload("res://story/story_screen.gd")

class StoryProbe extends Story:
	var advances := 0

	func _ready() -> void:
		set_process(false)

	func _advance_from_input(_event: InputEvent) -> void:
		advances += 1


var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var policy := Policy.new()
	var edge := Vector2(6, 700)
	var box := Vector2(700, 850)
	check(not policy.feed(finger(0, true), edge, 0), "First edge press can start a hold")
	policy.begin(0, edge, 0, Panels.PanelButton.QUICK)
	check(policy.pending() and policy.progress(449, 450) < 1.0, "Indicator is pending before the threshold")
	check(policy.progress(450, 450) == 1.0, "Hold finishes at the threshold")
	policy.finger = -1 # Host finished the hold and claimed the native gesture.
	check(policy.feed(finger(0, false), edge, 500), "Completed hold swallows release")
	check(not policy.reserved and not policy.released_tap, "Hold never advances")
	policy.feed(finger(0, true), edge, 0)
	policy.begin(0, edge, 0, Panels.PanelButton.QUICK)
	check(policy.feed(finger(1, true), box, 100) and not policy.pending(), "Second finger cancels the hold")
	check(policy.feed(finger(0, false), edge, 120) and policy.reserved, "Capture lasts through the multi-touch sequence")
	check(policy.feed(finger(1, false), box, 140) and not policy.reserved, "Final multi-touch release is consumed")
	policy.feed(finger(0, true), box, 0)
	policy.begin(0, box, 0)
	check(not policy.feed(finger(0, false), box, 100) and policy.released_tap, "A short dialogue tap resolves only on release")
	policy.feed(finger(0, true), box, 0)
	policy.begin(0, box, 0)
	var drag := InputEventScreenDrag.new()
	policy.feed(drag, box + Vector2(50, 0), 60)
	check(not policy.feed(finger(0, false), box, 100) and not policy.released_tap, "Drag-and-return does not become a tap")
	policy.feed(finger(0, true), box, 0)
	policy.begin(0, box, 0)
	policy.clear()
	policy.feed(finger(0, false), box, 100)
	check(not policy.released_tap, "An interrupted sequence cannot advance on an orphan release")

	var settings := Settings.new()
	var panel := Panels.new()
	panel._settings = settings
	check(panel.closed_touch_rail(edge) == Panels.PanelButton.QUICK, "Left edge reveals native Quick Config")
	check(panel.closed_touch_rail(Vector2(1900, 700)) == Panels.PanelButton.SAVE, "Right edge reveals native Save rail")
	check(panel.closed_touch_rail(Vector2(1000, 1055)) == Panels.PanelButton.CONTROL, "Bottom edge reveals native controls")
	check(panel.closed_touch_rail(Vector2(5, 200)) == Panels.PanelButton.NONE, "Blank edges do not invent a panel")
	panel.reveal_touch_rail(Panels.PanelButton.QUICK, edge)
	check(panel.closed_touch_rail(edge) == Panels.PanelButton.NONE, "An already revealed rail does not need another hold")
	panel.release_pointer()
	check(panel.closed_touch_rail(edge) == Panels.PanelButton.QUICK, "Interrupted input releases rail ownership")
	panel.free()
	_story_input_checks(settings)
	_hold_tap_checks()
	_hold_indicator_checks()
	print("Touch policy: %d failures" % failures)
	quit(1 if failures else 0)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + message)


func finger(index: int, pressed: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.pressed = pressed
	return event


func _story_input_checks(settings: Settings) -> void:
	var story := StoryProbe.new()
	story._settings = settings
	var panels := Panels.new()
	panels.name = "Panels"
	panels._settings = settings
	story.add_child(panels)
	for child_name: String in ["SaveMenu", "Confirmation", "Backlog"]:
		var overlay := Control.new()
		overlay.name = child_name
		overlay.hide()
		story.add_child(overlay)
	root.add_child(story)
	story.size = Panels.SCREEN
	panels.size = Panels.SCREEN
	panels.set_process(false)
	story._stage.window = true
	story._choice.hide()
	story._message.alpha = 1.0
	var edges := [[Vector2(120, 700), Panels.PanelButton.QUICK],
		[Vector2(1010, 953), Panels.PanelButton.CONTROL],
		[Vector2(1790, 450), Panels.PanelButton.SAVE]]
	for advance_mode: String in ["native", "dialogue_only"]:
		story.mod_touch_policy = func() -> Dictionary:
			return {"panel_reveal": "hold", "advance": advance_mode}
		panels.set_touch_layout(story.mod_touch_policy.call())
		var before := story.advances
		for i in edges.size():
			var edge: Vector2 = edges[i][0]
			var rail: int = edges[i][1]
			check(panels.closed_touch_rail(edge) == rail, "Wider touch band targets original panel %d" % rail)
			_send(story, edge, true)
			check(story._touch_policy.pending(), "Press begins hold, does not reveal")
			story._tick_touch_hold(story._touch_policy.since + Story.HOLD_RING_ONSET_MS - 1)
			check(not is_instance_valid(story._hold_indicator) or not story._hold_indicator.visible,
				"A brief touch does not flash the hold ring")
			_send(story, edge, false)
			var edge_advances := advance_mode == "native" or story._touch_dialogue_allows(edge)
			before += int(edge_advances)
			check(panels._touch_rail == Panels.PanelButton.NONE and story.advances == before,
				"Quick edge tap follows the dialogue advance setting, without opening a panel")
			_send(story, edge, true)
			story._tick_touch_hold(story._touch_policy.since + Story.HOLD_RING_ONSET_MS)
			check(story._hold_indicator.visible and story._hold_indicator.position.is_equal_approx(edge),
				"The ring starts directly beneath the finger")
			var moved := edge + Vector2(2, 2)
			var drag := InputEventScreenDrag.new()
			drag.position = moved
			story._input(drag)
			story._tick_touch_hold(story._touch_policy.since + 449)
			check(story._hold_indicator.position.is_equal_approx(moved),
				"The ring remains centered during small finger movements")
			check(panels._touch_rail == Panels.PanelButton.NONE and story._hold_indicator.visible,
				"Progress ring appears before activation")
			story._tick_touch_hold(story._touch_policy.since + 450)
			check(panels._touch_rail == rail and not story._hold_indicator.visible, "Hold opens intended rail")
			_send(story, edge, false)
			# A different launch band is still an outside tap, not a new hold.
			var other: Vector2 = edges[(i + 1) % edges.size()][0]
			_send(story, other, true)
			check(panels._touch_rail == rail and not story._touch_policy.pending(),
				"Outside press reserves a dismissal")
			_send(story, other, false)
			check(panels._touch_rail == Panels.PanelButton.NONE, "Dismissal acts on release only")
		var dialogue := Vector2(960, 900)
		panels._control_locked = true
		panels._control_progress = 0.5
		_send(story, dialogue, true)
		_send(story, dialogue, false)
		check(panels._control_locked and panels._touch_pins_hidden, "Touch dismissal preserves pin preference")
		_send(story, dialogue, true)
		_send(story, dialogue, false)
		check(story.advances == before, "Closing animation cannot leak a tap to dialogue")
		panels._control_progress = 0.0
		_send(story, dialogue, true)
		check(not story._touch_policy.pending() and not story._hold_indicator.visible,
			"A regular dialogue tap does not reserve a hold or draw its ring")
		_send(story, dialogue, false)
		check(story.advances == before + 1, "Later deliberate dialogue tap still works")
	story.free()


func _send(story: Story, point: Vector2, pressed: bool) -> void:
	var event := finger(0, pressed)
	event.position = point
	story._input(event)


func _hold_indicator_checks() -> void:
	for dpi: float in [160.0, 240.0, 320.0, 480.0]:
		# The same game frame occupies 360 dp in each case, not the same pixel count.
		var pixel_scale := 360.0 * (dpi / 160.0) / Story.SCREEN.y
		var radius := Story._hold_radius_for_density(dpi, pixel_scale)
		var diameter_dp := 2.0 * radius * pixel_scale * (160.0 / dpi)
		check(is_equal_approx(diameter_dp, Story.HOLD_RING_DIAMETER_DP), "Ring diameter projects to 72 dp")
	check(Story._hold_radius_for_density(0.0, 0.0) == Story.HOLD_RING_FALLBACK_RADIUS,
		"Unknown density uses the larger fallback ring")


func _hold_tap_checks() -> void:
	var edge := Vector2(24, 900)
	for sample in ["quick", "onset", "slow", "drag", "canceled", "completed", "device", "multiple"]:
		var policy := Policy.new()
		policy.feed(finger(0, true), edge, 0)
		policy.begin(0, edge, 0, Panels.PanelButton.QUICK)
		var release := finger(0, false)
		var release_at := 90
		match sample:
			"onset":
				release_at = Story.HOLD_RING_ONSET_MS
			"slow":
				release_at = 400
			"drag":
				var drag := InputEventScreenDrag.new()
				policy.feed(drag, edge + Vector2(10, 0), 40)
				policy.feed(drag, edge, 60)
			"canceled":
				release.canceled = true
			"completed", "device":
				policy.finger = -1 # The host invalidates the reserved finger.
			"multiple":
				policy.feed(finger(1, true), edge, 40)
		check(policy.feed(release, edge, release_at, Story.HOLD_RING_ONSET_MS),
			"Hold sequence remains exclusive on release: " + sample)
		check(policy.released_tap == (sample == "quick"), "Only a brief, uncanceled hold can become a tap: " + sample)
