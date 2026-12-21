extends Node2D
## Draws the stage behind the interface. A crossfade draws the old picture and fades the new one over it
## as a single group, so overlapping layers do not show through each other. A reveal through a rule image
## covers the picture in black that clears first, and closes last, where the rule is brightest.

const Stage := preload("res://story/story_stage.gd")
const Visuals := preload("res://story/story_visuals.gd")
const PlaneView := preload("res://story/story_plane_view.gd")
const BlurZoom := preload("res://story/story_blur_zoom.gd")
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

# A rule crossfade keeps the CanvasGroup's composed picture and masks its alpha.
# VERTEX is the pixel on the screen, so the rule is placed by the view's own rectangle on it.
const MASK := """
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform sampler2D rule;
uniform float q;
uniform bool invert;
uniform bool flip_x;
uniform bool flip_y;
uniform vec2 origin;
uniform vec2 extent;
void fragment() {
	vec4 picture = textureLod(screen_texture, SCREEN_UV, 0.0);
	if (picture.a > 0.0001) {
		picture.rgb /= picture.a;
	}
	COLOR *= picture;
	vec2 at = (VERTEX - origin) / extent;
	at = vec2(flip_x ? 1.0 - at.x : at.x, flip_y ? 1.0 - at.y : at.y);
	float level = invert ? 1.0 - texture(rule, at).r : texture(rule, at).r;
	COLOR.a *= clamp(level * min(q, 1.0) + max(q - 1.0, 0.0), 0.0, 1.0);
}
"""

# MosaicFlashIn: make a small copy of the composed stage, tint it white, then hold the sample for each cell.
# The screen texture already contains premultiplied RGB. Replacing those pixels preserves the sampled alpha.
const MOSAIC := """
shader_type canvas_item;
render_mode blend_disabled;
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec2 extent;
uniform vec2 cells;
uniform float white;
varying vec2 x_span;
varying vec2 y_span;
void vertex() {
	mat4 canvas_transform = CANVAS_MATRIX * MODEL_MATRIX;
	x_span = (canvas_transform * vec4(extent.x, 0.0, 0.0, 0.0)).xy;
	y_span = (canvas_transform * vec4(0.0, extent.y, 0.0, 0.0)).xy;
}
void fragment() {
	vec2 centre = (min(floor(UV * cells), cells - 1.0) + 0.5) / cells;
	vec2 delta = centre - UV;
	vec2 at = SCREEN_UV + (x_span * delta.x + y_span * delta.y) * SCREEN_PIXEL_SIZE;
	ivec2 dimensions = textureSize(screen, 0);
	ivec2 texel = clamp(ivec2(floor(at * vec2(dimensions))), ivec2(0), dimensions - 1);
	vec4 picture = texelFetch(screen, texel, 0);
	COLOR = vec4(mix(picture.rgb, vec3(picture.a), white), picture.a);
}
"""

var _last_transition: Variant = null
var _stage: Stage
var _visuals: Visuals
var _picture := Node2D.new()
var _old := Node2D.new()
var _group := CanvasGroup.new()
var _grouped := true
var _new := Node2D.new()
var _planes_old: PlaneView
var _planes_new: PlaneView
var _cover := ColorRect.new()
var _blur: BlurZoom
var _mosaic_capture := BackBufferCopy.new()
var _mosaic := ColorRect.new()
var _mask_material: ShaderMaterial
var _size := Visuals.SCREEN
var reduce_motion := false
var reduce_flashes := false


func _init() -> void:
	show_behind_parent = true
	add_child(_picture)
	_picture.add_child(_old)
	_picture.add_child(_group)
	_group.add_child(_new)
	_old.draw.connect(_draw_old)
	_new.draw.connect(_draw_new)
	var shader := Shader.new()
	shader.code = WIPE
	_cover.material = ShaderMaterial.new()
	_cover.material.shader = shader
	_cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.hide()
	_picture.add_child(_cover)
	# Copy after the other stage effects, so their implicit screen copies are not used by the mosaic.
	_mosaic_capture.copy_mode = BackBufferCopy.COPY_MODE_DISABLED
	add_child(_mosaic_capture)
	var mosaic := Shader.new()
	mosaic.code = MOSAIC
	_mosaic.material = ShaderMaterial.new()
	_mosaic.material.shader = mosaic
	_mosaic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mosaic.hide()
	add_child(_mosaic)
	var mask := Shader.new()
	mask.code = MASK
	_mask_material = ShaderMaterial.new()
	_mask_material.shader = mask


func setup(stage: Stage, visuals: Visuals) -> void:
	_stage = stage
	_stage.restored.connect(_reset_blur)
	_visuals = visuals
	_planes_old = PlaneView.new(_old, visuals)
	_planes_new = PlaneView.new(_new, visuals)


