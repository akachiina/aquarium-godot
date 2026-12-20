extends Control
## Text as the original's menus print it: one PortTheme style, Latin condensed to 0.8 width (Japanese at
## full width), optionally wrapped to the control's width. Godot's Label cannot condense (a font transform
## squeezes the glyphs but not their advances), so this draws a TextParagraph under a horizontal scale and
## reports its own minimum size. Used for every text of the installer except the pills' labels.

const Theme_ := preload("res://installation/ui/port_theme.gd")

var text := "":
	set(value):
		if value != text:
			text = value
			_reshape()
var style := "label":
	set(value):
		style = value
		_reshape()
var language := "en":
	set(value):
		language = value
		_reshape()
var wrap := false:
	set(value):
		wrap = value
		_reshape()
var align := HORIZONTAL_ALIGNMENT_LEFT:
	set(value):
		align = value
		queue_redraw()
var line_spacing := 6.0
## The text in each language: the layout takes the largest, so changing language moves nothing.
## False: the rivals only keep the height (the width of a line that something follows may differ).
var rivals_width := true
var rivals := {}:
	set(value):
		rivals = value
		_reshape()
## Overrides the style's colour (state colours such as a dimmed label).
var color_override := Color(0, 0, 0, 0)
## Overrides the style per language: {"en": {font, size, color}, ...}; a language it lacks keeps the style.
## The UI Kit sets it to the measured roles (ui_type.gd) when the installed game is there.
var look_override := {}:
	set(value):
		look_override = value
		_reshape()

var _paragraph := TextParagraph.new()
var _width := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	resized.connect(_on_resized)


func _on_resized() -> void:
	if wrap and not is_equal_approx(size.x, _width):
		_reshape()


func scale_x() -> float:
	return 1.0 if look_override.has(language) else Theme_.width_of(style, language)


func _look(code: String) -> Dictionary:
	if look_override.has(code):
		var look: Dictionary = Theme_.style(style, code).duplicate()
		look.merge(look_override[code], true)
		return look
	return Theme_.style(style, code)


func _reshape() -> void:
	var look := _look(language)
	_paragraph.clear()
	_paragraph.add_string(text, look.font, look.size)
	_paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	_width = size.x
	_paragraph.width = (_width / scale_x()) if wrap and _width > 0.0 else -1.0
	var extent := _extent(text, language, _width)
	for code: String in rivals:
		var other := _extent(str(rivals[code]), code, _width)
		extent = Vector2(maxf(extent.x, other.x) if rivals_width else extent.x, maxf(extent.y, other.y))
	custom_minimum_size = Vector2(0.0 if wrap else extent.x, extent.y)
	queue_redraw()


## The size of `body` in `code`, wrapped to `width` when this wraps and the width is known.
func _extent(body: String, code: String, width: float) -> Vector2:
	var look := _look(code)
	var factor := 1.0 if look_override.has(code) else Theme_.width_of(style, code)
	var probe := TextParagraph.new()
	probe.add_string(body, look.font, look.size)
	probe.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	probe.width = (width / factor) if wrap and width > 0.0 else -1.0
	var lines := probe.get_line_count()
	var height := line_spacing * maxi(0, lines - 1)
	var widest := 0.0
	for line in lines:
		height += probe.get_line_size(line).y
		widest = maxf(widest, probe.get_line_width(line))
	return Vector2(ceilf(widest * factor), ceilf(height))


## The size `body` would take in language `code`, on one line.
func measure(body: String, code: String) -> Vector2:
	return _extent(body, code, 0.0)


## The height this text takes when wrapped to `width` (layout that must know it before the container sorts).
func height_for(width: float) -> float:
	var tallest := _extent(text, language, width).y
	for code: String in rivals:
		tallest = maxf(tallest, _extent(str(rivals[code]), code, width).y)
	return tallest


func _draw() -> void:
	var look := _look(language)
	var ink: Color = color_override if color_override.a > 0.0 else look.color
	var factor := scale_x()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(factor, 1.0))
	var y := 0.0
	for line in _paragraph.get_line_count():
		var width := _paragraph.get_line_width(line) * factor
		var x := 0.0
		if align == HORIZONTAL_ALIGNMENT_CENTER:
			x = (size.x - width) / 2.0
		elif align == HORIZONTAL_ALIGNMENT_RIGHT:
			x = size.x - width
		_paragraph.draw_line(get_canvas_item(), Vector2(x / factor, y), line, ink)
		y += _paragraph.get_line_size(line).y + line_spacing
	draw_set_transform(Vector2.ZERO)
