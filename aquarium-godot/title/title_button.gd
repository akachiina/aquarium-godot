extends BaseButton
## The OFF and ON pieces stay aligned in the same 1920×1080 design space.

const Pages := preload("res://presentation/sprite_pages.gd")
const WhiteMix := preload("res://presentation/white_mix.gdshader")
const HOVER_TICKS := 60 # 0x19A(100, 0, 40): 100 centiseconds.

var action: String

var _pages: Pages
var _normal: int
var _highlight: int
var _bounds: Rect2
var _menu_offset := Vector2.ZERO
var _hover_alpha := 0.0
var _hover_animation: Tween
var _selected := false
var _highlight_layer: Node2D
var _hover_material := ShaderMaterial.new()
var _hover_tick := 0
var _hover_remainder := 0.0


func setup(pages: Pages, normal: int, action_id: String) -> void:
	_pages = pages
	_normal = normal
	_highlight = normal + 9
	action = action_id
	_bounds = pages.bounds(normal)
	size = _bounds.size
	set_entry_tick(0.0)
	disabled = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL


func _ready() -> void:
	_hover_material.shader = WhiteMix
	_highlight_layer = Node2D.new()
	_highlight_layer.name = "Highlight"
	_highlight_layer.draw.connect(_draw_highlight)
	_highlight_layer.hide()
	add_child(_highlight_layer)
	set_process(false)


func authored_bounds() -> Rect2:
	return _bounds


## A different slot translates the whole sprite, not the atlas crop. The
## optional height cap keeps hit areas disjoint in the denser MOD layout.
func set_menu_slot(y: float, hit_height := -1.0) -> void:
	var next := Vector2(0, y - _bounds.position.y)
	position += next - _menu_offset
	_menu_offset = next
	size = Vector2(_bounds.size.x, minf(_bounds.size.y, hit_height) if hit_height >= 0.0 else _bounds.size.y)


func set_entry_tick(time: float) -> void:
	# 30 frames at 60 Hz. The original fades linearly while the slide
	# advances by 30, 29, …, 1 units over those same frames.
	var tick := clampi(floori(time), 0, 30)
	var distance := tick * (61 - tick) * 0.5
	var x := -100 + int(100.0 * distance / 465.0)
	position = _bounds.position + _menu_offset + Vector2(x, 0)
	modulate.a = floorf(tick * 256.0 / 30.0) / 256.0


func set_selected(selected: bool) -> void:
	if selected == _selected:
		return
	_selected = selected
	if _hover_animation != null and _hover_animation.is_running():
		_hover_animation.kill()
	set_process(selected)
	if not selected:
		_set_hover_alpha(0.0)
		return
	# title.bin bank 6 selects mode 2 on the ON pieces, then starts an independent white pulse.
	_hover_tick = 0
	_hover_remainder = 0.0
	_highlight_layer.material = _hover_material
	_hover_material.set_shader_parameter("white_level", 0.0)
	_set_hover_alpha(1.0)


func _process(delta: float) -> void:
	_hover_remainder += delta * 60.0
	var elapsed := floori(_hover_remainder)
	if elapsed == 0:
		return
	_hover_remainder -= elapsed
	_hover_tick = (_hover_tick + elapsed) % HOVER_TICKS
	# FUN_006a3930: table at a 16-bit turn, then its signed 10-bit cosine and two fixed-point scales.
	var turn := floori(_hover_tick * 65536.0 / HOVER_TICKS)
	var wave := int(cos(TAU * turn / 65536.0) * 1024.0)
	var range_40 := 102 - ((((wave * 102 + 512) >> 10) + 102) >> 1)
	var level := (204 * range_40) >> 8 # 80% × (0..40%) in the original 256-based units
	_hover_material.set_shader_parameter("white_level", level / 255.0)


func flash_selection() -> void:
	set_process(false)
	_highlight_layer.material = null
	_set_hover_alpha(1.0)
	_hover_animation = create_tween()
	_hover_animation.tween_method(_set_hover_alpha, 1.0, 0.0, 100.0 / 60.0)


func _set_hover_alpha(alpha: float) -> void:
	_hover_alpha = alpha
	_highlight_layer.visible = alpha > 0.0
	_highlight_layer.queue_redraw()


func _draw() -> void:
	if _pages == null:
		return
	_pages.draw_page(self, _normal, -_bounds.position, 1.0)


func _draw_highlight() -> void:
	_pages.draw_page(_highlight_layer, _highlight, -_bounds.position, _hover_alpha)
