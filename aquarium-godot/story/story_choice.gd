extends Control
## The original's menu: one box per option over the picture, the one under the pointer pulsing. Sizes,
## places and the pulse were measured on its first two menus.

signal entered
signal mod_options_changed(view: Dictionary)

const ModSurfaces := preload("res://mods/mod_surfaces.gd")
const MOD_CHOICES := "story/choices"
const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const SCREEN := Vector2(1920, 1080)
const HEIGHT := 64.0
const PITCH := 100.0
const CENTRE := Vector2(960, 499)
const CAP := 30.0
const TEXT_INSET := 11.0
const MARGINS := 24.0 # box width beyond its longest text
const FULL_ADVANCE := 39.0
const TEXT_SIZE := 48
const BASELINE := 51.0
const INK := Color.BLACK
const SEEN_INK := Color8(128, 128, 128)
const PULSE_SECONDS := 0.614
const PULSE_PEAK := Color8(222, 74, 0) # added to the box art, not to the text
const BASE := Color8(246, 147, 179) # the box art's one colour

var _atlas := Pages.new()
var _font: Font
var _texts: Array = []
var _seen: Array = []
var _minimum_width := 0.0
var _touch_index := -1
var _touch_option := -1
var _hovered := -1
var _clock := 0.0
var _entrance_span := 0
var _entrance_ticks := -1.0
var _light := Node2D.new()
var _words := Node2D.new()
var _mod_view: Control
var _mod_minimum_width := 0.0
var _mod_update_queued := false


func _init() -> void:
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_light.material = add
	add_child(_light)
	add_child(_words)
	_light.draw.connect(_draw_light)
	_words.draw.connect(_draw_words)


func setup(root: String, font: Font) -> bool:
	_font = font
	var texture := Assets.ui_image("system/advselectbase")
	if texture == null or not _atlas.open(root.path_join("system/selectmenu.spm")):
		return false
	_atlas.set_texture("advselectbase.png", texture)
	return true


func configure_mod_view(surfaces: ModSurfaces) -> void:
	_mod_minimum_width = surfaces.property_value(MOD_CHOICES, "minimum_width")
	_mod_view = surfaces.make_passive_replacement(MOD_CHOICES, {"view_changed": mod_options_changed,
		"data": {"logical_size": SCREEN, "pulse_period": PULSE_SECONDS}})
	if _mod_view != null:
		_light.hide()
		_words.hide()
		add_child(_mod_view)
		_mod_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		resized.connect(_queue_mod_options)
		visibility_changed.connect(_queue_mod_options)


func _queue_mod_options() -> void:
	if not _mod_update_queued and mod_options_changed.has_connections():
		_mod_update_queued = true
		_publish_mod_options.call_deferred()


func _publish_mod_options() -> void:
	_mod_update_queued = false
	if not is_inside_tree():
		return
	var options := []
	if is_visible_in_tree():
		var boxes := layout(_texts, _minimum_width)
		for index in boxes.size():
			options.append({"index": index, "rect": boxes[index], "text": str(_texts[index]),
				"seen": index < _seen.size() and _seen[index], "alpha": entrance_alpha(index)})
	mod_options_changed.emit({"options": options, "focused": _hovered if not options.is_empty() else -1,
		"entering": is_entering(), "scale": size / SCREEN, "pulse_phase": _clock / PULSE_SECONDS})


## `seen` marks the options the player has taken before, which are drawn grey.
func ask(texts: Array, seen: Array, minimum_width := 0.0, entrance_speed := -1) -> void:
	_entrance_span = 32 - clampi(entrance_speed, 0, 32)
	_entrance_ticks = 0.0 if entrance_speed >= 0 and not texts.is_empty() else -1.0
	cancel_contact()
	_minimum_width = maxf(minimum_width, _mod_minimum_width)
	_texts = texts
	_seen = seen
	_hovered = -1
	_redraw_options()


func _redraw_options() -> void:
	if _mod_view != null:
		_queue_mod_options()
		return
	queue_redraw()
	_light.queue_redraw()
	_words.queue_redraw()


## The pointer moved to this point of the screen.
func point_at(point: Vector2) -> void:
	light(option_at(point))


## Direct touch has no hover before contact. Preview a held box; only its owning
## finger may confirm it, by releasing on that same box.
func contact(event: InputEvent, point: Vector2, confirm: Callable) -> bool:
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return false
	if _touch_index < 0:
		if not event is InputEventScreenTouch or not event.pressed or event.canceled:
			return false
		_touch_option = option_at(point)
		if _touch_option < 0:
			return false
		_touch_index = event.index
	if event.index != _touch_index:
		return true
	var target := option_at(point)
	if event is InputEventScreenTouch and (event.canceled or not event.pressed):
		var selected := target if target == _touch_option and not event.canceled else -1
		cancel_contact()
		if selected >= 0:
			confirm.call(selected)
	else:
		light(target if target == _touch_option else -1)
	return true


func owns_contact() -> bool:
	return _touch_index >= 0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT \
			or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		cancel_contact()


