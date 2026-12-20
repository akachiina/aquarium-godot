extends BaseButton
## Every button of the installer, with the original menus' state language (see the Style Guide):
## - STEADY: art with a focus picture fades to it over 8 ticks and back, as the confirmation window's
##   YES / NO (grey -> pink) and CONFIG's "Restore default settings" (white -> pink) do;
## - PULSE: art without one gets the CButton pulse, an additive (192, 128, 0) x strength glow on a 64-tick
##   sine, as CONFIG's option pills and the system bar do.
## Both run on ButtonFeedback, shared with AtlasButton. A pill whose label changes with the language
## stretches its flat middle (`cap` keeps the round ends); fixed art (the language pills) keeps its size.
## Disabled: the system bar's unavailable tabs are darkened (PcSystemBar.set_enabled); the grey pills have no
## disabled picture in the original, so they fade instead of turning near black (DisabledLook).
## Focus is the only highlight: the pointer entering a button gives it focus (as on the title), keyboard
## and controller move the same focus, so there is never more than one lit button.

signal hovered

const Feedback := preload("res://presentation/button_feedback.gd")
const Theme_ := preload("res://installation/ui/port_theme.gd")

enum Look { STEADY, PULSE }
enum DisabledLook { DARKEN, FADE }

var look := Look.PULSE
var art: Texture2D:
	set(value):
		art = value
		_fit()
var focus_art: Texture2D
## The art drawn at this scale (the confirmation pill at 0.62 for the smaller actions).
var art_scale := 1.0:
	set(value):
		art_scale = value
		_fit()
var disabled_look := DisabledLook.DARKEN
## Lit whatever the focus (galleries and tests that show a state).
var force_lit := false
## Width kept at each end when the pill stretches; 0 keeps the art's own size.
var cap := 0.0:
	set(value):
		cap = value
		_fit()
var text := "":
	set(value):
		text = value
		_fit()
var text_style := "small":
	set(value):
		text_style = value
		_fit()
var language := "en":
	set(value):
		language = value
		_fit()
var padding := 40.0
## The label in each language: the button keeps the room of the widest, so changing language moves nothing.
var rivals := {}:
	set(value):
		rivals = value
		_fit()
var min_width := 0.0:
	set(value):
		min_width = value
		_fit()
## Extra room around the art that still takes the pointer or a touch (targets of at least 48 px).
var hit_margin := 0.0
## Colours of the plain look, for a clone without the original art.
var plain_fill := Color("AAAAAA")
var plain_focus := Theme_.PINK
## Overrides the PortTheme text style: {font, size, color, focus_color (optional)}, drawn at full width.
## The UI Kit sets it for pills drawn on the game's own plates (ui_bases.gd) with a measured role (ui_type.gd).
var type_role := {}:
	set(value):
		type_role = value
		_fit()

var feedback := Feedback.new()
var _glow := Control.new()
var _by_pointer := false
var _shown_strength := -1.0


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_glow.draw.connect(_draw_glow)
	_glow.visible = false
	add_child(_glow)
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	focus_entered.connect(func() -> void: if not is_hovered(): _by_pointer = false)


## Enabled buttons take focus; disabled ones are skipped by keyboard and controller and look darkened.
func set_enabled(enabled: bool) -> void:
	if enabled == not disabled:
		return
	disabled = not enabled
	focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
	if not enabled and has_focus():
		release_focus()
	if enabled:
		modulate = Color.WHITE
	else:
		modulate = Color(0.5, 0.5, 0.5) if disabled_look == DisabledLook.DARKEN else Color(1, 1, 1, 0.45)
	queue_redraw()


func lit() -> bool:
	return (has_focus() or force_lit) and not disabled


func _on_mouse_entered() -> void:
	if disabled or focus_mode == Control.FOCUS_NONE:
		return
	var was_focused := has_focus()
	_by_pointer = true
	if not was_focused:
		grab_focus()
		hovered.emit()


func _on_mouse_exited() -> void:
	if _by_pointer and has_focus() and not button_pressed:
		release_focus()
	_by_pointer = false


func _has_point(point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).grow(hit_margin).has_point(point)


