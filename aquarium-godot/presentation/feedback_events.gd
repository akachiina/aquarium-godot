extends Node
## Owner of the last real input route. This node exists only with an active subscriber.
const UI_INPUT_MS := 350
static var _active: WeakRef
var deliver := Callable()
var story_gate := Callable()
var _live_story := false
var _input_kind := ""
var _device := -1
var _input_at := -1
var _focused := true
var _suspended := false


func _enter_tree() -> void:
	_active = weakref(self)
	Input.joy_connection_changed.connect(_joy_changed)


func _exit_tree() -> void:
	interrupt()
	if Input.joy_connection_changed.is_connected(_joy_changed):
		Input.joy_connection_changed.disconnect(_joy_changed)
	if _current() == self:
		_active = null


static func _current() -> Node:
	return _active.get_ref() as Node if _active != null else null


static func target() -> Dictionary:
	var node := _current()
	return node.route() if node != null else {}


static func ui_cue(cue: String) -> void:
	match cue:
		"select": publish("interface", "activate")
		"cancel": publish("interface", "back")


static func publish(category: String, action: String, detail := {}) -> void:
	var node := _current()
	if node != null:
		node.route_effect(category, action, detail)


func route() -> Dictionary:
	if not _focused or _suspended or _input_kind.is_empty():
		return {}
	return {"input": _input_kind, "device": _device,
		"recent": _input_at >= 0 and Time.get_ticks_msec() - _input_at <= UI_INPUT_MS,
		"story": _live_story and story_gate.is_valid() and story_gate.call() == true}


func route_effect(category: String, action: String, detail: Dictionary) -> void:
	if category == "lifecycle":
		if action == "story_live":
			_live_story = true
			return
		if action == "cancel_story":
			_live_story = false
		_send(category, action, detail)
		return
	if route().is_empty():
		return
	if category == "interface" and action != "panel_reveal" and (_input_at < 0 or Time.get_ticks_msec() - _input_at > UI_INPUT_MS):
		return
	_send(category, action, detail)


func _send(category: String, action: String, detail := {}) -> void:
	if deliver.is_valid():
		deliver.call({"category": category, "action": action, "input": _input_kind,
			"device": _device, "detail": detail})


func _input(event: InputEvent) -> void:
	if not _focused or _suspended or event.device == InputEvent.DEVICE_ID_EMULATION or event.is_echo():
		return
	if event is InputEventScreenTouch:
		if not event.canceled:
			_set_route("touch", -1)
	elif event is InputEventJoypadButton:
		_set_route("controller", event.device)
	elif event is InputEventJoypadMotion and absf(event.axis_value) >= 0.65:
		if _input_kind != "controller" or _device != event.device:
			_set_route("controller", event.device, false)
	elif event is InputEventMouseMotion and event.relative.length_squared() >= 16.0:
		if _input_kind != "mouse":
			_set_route("mouse", -1, false)
	elif event is InputEventMouseButton:
		_set_route("mouse", -1)
	elif event is InputEventKey:
		_set_route("keyboard", -1)


func _set_route(kind: String, device: int, committing := true) -> void:
	if kind != _input_kind or device != _device:
		if not _input_kind.is_empty():
			interrupt()
		_input_kind = kind
		_device = device
	if committing:
		_input_at = Time.get_ticks_msec()


func interrupt() -> void:
	_send("lifecycle", "cancel")
	_input_kind = ""
	_device = -1
	_input_at = -1


func _joy_changed(device: int, connected: bool) -> void:
	if not connected and _input_kind == "controller" and _device == device:
		interrupt()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focused = false
			interrupt()
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_focused = true
		NOTIFICATION_APPLICATION_PAUSED:
			_suspended = true
			interrupt()
		NOTIFICATION_APPLICATION_RESUMED:
			_suspended = false
