extends RefCounted
## One definition of the PC input gestures used by every UI surface.


## The original's default controller: button 1 is the left click, button 2 the right one.
## Godot's own UI actions cover the directions only.
static func map_controller() -> void:
	for pair: Array in [["ui_accept", JOY_BUTTON_A], ["ui_cancel", JOY_BUTTON_B]]:
		var button := InputEventJoypadButton.new()
		button.device = -1
		button.button_index = pair[1]
		if not InputMap.action_has_event(pair[0], button):
			InputMap.action_add_event(pair[0], button)


static func is_cancel(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_cancel") or is_right_click(event)


static func is_right_click(event: InputEvent) -> bool:
	return event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT \
		and event.pressed


static func is_primary(event: InputEvent) -> bool:
	return event is InputEventScreenTouch or \
		(event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed)


static func is_advance(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_accept") or is_primary(event) or \
		(event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed)
