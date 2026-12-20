extends Control
## Draws the same eight-tick steady focus fade as the original atlas buttons.

const Feedback := preload("res://presentation/button_feedback.gd")

var idle: StyleBoxTexture
var lit: StyleBoxTexture
var _feedback := Feedback.new()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	show_behind_parent = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	var button := get_parent() as Button
	var before := _feedback.progress
	_feedback.advance(delta, button.has_focus() and not button.disabled)
	if _feedback.progress != before:
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	# As with the installer pills, leave the grey plate in place and fade
	# the pink plate over it without scaling the edges or fading the label.
	draw_style_box(idle, rect)
	if _feedback.progress > 0:
		lit.modulate_color.a = _feedback.progress / 8.0
		draw_style_box(lit, rect)
