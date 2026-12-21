extends ColorRect
## Short, reversible screen change; the current screen is swapped only under black.

const BarMotion := preload("res://presentation/bar_motion.gd")


func play(speed: float, swap: Callable) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var duration := BarMotion.ticks(speed) / 60.0
	var motion := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_property(self, "color:a", 1.0, duration)
	await motion.finished
	swap.call()
	get_parent().move_child(self, -1)
	# Draw the destination behind the curtain before fading it in.
	await get_tree().process_frame
	motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_property(self, "color:a", 0.0, duration)
	await motion.finished
	queue_free()


func _input(_event: InputEvent) -> void:
	get_viewport().set_input_as_handled()
