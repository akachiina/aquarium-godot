extends Control
## CONFIG's white sheet: 24 px from the sides, from y 94 to 62 px above the bottom, corners of 21 px, no
## shadow (measured on system/configbase.png). Follows the control's size, so a taller or wider window gets a
## larger sheet with the same margins; `max_width` keeps it from spreading across very wide windows.

const Theme_ := preload("res://installation/ui/port_theme.gd")

var top := 94.0
var bottom := 62.0
var side := 24.0
var max_width := 0.0

var _box := StyleBoxFlat.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.bg_color = Color.WHITE
	_box.set_corner_radius_all(Theme_.SHEET_RADIUS)
	_box.anti_aliasing_size = 1.0
	resized.connect(queue_redraw)


func rect() -> Rect2:
	var width := size.x - side * 2.0
	if max_width > 0.0:
		width = minf(width, max_width)
	return Rect2((size.x - width) / 2.0, top, width, size.y - top - bottom)


func _draw() -> void:
	_box.draw(get_canvas_item(), rect())
