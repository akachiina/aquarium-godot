extends SceneTree

const Policy := preload("res://story/touch_policy.gd")
const Panels := preload("res://story/story_panels.gd")
const Settings := preload("res://config/settings.gd")
const Story := preload("res://story/story_screen.gd")

var failures := 0


func _initialize() -> void:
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
	check(Story != null, "Story input integration compiles")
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
