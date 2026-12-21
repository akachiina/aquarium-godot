extends SceneTree

const Feedback := preload("res://presentation/feedback_events.gd")
const Stage := preload("res://story/story_stage.gd")
const Api := preload("res://mods/mod_api.gd")
const Runtime := preload("res://mods/mod_runtime.gd")
const QOL := "io.github.akachiina.aquarium_qol"
var failures := 0

class NativeControl extends Node:
	func _input(event: InputEvent) -> void:
		if event is InputEventJoypadButton and event.pressed:
			Feedback.ui_cue("select")
			get_viewport().set_input_as_handled()



func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var events: Array[Dictionary] = []
	var native := NativeControl.new()
	root.add_child(native)
	var bridge := Feedback.new()
	bridge.deliver = events.append
	root.add_child(bridge)
	Feedback.ui_cue("select")
	check(events.is_empty(), "Activation without real input is silent")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	bridge._input(touch)
	Feedback.ui_cue("cursor")
	check(events.is_empty(), "Hover never dispatches a feedback event")
	Feedback.ui_cue("select")
	check(events.size() == 1 and events.back().input == "touch", "Accepted interface action reaches the native touch route")
	var fake := InputEventMouseButton.new()
	fake.device = InputEvent.DEVICE_ID_EMULATION
	bridge._input(fake)
	check(Feedback.target().input == "touch", "Emulated mouse does not replace real touch")
	var pad := InputEventJoypadButton.new()
	pad.device = 3
	pad.pressed = true
	bridge._input(pad)
	check(events.back().action == "cancel" and Feedback.target().device == 3, "Switch stops the old device and chooses the specific pad")
	bridge._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	Feedback.publish("story", "screen_shake", {"frames": 20, "strength": 24})
	check(events.back().action == "cancel" and Feedback.target().is_empty(), "Backgrounding inhibits every route")
	bridge._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	Feedback.ui_cue("select")
	check(events.back().action == "cancel", "Resume does not replay the last action")
	bridge._input(pad)
	bridge._joy_changed(3, false)
	check(Feedback.target().is_empty(), "A disconnected device cannot vibrate")
	events.clear()
	root.push_input(pad, true)
	check(not events.is_empty() and events.back().input == "controller" and events.back().action == "activate",
		"The last Window sibling tags the actual input before a game control consumes it")
	bridge.free()
	native.free()

	var api := Api.new(QOL, "user://absent")
	check(api.register_feedback_listener(events.append) and not api.register_feedback_listener(events.append),
		"One subscription per mod")
	api._registration_open = false
	check(not api.register_feedback_listener(events.append), "Subscriptions freeze after activation")

	var shakes: Array[String] = []
	var stage := Stage.new()
	stage.authored_feedback.connect(func(id: String, _detail: Dictionary): shakes.append(id))
	var authored := {"c": "shake", "strength": 12, "frames": 20, "period": 1}
	stage.play([authored])
	check(shakes == ["screen_shake"], "Live authored shake emits at its onset")
	stage.restore(stage.state())
	check(shakes.size() == 1, "Restoration does not replay the shake")
	stage.play([{"c": "wait", "frames": 40}, authored])
	stage.complete()
	check(shakes.size() == 1, "Fast-forward of a queued shake does not emit")
	stage.play([{"c": "wait", "frames": 40}, authored])
	stage.play([])
	check(shakes.size() == 1, "Discarding a preceding beat does not emit late")
	stage.play([{"c": "wait", "frames": 40}, authored])
	stage.advance(41)
	check(shakes.size() == 2, "A cue scheduled after a live wait retains its timing")

	var args := OS.get_cmdline_user_args()
	if args.size() == 1:
		var runtime := Runtime.new("user://feedback-test-%d" % Time.get_ticks_usec())
		check(not runtime.has_feedback_listeners(), "Vanilla keeps the input route observer off")
		var ok: bool = runtime.import_package(args[0]).ok and runtime.set_enabled(QOL, true)
		check(ok and runtime.boot() and runtime.mark_boot_ready(), "The exported package activates as an ordinary mod")
		check(runtime.has_feedback_listeners(), "The external QoL package opts into the public event feed")
		var visible := {QOL: runtime._entries[QOL].api._services}
		var consumer := Api.new("test.haptic.consumer", "user://game", visible)
		var request: Variant = consumer.service(QOL, "haptics", 1)
		check(request is Callable and consumer.service_contracts(QOL).has("haptics"),
			"Another mod can discover the exact version without importing the provider")
		if request is Callable:
			check(not request.call("story", "knock"), "A dependency cannot trigger story rumble outside a live story")
		check(Api.new("test.other.mod", "user://game").service(QOL, "haptics", 1) == null,
			"The service is not visible to an undeclared consumer")
		var script := load("res://mod_content/" + QOL + "/haptics.gd") as Script
		check(script != null, "Package includes its own haptic policy")
		if script != null:
			check_policy(script)
		var page := runtime.create_config_page(QOL, "en")
		check(page != null, "Haptics is available in the public CONFIG page")
		if page != null:
			root.add_child(page)
			var haptics := button(page, "Haptics")
			check(haptics != null, "The new settings section is visible")
			if haptics != null:
				haptics.pressed.emit()
				var low := page.find_child("InterfaceIntensity", true, false) as OptionButton
				check(low != null, "The player has explicit levels")
				if low != null:
					low.select(1)
					low.item_selected.emit(1)
					var bytes: Dictionary = runtime._entries[QOL].api.read_data()
					var saved: Dictionary = JSON.parse_string(bytes.data.get_string_from_utf8())
					check(saved.haptic_interface == 35 and saved.haptic_story == 0,
						"Interface is independent of story and persists in mod data")
			page.free()

	print("Mod feedback: %d failures" % failures)
	quit(int(failures > 0))


