extends Node2D
## Draws the stage behind the interface. A crossfade draws the old picture and fades the new one over it
## as a single group, so overlapping layers do not show through each other. A reveal through a rule image
## covers the picture in black that clears first, and closes last, where the rule is brightest.

const Stage := preload("res://story/story_stage.gd")
const Visuals := preload("res://story/story_visuals.gd")
const PlaneView := preload("res://story/story_plane_view.gd")
# Fitted to the original's frames: with q going from 0 to 2, a pixel shows rule * min(q, 1) + max(q - 1, 0).
const WIPE := """
shader_type canvas_item;
uniform sampler2D rule;
uniform float q;
uniform bool invert;
uniform bool flip_x;
uniform bool flip_y;
uniform vec3 tone = vec3(0.0);
void fragment() {
	vec2 at = vec2(flip_x ? 1.0 - UV.x : UV.x, flip_y ? 1.0 - UV.y : UV.y);
	float level = invert ? 1.0 - texture(rule, at).r : texture(rule, at).r;
	float shown = clamp(level * min(q, 1.0) + max(q - 1.0, 0.0), 0.0, 1.0);
	COLOR = vec4(tone, 1.0 - shown);
}
"""

# A cross fade through a rule: the new picture shows where the same wipe would have cleared the cover. VERTEX
# is the pixel on the screen, so the rule is placed by the view's own rectangle on it.
const MASK := """
shader_type canvas_item;
uniform sampler2D rule;
uniform float q;
uniform bool invert;
uniform bool flip_x;
uniform bool flip_y;
uniform vec2 origin;
uniform vec2 extent;
void fragment() {
	vec2 at = (VERTEX - origin) / extent;
	at = vec2(flip_x ? 1.0 - at.x : at.x, flip_y ? 1.0 - at.y : at.y);
	float level = invert ? 1.0 - texture(rule, at).r : texture(rule, at).r;
	COLOR.a *= clamp(level * min(q, 1.0) + max(q - 1.0, 0.0), 0.0, 1.0);
}
"""

# BlurZoom: the original composes each frame from 32 passes of "grow what has accumulated, lay the scene over it
# with weight a" (FUN_006a5d30, on a buffer 64x36 larger than the screen), which is this weighted sum.
const BLUR := """
shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform float weight;
uniform float growth;
void fragment() {
	vec3 sum = vec3(0.0);
	float share = weight;
	float total = 0.0;
	float shrink = 1.0;
	for (int pass = 0; pass < 32; pass++) {
		sum += share * texture(screen, vec2(0.5) + (SCREEN_UV - vec2(0.5)) * shrink).rgb;
		total += share;
		share *= 1.0 - weight;
		shrink /= growth;
	}
	COLOR = vec4(sum / total, 1.0);
}
"""

var _stage: Stage
var _visuals: Visuals
var _old := Node2D.new()
var _group := CanvasGroup.new()
var _new := Node2D.new()
var _planes_old: PlaneView
var _planes_new: PlaneView
var _cover := ColorRect.new()
var _blur := ColorRect.new()
var _mask_material: ShaderMaterial
var _size := Visuals.SCREEN


func _init() -> void:
	show_behind_parent = true
	add_child(_old)
	add_child(_group)
	_group.add_child(_new)
	_old.draw.connect(_draw_old)
	_new.draw.connect(_draw_new)
	var shader := Shader.new()
	shader.code = WIPE
	_cover.material = ShaderMaterial.new()
	_cover.material.shader = shader
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.hide()
	add_child(_cover)
	var blur := Shader.new()
	blur.code = BLUR
	_blur.material = ShaderMaterial.new()
	_blur.material.shader = blur
	_blur.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_blur.hide()
	add_child(_blur)
	var mask := Shader.new()
	mask.code = MASK
	_mask_material = ShaderMaterial.new()
	_mask_material.shader = mask


func setup(stage: Stage, visuals: Visuals) -> void:
	_stage = stage
	_visuals = visuals
	_planes_old = PlaneView.new(_old, visuals)
	_planes_new = PlaneView.new(_new, visuals)


func refresh(size: Vector2) -> void:
	_size = size
	var transition: Variant = _stage.transition
	var wiping: bool = transition != null and transition.has("rule")
	_cover.visible = wiping
	if wiping:
		_cover.size = size
		_cover.material.set_shader_parameter("rule", _visuals.rule(transition.rule))
		_cover.material.set_shader_parameter("q", 2.0 * _stage.wipe_progress())
		_cover.material.set_shader_parameter("invert", transition.get("invert", false))
		_cover.material.set_shader_parameter("flip_x", transition.get("flip_x", false))
		_cover.material.set_shader_parameter("flip_y", transition.get("flip_y", false))
		_cover.material.set_shader_parameter("tone", Vector3.ONE if transition.get("white", false) else Vector3.ZERO)
	_old.visible = transition != null and not wiping
	_blur.visible = _stage.blur_level < 256.0 and _stage.blur_zoom > 0.0
	if _blur.visible:
		_blur.size = size
		_blur.material.set_shader_parameter("weight", _stage.blur_level / 256.0)
		_blur.material.set_shader_parameter("growth", 1.0 + 2.0 * _stage.blur_zoom / (size.x + 64.0))
	var masked: bool = transition != null and transition.has("mask")
	_group.material = _mask_material if masked else null
	if masked:
		var placed := get_global_transform_with_canvas()
		_mask_material.set_shader_parameter("rule", _visuals.rule(transition.mask))
		_mask_material.set_shader_parameter("q", 2.0 * _stage.wipe_progress())
		_mask_material.set_shader_parameter("invert", transition.get("invert", false))
		_mask_material.set_shader_parameter("flip_x", transition.get("flip_x", false))
		_mask_material.set_shader_parameter("flip_y", transition.get("flip_y", false))
		_mask_material.set_shader_parameter("origin", placed.origin)
		_mask_material.set_shader_parameter("extent", placed.basis_xform(size).abs())
	_group.self_modulate.a = 1.0 if transition == null or wiping or masked \
		else clampf(transition.elapsed / float(transition.frames), 0.0, 1.0)
	var rect := Rect2(Vector2.ZERO, size)
	if _planes_old != null:
		_planes_old.update(transition.from.get("planes", {}) if transition != null and transition.has("from") else {}, rect)
		_planes_new.update(_stage.plane_pictures(), rect)
	_old.queue_redraw()
	_new.queue_redraw()


func _draw_old() -> void:
	if _stage != null and _stage.transition != null and _stage.transition.has("from"):
		_visuals.draw_picture(_old, _stage.transition.from, Rect2(Vector2.ZERO, _size))


func _draw_new() -> void:
	if _stage != null:
		_visuals.draw_picture(_new, _stage.picture(), Rect2(Vector2.ZERO, _size))
