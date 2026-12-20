extends VBoxContainer
## Host-owned navigation around a fresh mod settings page.
signal back_requested

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		back_requested.emit()
