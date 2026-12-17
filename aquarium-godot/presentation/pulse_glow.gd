extends Control
## What the pointer or the keys are on, drawn again over it additively and pulsing with the shared CButton envelope
## (ButtonFeedback): the glow of a thumbnail or a pill. A screen sets `painter` (a Callable taking the canvas to draw
## on) and calls `update` every frame; the envelope fades in over eight ticks and fades out the same way.

const Feedback := preload("res://presentation/button_feedback.gd")

var feedback := Feedback.new()
var painter := Callable()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	material = CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	modulate = Feedback.additive(0.0)


func update(delta: float, focused: bool, alpha := 1.0) -> void:
	feedback.advance(delta, focused)
	modulate = Feedback.additive(feedback.strength() * alpha)
	queue_redraw()


## The strength the glow has now, 0 to 1.
func strength() -> float:
	return feedback.strength()


func _draw() -> void:
	if painter.is_valid():
		painter.call(self)
