extends "res://installation/ui/pill_button.gd"
## A check box with its label after it, as the confirmation window's "Do not show again.": the whole row
## takes the pointer, the box pulses when focused, pressing flips it.

signal changed(checked: bool)

const GAP := 18.0

var checked := false:
	set(value):
		checked = value
		art = Art.cell("checkbox", 1 if checked else 0, 2, false)
		queue_redraw()

const Art := preload("res://installation/ui/installer_art.gd")
const ConfigTextScript := preload("res://installation/ui/config_text.gd")


func _init() -> void:
	super()
	look = Look.PULSE
	text_style = "label"
	checked = false
	hit_margin = 8.0
	pressed.connect(func() -> void:
		checked = not checked
		changed.emit(checked))


func _fit() -> void:
	var box := art.get_size() if art != null else Vector2(28, 28)
	var look_ := Theme_.style(text_style, language)
	var line: float = look_.font.get_height(look_.size)
	custom_minimum_size = Vector2(ceilf(box.x + GAP + _text_width()), ceilf(maxf(box.y, line)))
	size = custom_minimum_size
	queue_redraw()


func _box() -> Rect2:
	var box := art.get_size() if art != null else Vector2(28, 28)
	return Rect2(Vector2(0, (size.y - box.y) / 2.0).round(), box)


func _draw() -> void:
	var box := _box()
	if art != null:
		draw_texture_rect(art, box, false)
	else:
		draw_rect(box.grow(-2), Theme_.PINK, checked)
	var look_ := Theme_.style(text_style, language)
	var factor := Theme_.width_of(text_style, language)
	var font: Font = look_.font
	var font_size: int = look_.size
	var baseline := (size.y + font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(factor, 1.0))
	draw_string(font, Vector2((box.end.x + GAP) / factor, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, look_.color)
	draw_set_transform(Vector2.ZERO)


func _draw_glow() -> void:
	if art != null:
		_glow.draw_texture_rect(art, _box(), false)
