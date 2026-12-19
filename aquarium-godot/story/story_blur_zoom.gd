extends Node2D
## BlurZoom (0xFF) keeps one accumulated picture between rendered frames. The original
## takes one enlarged sample of that picture, then lays the new raw stage over it.
## Separate, nested viewports guarantee raw stage → history write → display ordering.

const ShaderCode := """
shader_type canvas_item;
render_mode unshaded, blend_disabled;
uniform sampler2D current_picture : filter_linear, repeat_disable;
uniform sampler2D previous_picture : filter_linear, repeat_disable;
uniform vec2 shrink = vec2(1.0);
uniform float weight = 1.0;
void fragment() {
	vec4 current = texture(current_picture, UV);
	if (weight < 1.0) {
		vec2 at = vec2(0.5) + (UV - vec2(0.5)) * shrink;
		current = mix(texture(previous_picture, at), current, weight);
	}
	COLOR = current;
}
"""

const NATIVE_PADDED_SIZE := Vector2(1984, 1116)

var _raw := SubViewport.new()
var _history: Array[SubViewport] = [SubViewport.new(), SubViewport.new()]
var _blend: Array[ShaderMaterial] = []
var _output := Node2D.new()
var _output_rect := Rect2()
var _latest := -1
var _size := Vector2i.ZERO
var _weight := 1.0
var _shrink := Vector2.ONE


func _init() -> void:
	var shader := Shader.new()
	shader.code = ShaderCode
	for buffer: SubViewport in [_raw, _history[0], _history[1]]:
		buffer.world_2d = World2D.new()
		buffer.disable_3d = true
		buffer.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_history[0])
	_history[0].add_child(_history[1])
	_history[1].add_child(_raw)
	for buffer: SubViewport in _history:
		var rect := ColorRect.new()
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("current_picture", _raw.get_texture())
		rect.material = material
		buffer.add_child(rect)
		_blend.append(material)
	add_child(_output)


func _ready() -> void:
	RenderingServer.frame_pre_draw.connect(_render_frame)


func take_picture(picture: Node2D) -> void:
	picture.reparent(_raw, false)


func configure(size: Vector2, level: float, zoom: float) -> void:
	var pixels := Vector2i(size.round()).max(Vector2i(2, 2))
	if pixels != _size:
		_size = pixels
		_raw.size = pixels
		for buffer: SubViewport in _history:
			buffer.size = pixels
		reset_history()
	_output_rect.size = size
	_weight = clampf(level / 256.0, 0.0, 1.0)
	# Native BlurZoom draws into a 32x18 guard on each side of the 1920x1080 stage.
	# With the authored centered enlargement, every sample stays in the visible crop.
	# The ratio retains that guard without allocating or exposing it around the port's stage.
	var padding := Vector2(zoom, zoom * 9.0 / 16.0) * 2.0
	_shrink = NATIVE_PADDED_SIZE / (NATIVE_PADDED_SIZE + padding)


## The next presented frame seeds the surface, also when loading into another active pulse.
func reset_history() -> void:
	_latest = -1


func _render_frame() -> void:
	if not is_visible_in_tree() or _size == Vector2i.ZERO:
		return
	var next := 0 if _latest < 0 else 1 - _latest
	var material := _blend[next]
	var seed := _latest < 0
	material.set_shader_parameter("previous_picture", _raw.get_texture() if seed else _history[_latest].get_texture())
	material.set_shader_parameter("weight", 1.0 if seed else _weight)
	material.set_shader_parameter("shrink", _shrink)
	_raw.render_target_update_mode = SubViewport.UPDATE_ONCE
	_history[next].render_target_update_mode = SubViewport.UPDATE_ONCE
	# Updating a TextureRect here queues its draw until the *next* frame. Submit the
	# texture rect directly so this frame displays the render target it just wrote.
	var item := _output.get_canvas_item()
	RenderingServer.canvas_item_clear(item)
	RenderingServer.canvas_item_add_texture_rect(item, _output_rect, _history[next].get_texture().get_rid())
	_latest = next