func _exit_tree() -> void:
	if _visuals != null:
		# The warmed SAVE/LOAD menu can still use this renderer after the stage is gone.
		_visuals.let_go(_old)
		_visuals.let_go(_new)


func refresh(size: Vector2) -> void:
	_size = size
	var transition: Variant = _stage.transition
	if not is_same(transition, _last_transition):
		_last_transition = transition
		_visuals.let_go(_old)
		if transition != null and transition.has("from"):
			_visuals.capture_movie_frames(_new, _old, transition.from.layers)
	var wiping: bool = transition != null and transition.has("rule")
	_cover.visible = wiping
	if wiping:
		_cover.size = size
		_cover.material.set_shader_parameter("rule", _visuals.rule(transition.rule))
		_cover.material.set_shader_parameter("q", 2.0 * _stage.wipe_progress())
		_cover.material.set_shader_parameter("invert", transition.get("invert", false))
		_cover.material.set_shader_parameter("flip_x", transition.get("flip_x", false))
		_cover.material.set_shader_parameter("flip_y", transition.get("flip_y", false))
		_cover.material.set_shader_parameter("tone", Vector3.ONE * (0.3 if reduce_flashes else 1.0) if transition.get("white", false) else Vector3.ZERO)
	_old.visible = transition != null and not wiping
	_refresh_blur(size)
	_refresh_mosaic(size)
	var masked: bool = transition != null and transition.has("mask")
	# On the normal opaque stage, drawing straight to the target avoids a full-screen copy.
	# Crossfades, postprocessing and transparent targets retain the original alpha composition.
	var target := _picture.get_viewport()
	var grouped := transition != null or _blur != null or _mosaic.visible or target == null or target.transparent_bg
	if grouped != _grouped:
		_grouped = grouped
		# Keep the tree intact: reparenting a live plane would restart its movie/viewport.
		RenderingServer.canvas_item_set_canvas_group_mode(_group.get_canvas_item(),
			RenderingServer.CANVAS_GROUP_MODE_TRANSPARENT if grouped else RenderingServer.CANVAS_GROUP_MODE_DISABLED,
			_group.clear_margin, true, _group.fit_margin, _group.use_mipmaps)
	_group.material = _mask_material if masked else null
	if masked:
		var placed := _picture.get_global_transform_with_canvas()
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


func _refresh_blur(size: Vector2) -> void:
	if _stage.blur_level < 256.0 and size.x > 0.0 and size.y > 0.0:
		if _blur == null:
			_blur = BlurZoom.new()
			add_child(_blur)
			move_child(_blur, _mosaic_capture.get_index())
			_blur.take_picture(_picture)
		_blur.configure(size, _stage.blur_level, _stage.blur_zoom)
	elif _blur != null:
		_picture.reparent(self, false)
		move_child(_picture, 0)
		remove_child(_blur)
		_blur.queue_free()
		_blur = null


func _reset_blur() -> void:
	if _blur != null:
		_blur.reset_history()


func _refresh_mosaic(size: Vector2) -> void:
	var level := float(_stage.mosaic_level)
	var active := level > 0.0 and size.x > 0.0 and size.y > 0.0
	_mosaic.visible = active
	_mosaic_capture.copy_mode = BackBufferCopy.COPY_MODE_RECT if active else BackBufferCopy.COPY_MODE_DISABLED
	if not active:
		return
	_mosaic_capture.rect = Rect2(Vector2.ZERO, size)
	_mosaic.size = size
	_mosaic.material.set_shader_parameter("extent", size)
	_mosaic.material.set_shader_parameter("cells", (size / (1.0 + level / 4.0)).floor().max(Vector2.ONE))
	_mosaic.material.set_shader_parameter("white", minf(1.0, level / 255.0) * (0.24 if reduce_flashes else 1.0))


func _draw_old() -> void:
	if _stage != null and _stage.transition != null and _stage.transition.has("from"):
		_visuals.draw_picture(_old, paint_state(_stage.transition.from, reduce_motion, reduce_flashes), Rect2(Vector2.ZERO, _size))


func _draw_new() -> void:
	if _stage != null:
		_visuals.draw_picture(_new, paint_state(_stage.picture(), reduce_motion, reduce_flashes), Rect2(Vector2.ZERO, _size))


## Scope these changes to the live view, never the runner's state, save or clock.
static func paint_state(picture: Dictionary, motion: bool, flashes: bool) -> Dictionary:
	var cut_motion: bool = motion and picture.get("offsets", {}).has(Stage.SCREEN_TARGET)
	var cut_flash: bool = flashes and float(picture.get("flash", 0.0)) > 0.24
	if not cut_motion and not cut_flash:
		return picture
	var shown := picture.duplicate()
	if cut_motion:
		var offsets: Dictionary = picture.offsets.duplicate()
		offsets.erase(Stage.SCREEN_TARGET)
		shown["offsets"] = offsets
	if cut_flash:
		shown["flash"] = 0.24
	return shown
