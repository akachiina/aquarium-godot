extends Control
## The installation's progress as a pill-shaped bar in the CONFIG sliders' colours: a pale pink track
## and a pink fill. `value` (0..1) only grows; the fill eases towards it so per-file steps do not jitter.

const Theme_ := preload("res://installation/ui/port_theme.gd")

var value: float:
	get: return _value
	set(target): _value = maxf(_value, clampf(target, 0.0, 1.0))
var _value := 0.0
var shown := 0.0
var track := Theme_.HAIRLINE
var fill := Theme_.PINK


func _init() -> void:
	custom_minimum_size = Vector2(0, 18)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func restart() -> void:
	_value = 0.0
	shown = 0.0
	queue_redraw()


func _process(delta: float) -> void:
	var before := shown
	shown = move_toward(shown, value, maxf(0.004, (value - shown) * minf(1.0, delta * 8.0)))
	if shown != before:
		queue_redraw()


func _draw() -> void:
	var radius := size.y / 2.0
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(int(radius))
	box.bg_color = track
	box.draw(get_canvas_item(), Rect2(Vector2.ZERO, size))
	if shown <= 0.0:
		return
	box.bg_color = fill
	box.draw(get_canvas_item(), Rect2(Vector2.ZERO, Vector2(maxf(size.y, size.x * shown), size.y)))
