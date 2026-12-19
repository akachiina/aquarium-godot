extends RefCounted
## A non-viewer plane has a moving picture and a stationary mask. The native compositor
## combines the plane's pictures, stands and objects first, then applies the mask once.

const Visuals := preload("res://story/story_visuals.gd")
const MASKING := """
shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform float mask_alpha = 1.0;
uniform vec2 mask_position;
uniform vec2 mask_size;
void fragment() {
	vec2 at = (UV - mask_position) / mask_size;
	float inside = float(all(greaterThanEqual(at, vec2(0.0))) && all(lessThanEqual(at, vec2(1.0))));
	// A transparent viewport stores premultiplied RGB; scale both colour and alpha.
	COLOR *= texture(mask, at).a * mask_alpha * inside;
}
"""

var _parent: Node2D
var _visuals: Visuals
var _views := {}
var _shader: Shader


func _init(parent: Node2D, visuals: Visuals) -> void:
	_parent = parent
	_visuals = visuals


func update(planes: Dictionary, rect: Rect2) -> void:
	for number: int in _views.keys():
		if not planes.has(number):
			var root: Node2D = _views[number].root
			_parent.remove_child(root)
			root.queue_free()
			_views.erase(number)
	var numbers: Array = planes.keys()
	numbers.sort()
	for number: int in numbers:
		if not _views.has(number):
			var root := Node2D.new()
			var content := Node2D.new()
			root.add_child(content)
			content.draw.connect(_draw_content.bind(number))
			content.tree_exiting.connect(_visuals.let_go.bind(content))
			_parent.add_child(root)
			_views[number] = {"root": root, "content": content, "surface": null, "output": null}
		var view: Dictionary = _views[number]
		view.picture = planes[number]
		view.rect = rect
		view.content.position = view.picture.get("plane_offset", Vector2.ZERO) * rect.size / Visuals.SCREEN
		_set_mask(view, rect)
		view.content.queue_redraw()
		_parent.move_child(view.root, -1)


func _set_mask(view: Dictionary, rect: Rect2) -> void:
	var mask := _visuals.mask_of(view.picture, view.content)
	if mask.is_empty() or not rect.has_area():
		if view.surface != null:
			view.content.reparent(view.root, false)
			view.root.remove_child(view.output)
			view.output.queue_free()
			view.root.remove_child(view.surface)
			view.surface.queue_free()
			view.surface = null
			view.output = null
		return
	if view.surface == null:
		# A distinct target works inside the crossfade's CanvasGroup and BlurZoom's
		# nested viewports without sharing their back buffer. Unmasked planes draw directly.
		var surface := SubViewport.new()
		surface.world_2d = World2D.new()
		surface.disable_3d = true
		surface.transparent_bg = true
		surface.gui_disable_input = true
		view.root.add_child(surface)
		view.content.reparent(surface, false)
		var output := Sprite2D.new()
		output.centered = false
		output.texture = surface.get_texture()
		if _shader == null:
			_shader = Shader.new()
			_shader.code = MASKING
		output.material = ShaderMaterial.new()
		output.material.shader = _shader
		view.root.add_child(output)
		view.surface = surface
		view.output = output
	var surface: SubViewport = view.surface
	var output: Sprite2D = view.output
	surface.size = Vector2i(rect.size.ceil()).max(Vector2i(2, 2))
	var scale := Vector2(surface.size) / rect.size
	surface.canvas_transform = Transform2D(0.0, scale, 0.0, -rect.position * scale)
	surface.render_target_update_mode = SubViewport.UPDATE_ONCE
	output.position = rect.position
	output.scale = Vector2.ONE / scale
	output.material.set_shader_parameter("mask", mask.texture)
	output.material.set_shader_parameter("mask_alpha", mask.alpha)
	output.material.set_shader_parameter("mask_position", Vector2(mask.x, mask.y) / Visuals.SCREEN)
	output.material.set_shader_parameter("mask_size", mask.texture.get_size() / Visuals.SCREEN)


func _draw_content(number: int) -> void:
	var view: Dictionary = _views[number]
	_visuals.draw_picture(view.content, view.picture, view.rect)