func cancel_contact(finger := -1) -> void:
	if owns_contact() and (finger == -1 or finger == _touch_index):
		_touch_index = -1
		_touch_option = -1
		light(-1)


## Which option pulses; -1 for none.
func light(option: int) -> void:
	var changed := _hovered != option
	_hovered = option
	if _mod_view == null:
		_light.queue_redraw()
	elif changed:
		_queue_mod_options()


func lit() -> int:
	return _hovered


## What the pulse adds to a box, so many seconds into it.
static func glow(seconds: float) -> Color:
	var strength := (1.0 - cos(TAU * seconds / PULSE_SECONDS)) / 2.0
	return Color(PULSE_PEAK.r * strength, PULSE_PEAK.g * strength, 0.0)


func is_entering() -> bool:
	return _entrance_ticks >= 0.0


## Native CSelectMenu item delay and linear appearance, in nominal 60 Hz ticks.
static func _entrance_delay(index: int, span: int) -> int:
	return maxi(1, floori(index * span / 8.0))


func entrance_alpha(index: int) -> float:
	if not is_entering():
		return 1.0
	return clampf((floorf(_entrance_ticks) - _entrance_delay(index, _entrance_span)) \
		/ maxi(1, _entrance_span), 0.0, 1.0)


func _process(delta: float) -> void:
	if is_entering():
		var previous_tick := floori(_entrance_ticks)
		_entrance_ticks += delta * 60.0
		if _entrance_ticks >= _entrance_delay(_texts.size() - 1, _entrance_span) + maxi(1, _entrance_span):
			_entrance_ticks = -1.0
			_clock = 0.0
			entered.emit()
		if _mod_view == null or floori(_entrance_ticks) != previous_tick:
			_redraw_options()
	_clock = fmod(_clock + delta, PULSE_SECONDS)
	if _mod_view == null and _hovered >= 0 and visible:
		_light.queue_redraw()


## Where the boxes of these options go, in the original's 1920x1080 screen.
static func layout(texts: Array, minimum_width := 0.0) -> Array:
	var width := 0.0
	for text: String in texts:
		width = maxf(width, _width(text))
	width = maxf(minimum_width, width + MARGINS)
	var boxes: Array = []
	var top := CENTRE.y - (PITCH * texts.size() - (PITCH - HEIGHT)) / 2.0
	for index in texts.size():
		boxes.append(Rect2(floorf(CENTRE.x - width / 2.0), top + PITCH * index, width, HEIGHT))
	return boxes


## The option under a point of the screen, or -1.
func option_at(point: Vector2) -> int:
	var boxes := layout(_texts, _minimum_width)
	for index in boxes.size():
		if boxes[index].has_point(point):
			return index
	return -1


static func _advance_of(character: String) -> float:
	return FULL_ADVANCE / (2.0 if character.unicode_at(0) < 128 else 1.0)


static func _width(text: String) -> float:
	var width := 0.0
	for character in text:
		width += _advance_of(character)
	return width


func _draw() -> void:
	if _font == null or _mod_view != null:
		return
	draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	var boxes := layout(_texts, _minimum_width)
	for index in boxes.size():
		_draw_box(self, boxes[index], Color(Color.WHITE, entrance_alpha(index)))


func _draw_light() -> void:
	var boxes := layout(_texts, _minimum_width)
	if is_entering() or _hovered < 0 or _hovered >= boxes.size():
		return
	_light.draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	var added := glow(_clock)
	_draw_box(_light, boxes[_hovered], Color(added.r / BASE.r, added.g / BASE.g, 0.0))


func _draw_words() -> void:
	if _font == null:
		return
	var boxes := layout(_texts, _minimum_width)
	var stretch := Vector2(FULL_ADVANCE / TEXT_SIZE, 1.0)
	_words.draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN * stretch)
	for index in boxes.size():
		var box: Rect2 = boxes[index]
		var x := box.position.x + TEXT_INSET
		var alpha := entrance_alpha(index)
		var ink := Color(SEEN_INK if index < _seen.size() and _seen[index] else INK, alpha)
		for character: String in _texts[index]:
			var at := Vector2(x, box.position.y + BASELINE) / stretch
			_words.draw_char_outline(_font, at, character, TEXT_SIZE, 6, Color(Color.WHITE, alpha))
			_words.draw_char(_font, at, character, TEXT_SIZE, ink)
			x += _advance_of(character)


## The box art is a left end, a middle that stretches, and a right end.
func _draw_box(canvas: CanvasItem, box: Rect2, tint: Color) -> void:
	var parts := [Rect2(box.position, Vector2(CAP, HEIGHT)),
		Rect2(box.position + Vector2(CAP, 0), Vector2(box.size.x - CAP * 2.0, HEIGHT)),
		Rect2(Vector2(box.end.x - CAP, box.position.y), Vector2(CAP, HEIGHT))]
	for sequence in parts.size():
		var part := _atlas.region_texture(_atlas.first_page(sequence))
		if part != null:
			canvas.draw_texture_rect_region(part.atlas, parts[sequence], part.region, tint)
