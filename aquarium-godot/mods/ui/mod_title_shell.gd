extends Control
## The app owns this shell and navigation. A replacement only owns its view.
signal recovery_requested

var _covered := false
var _notice := Callable()


func set_config_overlay(active: bool) -> void:
	_covered = active
	focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if active else Control.FOCUS_BEHAVIOR_INHERITED
	mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if active else Control.MOUSE_BEHAVIOR_INHERITED
	process_mode = Node.PROCESS_MODE_DISABLED if active else Node.PROCESS_MODE_INHERIT


func actions_available() -> bool:
	return is_inside_tree() and is_visible_in_tree() and not _covered and not is_queued_for_deletion()


func cancel_start() -> void:
	set_config_overlay(false)


func prepare_for_exit() -> void:
	set_config_overlay(true)


func show_message(message: String) -> void:
	if _notice.is_valid():
		_notice.call(message)


func _input(event: InputEvent) -> void:
	if not actions_available() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	var recover: bool = (event is InputEventKey and event.pressed and not event.echo \
		and event.ctrl_pressed and event.physical_keycode == KEY_M) \
		or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK)
	if recover:
		get_viewport().set_input_as_handled()
		recovery_requested.emit()
