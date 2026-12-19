extends HSlider
## The printed track is already in the page; only the SPM thumb moves.

const Pages := preload("res://presentation/sprite_pages.gd")
const SliderThumb := preload("res://presentation/slider_thumb.gd")
const Feedback := preload("res://presentation/button_feedback.gd")

var _highlight: Control
var _thumb_half: Vector2
var _track_width: float
var _feedback := Feedback.new()
var _hovered := false
var _dragging := false


func setup(atlas: Pages, origin: Vector2, width: int) -> void:
	var page := atlas.first_page(0)
	var thumb := atlas.region_texture(page)
	var half := thumb.get_size() * 0.5 if thumb != null else Vector2(12, 12)
	_thumb_half = half
	_track_width = width
	position = origin - half
	size = Vector2(width, 0) + half * 2.0
	min_value = 0
	max_value = 100
	step = 1
	scrollable = false
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for style: String in ["slider", "grabber_area", "grabber_area_highlight"]:
		add_theme_stylebox_override(style, StyleBoxEmpty.new())
	if thumb != null:
		for icon: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
			add_theme_icon_override(icon, thumb)
		_highlight = Control.new()
		_highlight.draw.connect(func(): SliderThumb.draw(_highlight, atlas, Vector2.ZERO, 0, 0))
		_highlight.mouse_filter = MOUSE_FILTER_IGNORE
		var additive := CanvasItemMaterial.new()
		additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_highlight.material = additive
		_highlight.modulate = Feedback.additive(0)
		add_child(_highlight)
	mouse_entered.connect(_set_hovered.bind(true))
	mouse_exited.connect(_set_hovered.bind(false))
	drag_started.connect(func(): _dragging = true)
	drag_ended.connect(func(_changed: bool): _dragging = false)


func is_dragging() -> bool:
	return _dragging


func _set_hovered(hovered: bool) -> void:
	_hovered = hovered


func _process(delta: float) -> void:
	if _highlight == null:
		return
	_feedback.advance(delta, editable and (_hovered or has_focus() or _dragging))
	_highlight.position = SliderThumb.center(Vector2(_thumb_half.x, size.y * 0.5), _track_width, ratio)
	_highlight.modulate = Feedback.additive(_feedback.strength())
