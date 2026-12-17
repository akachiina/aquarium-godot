extends RefCounted
## The planes other than the viewer's (0), drawn over a node that draws plane 0. Each plane shows its own
## pictures, sprites and objects, shifted by its offset and seen only through the mask object it holds:
## a shader on the node that draws the plane, which multiplies every fragment's alpha by the mask's at
## the same place on the screen. (clip_children is not available in the Compatibility renderer the
## project uses, and a CanvasGroup inside the crossfade's group came out white.)
## Pictures that are not drawn through a stage view (saves, backlog) leave planes out.

const Visuals := preload("res://story/story_visuals.gd")
const MASKING := """
shader_type canvas_item;
uniform sampler2D mask : filter_linear;
uniform float mask_alpha = 1.0;
uniform vec2 mask_position = vec2(0.0);
uniform vec2 mask_size = vec2(1.0);
void fragment() {
	vec2 at = (SCREEN_UV - mask_position) / mask_size;
	float inside = (at.x >= 0.0 && at.x <= 1.0 && at.y >= 0.0 && at.y <= 1.0) ? 1.0 : 0.0;
	COLOR.a *= texture(mask, at).a * mask_alpha * inside;
}
"""

var _parent: Node2D
var _visuals: Visuals
var _views := {} # plane number -> {mask, content, picture, rect}


func _init(parent: Node2D, visuals: Visuals) -> void:
	_parent = parent
	_visuals = visuals


## Shows `planes` (number -> picture) over the parent, which draws into `rect`.
func update(planes: Dictionary, rect: Rect2) -> void:
	for number: int in _views.keys():
		if not planes.has(number):
			_views[number].mask.queue_free()
			_views.erase(number)
	var numbers: Array = planes.keys()
	numbers.sort()
	for number: int in numbers:
		if not _views.has(number):
			var mask := Node2D.new()
			var content := Node2D.new()
			mask.add_child(content)
			content.draw.connect(_draw_content.bind(number))
			_parent.add_child(mask)
			_views[number] = {"mask": mask, "content": content}
		var view: Dictionary = _views[number]
		view.picture = planes[number]
		view.rect = rect
		var shift: Vector2 = view.picture.get("plane_offset", Vector2.ZERO) * rect.size / Visuals.SCREEN
		view.content.position = shift
		_set_mask(view, rect)
		view.content.queue_redraw()
	for index in numbers.size(): # higher planes over lower ones
		_parent.move_child(_views[numbers[index]].mask, -1)


func _set_mask(view: Dictionary, rect: Rect2) -> void:
	var node: Node2D = view.content
	var mask: Dictionary = _visuals.mask_of(view.picture, node)
	if mask.is_empty():
		node.material = null
		return
	if node.material == null:
		var shader := Shader.new()
		shader.code = MASKING
		node.material = ShaderMaterial.new()
		node.material.shader = shader
	var scale := rect.size / Visuals.SCREEN
	node.material.set_shader_parameter("mask", mask.texture)
	node.material.set_shader_parameter("mask_alpha", mask.alpha)
	node.material.set_shader_parameter("mask_position", (rect.position + Vector2(mask.x, mask.y) * scale) / rect.size)
	node.material.set_shader_parameter("mask_size", mask.texture.get_size() * scale / rect.size)


func _draw_content(number: int) -> void:
	var view: Dictionary = _views[number]
	_visuals.draw_picture(view.content, view.picture, view.rect)
