extends RefCounted
## Last intentional pointing device. Keyboard and controller focus do not place a mouse cursor.

var touch := false


func _init(start_with_touch := false) -> void:
	touch = start_with_touch


## Observe physical events at the window boundary, before a game or popup control consumes them.
## Godot's emulated button events remain available to existing GUI controls but never draw a cursor.
func observe(event: InputEvent) -> bool:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return false
	var next := touch
	if event is InputEventScreenTouch:
		if event.canceled:
			return false
		next = true
	elif event is InputEventScreenDrag:
		next = true
	elif event is InputEventMouseMotion and event.relative.length_squared() >= 1.0:
		next = false
	elif event is InputEventMouseButton and event.pressed:
		next = false
	if next == touch:
		return false
	touch = next
	return true