func _process(delta: float) -> void:
	feedback.advance(delta, lit())
	var strength := feedback.progress / 8.0 if look == Look.STEADY else feedback.strength()
	if strength != _shown_strength:
		_shown_strength = strength
		_glow.visible = look == Look.PULSE and strength > 0.0
		_glow.modulate = Feedback.additive(strength)
		_glow.queue_redraw()
		queue_redraw()


## Shows a state at once (galleries and tests): progress 8 is fully lit.
func show_state(progress: int) -> void:
	feedback.progress = progress
	feedback.phase = 16 # the sine's crest


func _fit() -> void:
	var height: float = art.get_height() * art_scale if art != null else 76.0
	var width: float = art.get_width() * art_scale if art != null else 280.0
	if cap > 0.0 or art == null:
		width = maxf(min_width, _text_width() + padding * 2.0)
		if art != null:
			width = maxf(width, cap * art_scale * 2.0)
	custom_minimum_size = Vector2(ceilf(width), height)
	size = custom_minimum_size
	queue_redraw()


func _text_width() -> float:
	var widest := _width_of(text, language)
	for code: String in rivals:
		widest = maxf(widest, _width_of(str(rivals[code]), code))
	return widest


func _width_of(label: String, code: String) -> float:
	if label.is_empty():
		return 0.0
	var look_ := _look(code)
	var font: Font = look_.font
	return font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, look_.size).x * _factor(code)


func _look(code: String) -> Dictionary:
	return type_role if not type_role.is_empty() else Theme_.style(text_style, code)


func _factor(code: String) -> float:
	return 1.0 if not type_role.is_empty() else Theme_.width_of(text_style, code)


func _draw() -> void:
	var strength := maxf(_shown_strength, 0.0)
	var box := Rect2(Vector2.ZERO, size)
	if art == null:
		var pill := StyleBoxFlat.new()
		pill.bg_color = plain_fill.lerp(plain_focus, strength if look == Look.STEADY else 0.0)
		pill.set_corner_radius_all(int(size.y / 2.0))
		pill.draw(get_canvas_item(), box)
	else:
		_draw_art(self, art, box, Color.WHITE)
		if look == Look.STEADY and focus_art != null and strength > 0.0:
			_draw_art(self, focus_art, box, Color(1, 1, 1, strength))
	if text.is_empty():
		return
	var look_ := _look(language)
	var ink: Color = look_.color
	if look == Look.STEADY and look_.has("focus_color"):
		ink = ink.lerp(look_.focus_color, strength)
	var factor := _factor(language)
	var font: Font = look_.font
	var font_size: int = look_.size
	var extent := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var baseline := (size.y + font.get_ascent(font_size) - font.get_descent(font_size)) / 2.0
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(factor, 1.0))
	draw_string(font, Vector2((size.x - extent.x * factor) / 2.0 / factor, baseline), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink)
	draw_set_transform(Vector2.ZERO)


func _draw_glow() -> void:
	if art != null:
		_draw_art(_glow, art, Rect2(Vector2.ZERO, size), Color.WHITE)


## The art over `box`: as is when it fits, else three slices with the round ends kept.
func _draw_art(target: CanvasItem, picture: Texture2D, box: Rect2, tint: Color) -> void:
	var source := picture as AtlasTexture
	var sheet: Texture2D = source.atlas if source != null else picture
	var region: Rect2 = source.region if source != null else Rect2(Vector2.ZERO, picture.get_size())
	var k := art_scale
	if cap <= 0.0 or is_equal_approx(box.size.x, region.size.x * k):
		target.draw_texture_rect_region(sheet, Rect2(box.position, region.size * k), region, tint)
		return
	var end := minf(cap, region.size.x / 2.0) # in the art's pixels
	var h := region.size.y
	var shown := Vector2(end * k, h * k) # an end as drawn
	target.draw_texture_rect_region(sheet, Rect2(box.position, shown),
		Rect2(region.position, Vector2(end, h)), tint)
	target.draw_texture_rect_region(sheet, Rect2(box.position + Vector2(shown.x, 0), Vector2(box.size.x - shown.x * 2.0, shown.y)),
		Rect2(region.position + Vector2(end, 0), Vector2(region.size.x - end * 2.0, h)), tint)
	target.draw_texture_rect_region(sheet, Rect2(box.position + Vector2(box.size.x - shown.x, 0), shown),
		Rect2(region.position + Vector2(region.size.x - end, 0), Vector2(end, h)), tint)