func check_policy(haptics: Script) -> void:
	var event := {"category": "interface", "action": "confirm", "input": "touch"}
	var prefs := {"haptic_interface": 35, "haptic_story": 0}
	var pads := PackedInt32Array([3])
	check(haptics.plan(event, {}, true, pads).is_empty(), "Haptics is opt-in")
	check(haptics.plan(event, prefs, true, pads).handheld, "Touch on mobile chooses the phone")
	check(haptics.plan(event, prefs, false, pads).is_empty(), "Touch without a supported actuator stays quiet")
	event.input = "controller"
	event.device = 3
	var pulse: Dictionary = haptics.plan(event, prefs, true, pads)
	check(pulse.device == 3 and not pulse.handheld, "Controller on mobile does not vibrate the phone")
	event.device = 4
	check(haptics.plan(event, prefs, true, pads).is_empty(), "No fallback to another controller")
	event.device = 3
	event.category = "story"
	event.action = "screen_shake"
	event.detail = {"frames": 400, "strength": 52}
	check(haptics.plan(event, prefs, true, pads).is_empty(), "Story is disabled independently")
	prefs.haptic_story = 100
	check(haptics.plan(event, prefs, true, pads).duration == 140, "A long authored event has a bounded pulse")
	event.action = "sound_effect"
	event.detail = {"id": "Knock02"}
	check(haptics.plan(event, prefs, true, pads).duration == 36, "Reviewed native knock maps to a short, distinct pulse")
	event.detail = {"id": "falldown12"}
	check(haptics.plan(event, prefs, true, pads).is_empty(), "A reused sitting/fall sound was not enabled")
	event.input = "keyboard"
	check(haptics.plan(event, prefs, true, pads).is_empty(), "Keyboard does not rumble")


func button(node: Node, label: String) -> Button:
	if node is Button and node.text == label:
		return node
	for child: Node in node.get_children():
		var found := button(child, label)
		if found != null:
			return found
	return null


func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
