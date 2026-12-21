extends Control
## Edge UI uses the PC's 1920×1080 button tables and SPM artwork.

signal control_pressed(sequence: int)
signal slot_requested(slot: int, save: bool)
signal slot_lock_requested(slot: int)
signal slot_failed(key: String, slot: int)
signal speed_closed

const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Table := preload("res://config/button_table.gd")
const Settings := preload("res://config/settings.gd")
const SavePanelArt := preload("res://presentation/save_panel_art.gd")
const NewBadge := preload("res://presentation/new_save_badge.gd")
const Saves := preload("res://story/story_saves.gd")
const SaveCards := preload("res://story/story_save_cards.gd")
const Feedback := preload("res://presentation/button_feedback.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const QuickConfig := preload("res://presentation/quick_config_art.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const TouchLayout := preload("res://story/touch_panel_layout.gd")
enum PanelButton { NONE, CONTROL, SAVE, QUICK, SAVE_PIN, SPEED, SURFACE }
const SCREEN := Vector2(1920, 1080)
const CONTROL_ROWS := [4, 5, 7, 8, 9, 10, 11, 12, 13, 14, 17, 18]
const CONTROL_Y := 1043.0
const CONTROL_EDGE := 1028.0
const QUICK_AREA := QuickConfig.AREA
const QUICK_KEYS := QuickConfig.KEYS
const QUICK_VALUES := QuickConfig.OPTIONS
const QUICK_DEFAULTS := QuickConfig.DEFAULTS
const SAVE_X := 1875.0
# Uniform artwork scales, anchored at the original screen edges. The 12-slot
# column has a fixed row pitch, so its tiles have less room to grow.
const TOUCH_BAR_SCALE := 1.22
const TOUCH_QUICK_SCALE := 1.18
const TOUCH_SAVE_SCALE := 1.12
# A 144-unit band projects to 48 dp when the 1080-high frame uses 360 dp.
# Corners remain disjoint: Save takes the right edge; Quick Config the lower left.
const HOLD_EDGE_BAND := 144.0
const SAVE_ROWS := 12
const SAVE_PAGES := Saves.TOTAL_SLOTS / SAVE_ROWS
# Each native mode owns its pin and may still be leaving while the other enters.
class SpeedBar:
	var x := 1249
	var pinned := true
	var wanted := false
	var y := 1080
	var alpha := 0 # 0..256
	var _from_y := 1080
	var _from_alpha := 0
	var _elapsed := 0.0
	var _ticks := 0

	func advance(show_bar: bool, delta: float, duration: int) -> bool:
		if wanted != show_bar:
			wanted = show_bar
			_from_y = y
			_from_alpha = alpha
			_elapsed = 0.0
			_ticks = duration
		if _elapsed >= _ticks:
			return false
		_elapsed = minf(_ticks, _elapsed + delta * 60.0)
		var k := floori(_elapsed + 0.00001)
		y = _from_y + int(((1044 if wanted else 1080) - _from_y) * BarMotion.travel(k, _ticks))
		alpha = _from_alpha + ((256 if wanted else 0) - _from_alpha) * k / _ticks
		return true

# Each newly hovered slot owns its opening; the previous slot finishes its own exit.
class SlotPreview:
	var slot: int
	var duration: int
	var age := 0.0
	var closing := false

	func _init(id: int, ticks: int) -> void:
		slot = id
		duration = ticks

	func opacity() -> float:
		return floorf(256 * BarMotion.travel(floorf(age + 0.000001), duration)) / 256.0

var _previews: Array[SlotPreview] = []
var _preview_target := -1
var _rows: Array
var _settings: Settings
var _font: Font
var _control: Pages
var _quick: QuickConfig
var _slider: Pages
var _speed: Pages
var _save: Pages
var _pointer := Vector2(-1, -1)
var _touch_roomy := false
var _touch_large := false
var _touch_hold := false
var _preview_slider := -1
var _touch_layout_contact := -1
var _touch_layout_start := Vector2.ZERO
var _touch_layout_target := Vector2i.ZERO
var _control_progress := 0.0
var _control_locked := false
var _control_focus := -1
var _prevent_hover := false
var _quick_progress := 0.0
var _quick_focus := -1
var _save_progress := 0.0
var _save_focus := -1
var _save_touch := -1
var _save_touch_item := -1 # -1 = closed rail, -2 = read-only preview
var _save_touch_preview := -1
var _save_touch_origin := Vector2.ZERO
var _save_touch_scrub := false
var _save_touch_contested := false
var _touch_pins_hidden := false
var _touch_rail := PanelButton.NONE # keep the tapped edge open for a second tap, without inventing focus
var _save_page := 0
var _save_locked := false
var _drag_contact := -1 # -1 = mouse, otherwise the owning touch index
var _slider_drag := -1
var _speed_key := ""
var _speed_drag := false
var _speed_bars := {"auto_speed": SpeedBar.new(), "skip_speed": SpeedBar.new()}
var _help := PcHelp.new()
var _glow := Control.new()
var _button := Vector2i.ZERO
var _glow_button := Vector2i.ZERO
var _glow_feedback := Feedback.new()
var _motion_ticks := 8
var new_icon: Pages
var _badge: NewBadge
var _badge_slot := 0
var _badge_fraction := 0.0
var _badge_layer := Control.new()
var save_cards: SaveCards


func setup(root: String, language: String, settings: Settings, font: Font) -> bool:
	var table := Table.new().load_table(Localized.table(root, language, "button.dat"))
	if not table.ok or table.rows.size() <= 89:
		return false
	var system := Table.new().load_table(root.path_join("config/system.dat"))
	if system.ok and not system.rows.is_empty() and system.rows[0].size() > 462:
		for key: String in _speed_bars:
			var field := 461 if key == "skip_speed" else 458
			_speed_bars[key].x = int(system.rows[0][field])
			_speed_bars[key].pinned = settings.speed_bar_pins.get(key, bool(system.rows[0][field + 1]))
	_settings = settings
	_font = font
	_rows = table.rows
	_control = load_atlas(root, "controlbar", language)
	var quick_art := load_atlas(root, "quickconfigbar", language)
	_slider = load_atlas(root, "slider", language)
	if quick_art == null or _slider == null:
		return false
	_quick = QuickConfig.new(_rows, quick_art, _slider)
	_speed = load_atlas(root, "speedcontrolbar", language)
	_save = load_atlas(root, "save", language)
	_help.setup(root, font, settings)
	queue_redraw()
	return _control != null and _quick != null and _slider != null and _save != null and _speed != null


func _ready() -> void:
	_glow.mouse_filter = MOUSE_FILTER_IGNORE
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_badge_layer.mouse_filter = MOUSE_FILTER_IGNORE
	_badge_layer.draw.connect(_draw_new_badge)
	add_child(_badge_layer)
	_help.name = "Help"
	add_child(_help)


static func load_atlas(root: String, name: String, language: String) -> Pages:
	var atlas := Pages.new()
	if not atlas.open(root.path_join("system/%s.spm" % name)):
		return null
	for entry: String in atlas.image_names():
		var texture := Assets.ui_image(Localized.image(root, language, entry))
		if texture == null:
			return null
		atlas.set_texture(entry, texture)
	return atlas


## The pictures load_atlas takes.
static func atlas_pictures(root: String, name: String, language: String) -> Array:
	var atlas := Pages.new()
	if not atlas.open(root.path_join("system/%s.spm" % name)):
		return []
	return atlas.image_names().map(func(entry: String) -> String: return Localized.image(root, language, entry))


func set_obscured(obscured: bool) -> void:
	set_process(not obscured)
	if obscured:
		release_pointer()
		_save_focus = -1
		_preview_target = -1
		_previews.clear()
		queue_redraw()
		_help.hide()


## The operating system or an overlay can take the release event; abandon only contact-owned state.
func release_pointer() -> void:
	_touch_pins_hidden = false
	_save_touch = -1
	_save_touch_item = -1
	_save_touch_preview = -1
	_touch_layout_contact = -1
	_touch_layout_target = Vector2i.ZERO
	_preview_slider = -1
	queue_redraw()
	_pointer = Vector2(-1, -1)
	_touch_rail = PanelButton.NONE
	_slider_drag = -1
	_speed_drag = false


## The same assets, open/close animations, and layout are used with either input method.
func set_touch_layout(policy: Dictionary) -> void:
	var roomy: bool = policy.get("touch_targets", "native") == "roomy"
	var large: bool = policy.get("panel_size") == "large"
	var hold: bool = policy.get("panel_reveal") == "hold"
	if _touch_roomy == roomy and _touch_large == large and _touch_hold == hold:
		return
	release_pointer()
	_preview_target = -1
	_previews.clear()
	_touch_roomy = roomy
	_touch_large = large
	_touch_hold = hold
	queue_redraw()
	_badge_layer.queue_redraw()


func adapted_touch() -> bool:
	return _touch_roomy or _touch_large or _touch_hold


func shorter_flicks() -> bool:
	return _touch_roomy


func _touch_scale_at(anchor: Vector2, amount := TOUCH_BAR_SCALE) -> Transform2D:
	var factor := amount if _touch_large else 1.0
	return Transform2D(Vector2(factor, 0), Vector2(0, factor), anchor * (1.0 - factor))


func _quick_transform() -> Transform2D:
	return _touch_scale_at(Vector2(0, SCREEN.y), TOUCH_QUICK_SCALE)


func _control_transform() -> Transform2D:
	return _touch_scale_at(SCREEN)


func _speed_transform(bar: SpeedBar) -> Transform2D:
	return _touch_scale_at(Vector2(bar.x + 440, SCREEN.y))


func _save_transform(y: float, amount := TOUCH_SAVE_SCALE) -> Transform2D:
	return _touch_scale_at(Vector2(SCREEN.x, y), amount)


func _use_transform(canvas: CanvasItem, art: Transform2D) -> void:
	canvas.draw_set_transform_matrix(Transform2D(0.0, size / SCREEN, 0.0, Vector2.ZERO) * art)


func _save_hit_rect(index: int) -> Rect2:
	if index == 0:
		return _save_transform(30, TOUCH_BAR_SCALE) * Rect2(_save_nav(0), Vector2(35, 40))
	if index == SAVE_ROWS + 1:
		return _save_transform(1003, TOUCH_BAR_SCALE) * Rect2(_save_nav(1), Vector2(35, 40))
	if index == SAVE_ROWS + 2:
		return _save_transform(SCREEN.y, TOUCH_BAR_SCALE) * Rect2(_save_nav(2), Vector2(35, 40))
	var point := _save_mark(index - 1)
	return _save_transform(point.y + 34) * Rect2(point, Vector2(39, 68))


func _quick_hit_rect(index: int) -> Rect2:
	return _quick_transform() * _quick.bounds(index, _quick_origin())


func _slider_value(index: int, x: float) -> int:
	var local_x := (_quick_transform().affine_inverse() * Vector2(x, 0)).x
	var row: Array = _rows[80 + index]
	return clampi(roundi(100.0 * (local_x - _quick_origin().x - float(row[0])) / float(row[2])), 0, 100)


func _speed_value(x: float) -> int:
	var bar: SpeedBar = _speed_bars[_speed_key]
	var local_x := (_speed_transform(bar).affine_inverse() * Vector2(x, 0)).x
	return clampi(roundi(100.0 * (local_x - float(bar.x) - 80.0) / 173.0), 0, 100)


func _open_on_touch(rail: int) -> bool:
	return _touch_rail == rail or (_touch_rail == PanelButton.NONE and not _touch_pins_hidden and \
			((rail == PanelButton.CONTROL and _control_locked) or (rail == PanelButton.SAVE and _save_locked)))


func _touch_edge(point: Vector2) -> int:
	var band := HOLD_EDGE_BAND if _touch_hold else 96.0
	if _save_enabled() and point.x >= SCREEN.x - band:
		return PanelButton.SAVE
	if _quick_enabled() and point.y >= (QUICK_AREA.position.y - 30.0 if _touch_hold else QUICK_AREA.position.y) \
			and point.x < (band if _touch_hold else 86.0):
		return PanelButton.QUICK
	if point.x >= 817.0 and point.y >= (SCREEN.y - band if _touch_hold else 972.0):
		return PanelButton.CONTROL
	return PanelButton.NONE


func _point_at(point: Vector2, touch: bool) -> void:
	if not touch:
		_save_touch_preview = -1
		_save_touch = -1
	_pointer = point
	_control_focus = -1
	_quick_focus = -1
	_save_focus = -1
	if not touch:
		_touch_rail = PanelButton.NONE
	elif _touch_rail == PanelButton.CONTROL and not _on_control_edge(point):
		_touch_rail = PanelButton.NONE
	elif _touch_rail == PanelButton.QUICK and not QUICK_AREA.has_point(point):
		_touch_rail = PanelButton.NONE
	elif _touch_rail == PanelButton.SAVE and point.x < SAVE_X:
		_touch_rail = PanelButton.NONE


func _on_control_edge(point: Vector2) -> bool:
	return point.x >= 817.0 and point.x < (SAVE_X if _save_enabled() else SCREEN.x) \
		and point.y >= CONTROL_EDGE and point.y < SCREEN.y


func _process(delta: float) -> void:
	_motion_ticks = BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	var duration := _motion_ticks / 60.0
	var step := minf(delta, duration / 4.0) / duration
	var hovered := not adapted_touch() and _on_control_edge(_pointer)
	if not hovered:
		_prevent_hover = false
	var target := 1.0 if ((_control_locked and not _touch_pins_hidden) or _control_focus >= 0 or ((hovered or _touch_rail == PanelButton.CONTROL) and not _prevent_hover)) \
		else 0.0
	if not _speed_key.is_empty() or (adapted_touch() \
			and _touch_rail not in [PanelButton.NONE, PanelButton.CONTROL]):
		target = 0.0
	var control_next := move_toward(_control_progress, target, step)
	var quick_hover := not adapted_touch() and QUICK_AREA.has_point(_pointer) and (_quick_progress > 0 or _pointer.x < 18)
	var quick_open := _quick_enabled() and (quick_hover or _quick_focus >= 0 or _slider_drag >= 0 or _touch_rail == PanelButton.QUICK)
	var quick_next := move_toward(_quick_progress, float(quick_open), step)
	var save_hover := not adapted_touch() and _pointer.x < SCREEN.x and _pointer.x >= SAVE_X
	var save_open := _save_enabled() and (save_hover or _save_focus >= 0 or _touch_rail == PanelButton.SAVE \
		or (_save_locked and not _touch_pins_hidden and (not adapted_touch() or _touch_rail == PanelButton.NONE)))
	var save_next := move_toward(_save_progress, float(save_open), step)
	if control_next != _control_progress or quick_next != _quick_progress or save_next != _save_progress:
		_control_progress = control_next
		_quick_progress = quick_next
		_save_progress = save_next
		queue_redraw()
	for key: String in _speed_bars:
		var bar: SpeedBar = _speed_bars[key]
		var over_edge := Rect2(bar.x, 1044, SCREEN.x - bar.x, 36).has_point(_pointer)
		var show_bar := key == _speed_key and ((bar.pinned and not _touch_pins_hidden) or _speed_drag or over_edge \
			or (adapted_touch() and _touch_rail == PanelButton.SPEED))
		if bar.advance(show_bar, delta, _motion_ticks):
			queue_redraw()
	_update_preview(delta)
	_update_badge(delta)
	_update_feedback(delta)


## Resolve the actual native edge, only if its panel has not already opened.
func closed_touch_rail(point: Vector2) -> int:
	if not visible or _slider_drag >= 0 or _speed_drag or not Rect2(Vector2.ZERO, SCREEN).has_point(point):
		return PanelButton.NONE
	if not adapted_touch():
		if _save_enabled() and point.x >= SAVE_X and _save_progress < 0.8 and _touch_rail != PanelButton.SAVE:
			return PanelButton.SAVE
		if _quick_enabled() and point.x < 18 and QUICK_AREA.has_point(point) and _quick_progress < 0.8 \
				and _touch_rail != PanelButton.QUICK:
			return PanelButton.QUICK
		if _on_control_edge(point) and _control_progress < 0.8 and _speed_key.is_empty() \
				and _touch_rail != PanelButton.CONTROL:
			return PanelButton.CONTROL
		return PanelButton.NONE
	# A visible/opening/closing touch panel owns outside contacts, even over
	# another launch band. Dismissing and opening are separate gestures.
	if touch_panel_owns_input():
		return PanelButton.NONE
	match _touch_edge(point):
		PanelButton.SAVE:
			if _save_enabled() and _save_progress < 0.8 and not _open_on_touch(PanelButton.SAVE):
				return PanelButton.SAVE
		PanelButton.QUICK:
			if _quick_enabled() and _quick_progress < 0.8 and not _open_on_touch(PanelButton.QUICK):
				return PanelButton.QUICK
		PanelButton.CONTROL:
			if not _speed_key.is_empty():
				var speed: SpeedBar = _speed_bars[_speed_key]
				if (not speed.pinned or _touch_pins_hidden) and speed.alpha == 0 and _touch_rail != PanelButton.SPEED:
					return PanelButton.SPEED
			elif _control_progress < 0.8 and not _open_on_touch(PanelButton.CONTROL):
				return PanelButton.CONTROL
	return PanelButton.NONE


func reveal_touch_rail(rail: int, point: Vector2) -> void:
	if adapted_touch():
		_pointer = Vector2(-1, -1)
		_control_focus = -1
		_quick_focus = -1
		_save_focus = -1
	else:
		_point_at(point, true)
	_touch_rail = rail
	queue_redraw()


func _adaptive_target(point: Vector2) -> Vector2i:
	if not Rect2(Vector2.ZERO, SCREEN).has_point(point):
		return Vector2i.ZERO
	var halo := Vector2(40, 32) if _touch_roomy else Vector2.ZERO
	var speed: SpeedBar = _speed_bars.get(_speed_key)
	var rects: Array[Rect2] = []
	if speed != null and speed.alpha > 0 and (not _touch_pins_hidden or _touch_rail == PanelButton.SPEED):
		var pos := Vector2(speed.x, speed.y)
		rects.assign([Rect2(pos + Vector2(68, 0), Vector2(199, 36)),
			Rect2(pos + Vector2(336, 0), Vector2(54, 36)), Rect2(pos + Vector2(390, 0), Vector2(50, 36))])
		for index in rects.size():
			rects[index] = _speed_transform(speed) * rects[index]
		var which := TouchLayout.hit(rects, point, halo)
		if which >= 0:
			return Vector2i(PanelButton.SPEED, which)
	if _save_enabled() and _save_progress >= 0.8 and _open_on_touch(PanelButton.SAVE):
		rects.clear()
		for index in SAVE_ROWS + 3:
			rects.append(_save_hit_rect(index))
		var which := TouchLayout.hit(rects, point, halo)
		if which >= 0:
			return Vector2i(PanelButton.SAVE, which)
	if _quick_enabled() and _quick_progress >= 0.8 and _quick != null and _open_on_touch(PanelButton.QUICK):
		rects.clear()
		for index in QUICK_KEYS.size():
			rects.append(_quick_hit_rect(index))
		var which := TouchLayout.hit(rects, point, halo)
		if which >= 0:
			return Vector2i(PanelButton.QUICK, which)
	if _control_progress >= 0.8 and _control != null and _open_on_touch(PanelButton.CONTROL):
		rects.clear()
		for index in CONTROL_ROWS.size():
			rects.append(_control_transform() * _control_bounds(index))
		var which := TouchLayout.hit(rects, point, halo)
		if which >= 0:
			return Vector2i(PanelButton.CONTROL, which)
	return Vector2i.ZERO


## Keep the modal shield up until the outgoing art is off screen.
func touch_panel_owns_input() -> bool:
	if not adapted_touch() or not visible:
		return false
	if _touch_layout_contact >= 0 or _save_touch >= 0 or _touch_rail != PanelButton.NONE:
		return true
	if _control_progress > 0.0 or _quick_progress > 0.0 or _save_progress > 0.0:
		return true
	if not _speed_key.is_empty():
		var bar: SpeedBar = _speed_bars[_speed_key]
		return bar.alpha > 0 or (bar.pinned and not _touch_pins_hidden)
	return false


func _dismiss_touch_panels() -> void:
	_touch_pins_hidden = true # Don't change saved pin choices or mouse behavior.
	_touch_rail = PanelButton.NONE
	_save_touch_preview = -1


func _handle_adaptive_touch(event: InputEvent, hold_to_reveal: bool) -> bool:
	var point: Vector2 = make_input_local(event).position * SCREEN / size
	if event is InputEventScreenTouch and event.canceled:
		release_pointer()
		return true
	if event is InputEventScreenDrag:
		if event.index != _touch_layout_contact:
			return false
		_pointer = point
		if _slider_drag >= 0:
			_preview_slider = _slider_value(_slider_drag, point.x)
		elif _speed_drag:
			_preview_slider = _speed_value(point.x)
		elif _touch_layout_start.distance_to(point) > 35.0:
			_touch_layout_target = Vector2i.ZERO
		queue_redraw()
		return true
	if event.pressed:
		if _touch_layout_contact >= 0:
			if event.index != _touch_layout_contact:
				_touch_layout_target = Vector2i.ZERO
				_slider_drag = -1
				_speed_drag = false
				_preview_slider = -1
			return true
		var target := _adaptive_target(point)
		var edge := closed_touch_rail(point) if target.x == PanelButton.NONE else PanelButton.NONE
		if edge != PanelButton.NONE and not hold_to_reveal:
			target = Vector2i(edge, -1)
		if target.x == PanelButton.NONE:
			if not touch_panel_owns_input():
				return false
			# An outside tap dismisses without advancing. A drag away does neither.
			target = Vector2i(PanelButton.SURFACE, 1)
		_touch_layout_contact = event.index
		_touch_layout_start = point
		_touch_layout_target = target
		_pointer = point
		_quick_focus = -1
		_save_focus = -1
		_control_focus = -1
		if target.x == PanelButton.QUICK and target.y in [5, 6, 7, 8]:
			_slider_drag = target.y
			_preview_slider = _slider_value(_slider_drag, point.x)
		elif target == Vector2i(PanelButton.SPEED, 0):
			_speed_drag = true
			_preview_slider = _speed_value(point.x)
		queue_redraw()
		return true

	if event.index != _touch_layout_contact:
		return false
	var activate := _touch_layout_target
	var dragged := _slider_drag >= 0 or _speed_drag
	if dragged and _preview_slider >= 0:
		var key: String = QUICK_KEYS[_slider_drag] if _slider_drag >= 0 else _speed_key
		var value := _slider_value(_slider_drag, point.x) if _slider_drag >= 0 else _speed_value(point.x)
		_settings.set_value(key, value)
	_preview_slider = -1
	_touch_layout_contact = -1
	_touch_layout_target = Vector2i.ZERO
	_pointer = Vector2(-1, -1)
	_slider_drag = -1
	_speed_drag = false
	queue_redraw()
	if dragged or activate.x == PanelButton.NONE or _touch_layout_start.distance_to(point) > 35.0:
		return true
	if activate.y == -1:
		if closed_touch_rail(point) == activate.x:
			reveal_touch_rail(activate.x, point)
		return true
	if activate == Vector2i(PanelButton.SURFACE, 1):
		if _adaptive_target(point).x == PanelButton.NONE:
			_dismiss_touch_panels()
		return true
	if _adaptive_target(point) != activate:
		return true
	match activate.x:
		PanelButton.QUICK:
			_quick_activate(activate.y)
		PanelButton.CONTROL:
			_activate(activate.y)
		PanelButton.SAVE:
			_save_activate(activate.y)
		PanelButton.SPEED:
			if activate.y == 2:
				speed_closed.emit()
			elif activate.y == 1:
				var bar: SpeedBar = _speed_bars.get(_speed_key)
				if bar != null:
					bar.pinned = not bar.pinned
					_settings.speed_bar_pins[_speed_key] = bar.pinned
	return true


# Allocate the vertical space between neighboring markers once, by their
# actual art centers. A finger crossing the narrow gaps still owns one slot.
func _save_touch_row(y: float) -> int:
	if y < _save_hit_rect(1).position.y - 5 or y >= _save_hit_rect(SAVE_ROWS).end.y + 5:
		return -1
	for item in range(1, SAVE_ROWS):
		var split := (_save_hit_rect(item).get_center().y + _save_hit_rect(item + 1).get_center().y) * 0.5
		if y < split:
			return item
	return SAVE_ROWS


func _save_touch_at(point: Vector2) -> int:
	if not Rect2(SCREEN.x - 96.0, 0, 96.0, SCREEN.y).has_point(point):
		return -1
	var slot := _save_touch_row(point.y)
	if slot > 0:
		return slot
	for item: int in [0, SAVE_ROWS + 1, SAVE_ROWS + 2]:
		var rect := _save_hit_rect(item)
		if point.y >= rect.position.y and point.y < rect.end.y:
			return item
	return -1


func _handle_save_touch(event: InputEvent, hold_to_reveal: bool) -> bool:
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return false
	if _touch_layout_contact >= 0 or (_save_touch < 0 and (event is InputEventScreenDrag or not event.pressed)):
		return false
	if _save_touch >= 0 and event.index != _save_touch:
		if event is InputEventScreenTouch and event.pressed:
			_save_touch_contested = true
		return true

	var point: Vector2 = make_input_local(event).position * SCREEN / size
	if event is InputEventScreenTouch and event.canceled:
		release_pointer()
		return true

	if _save_touch < 0:
		var active := _save_progress >= 0.8 and (_open_on_touch(PanelButton.SAVE) or not adapted_touch())
		var edge_x := SCREEN.x - 96.0 if adapted_touch() else SAVE_X
		var on_edge := Rect2(edge_x, 0, SCREEN.x - edge_x, SCREEN.y).has_point(point)
		var preview := preview_slot()
		var on_preview := not on_edge and _save_touch_preview > 0 and preview > 0 and _preview_rect(preview).has_point(point)
		if not on_preview and (not _save_enabled() or not on_edge or (hold_to_reveal and not active)):
			_save_touch_preview = -1
			return false
		_save_touch = event.index
		_save_touch_origin = point
		_save_touch_item = -2 if on_preview else (_save_touch_at(point) if active else -1)
		_save_touch_scrub = false
		_save_touch_contested = false
		if not on_preview:
			_save_touch_preview = _save_touch_item
			if active:
				reveal_touch_rail(PanelButton.SAVE, point)
			else:
				queue_redraw()
		return true

	if event is InputEventScreenDrag:
		var next := _save_touch_row(point.y)
		if point.distance_to(_save_touch_origin) > 35.0 or (next > 0 and next != _save_touch_item):
			_save_touch_scrub = true
		if not _save_touch_contested and next > 0 and point.x >= SCREEN.x - 144.0 \
				and _save_touch_item > 0 and _save_touch_item <= SAVE_ROWS:
			if _save_touch_preview != next:
				_save_touch_preview = next
				queue_redraw()
		return true

	var item := _save_touch_item
	_pointer = Vector2(-1, -1)
	_save_touch = -1
	_save_touch_item = -1
	if not _save_touch_scrub and not _save_touch_contested and point.distance_to(_save_touch_origin) <= 35.0:
		if item == -1:
			reveal_touch_rail(PanelButton.SAVE, point)
		elif item >= 0 and item == _save_touch_at(point):
			_save_touch_preview = -1
			_save_activate(item)
	if _save_touch_contested:
		_save_touch_preview = -1
	queue_redraw()
	return true


func handle_event(event: InputEvent, hold_to_reveal := false) -> bool:
	if _handle_save_touch(event, hold_to_reveal):
		return true
	if adapted_touch() and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return _handle_adaptive_touch(event, hold_to_reveal)
	if not _quick_enabled():
		_quick_focus = -1
		_slider_drag = -1
	if not _save_enabled():
		_save_focus = -1
	if event is InputEventMouse or event is InputEventScreenDrag or event is InputEventScreenTouch:
		var contact: int = event.index if event is InputEventScreenDrag or event is InputEventScreenTouch else -1
		if (_slider_drag >= 0 or _speed_drag) and contact != _drag_contact:
			return true
		if event is InputEventScreenTouch and event.canceled:
			release_pointer()
			return true
		if event is InputEventScreenTouch or event is InputEventMouseButton:
			if event.pressed and _is_primary(event):
				_drag_contact = contact
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		var point: Vector2 = make_input_local(event).position * SCREEN / size
		var touch := event is InputEventScreenDrag
		if touch and hold_to_reveal and closed_touch_rail(point) != PanelButton.NONE:
			point = Vector2(-1, -1) # A drag cannot open a closed rail in hold mode.
		_point_at(point, touch)
		if touch and not hold_to_reveal and _pointer.x >= SAVE_X:
			_touch_rail = PanelButton.SAVE
		if _slider_drag >= 0:
			_set_slider(_slider_drag, _pointer.x)
		if _speed_drag:
			_change_speed(_pointer.x)
		queue_redraw()
		return _slider_drag >= 0 or _speed_drag
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		var point: Vector2 = make_input_local(event).position * SCREEN / size
		var preview := preview_slot()
		_point_at(point, event is InputEventScreenTouch)
		if event is InputEventScreenTouch and not event.pressed:
			_pointer = Vector2(-1, -1)
		queue_redraw()
		if event.pressed and preview > 0 and _preview_rect(preview).has_point(point):
			return true
		if not event.pressed:
			var was_dragging := _slider_drag >= 0 or _speed_drag
			_slider_drag = -1
			_speed_drag = false
			return was_dragging
		if not Rect2(Vector2.ZERO, SCREEN).has_point(point):
			return false
		var bar: SpeedBar = _speed_bars.get(_speed_key)
		if bar != null and bar.alpha > 0 and Rect2(bar.x, bar.y, 440, 36).has_point(point):
			if _is_primary(event):
				var x := point.x - bar.x
				if x >= 390:
					speed_closed.emit()
				elif x >= 336:
					bar.pinned = not bar.pinned
					_settings.speed_bar_pins[_speed_key] = bar.pinned
				elif x >= 68 and x <= 266:
					_speed_drag = true
					_change_speed(point.x)
				queue_redraw()
			return true
		if _save_enabled() and point.x >= SAVE_X:
			if _save_progress >= 0.8:
				_save_clicked(event, point.y)
			elif event is InputEventScreenTouch:
				_touch_rail = PanelButton.SAVE
			queue_redraw()
			return true
		if _quick_enabled() and QUICK_AREA.has_point(point) and (_quick_progress > 0 or point.x < 18):
			if _quick_progress >= 0.8 and _is_primary(event):
				_quick_clicked(point)
			elif event is InputEventScreenTouch:
				_touch_rail = PanelButton.QUICK
			queue_redraw()
			return true
		if _on_control_edge(point) and _speed_key.is_empty():
			if _control_progress >= 0.8 and _is_primary(event):
				for index in CONTROL_ROWS.size():
					if _control_bounds(index).has_point(point):
						_activate(index)
						break
			elif event is InputEventScreenTouch:
				_touch_rail = PanelButton.CONTROL
			queue_redraw()
			return true
		return false
	if _quick_focus >= 0 or _save_focus >= 0:
		return _side_key(event)
	if _control_focus == -1 and event.is_action_pressed("ui_left") and _quick_enabled():
		_focus_side(-1)
		return true
	if _control_focus == -1 and event.is_action_pressed("ui_right") and _save_enabled():
		_focus_side(1)
		return true
	if event.is_action_pressed("ui_down") and _control_focus == -1 and _speed_key.is_empty():
		release_pointer()
		_control_focus = 0
	elif _control_focus == -1:
		return false
	elif event.is_action_pressed("ui_left", true):
		_control_focus = posmod(_control_focus - 1, CONTROL_ROWS.size())
	elif event.is_action_pressed("ui_right", true):
		_control_focus = posmod(_control_focus + 1, CONTROL_ROWS.size())
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_up"):
		_control_focus = -1
	elif event.is_action_pressed("ui_accept"):
		_activate(_control_focus)
	else:
		return false
	queue_redraw()
	return true


func _is_primary(event: InputEvent) -> bool:
	return event is InputEventScreenTouch or event.button_index == MOUSE_BUTTON_LEFT


func _quick_enabled() -> bool:
	return _settings != null and _settings.value("quick_config_panel", 148) == 148


func _save_enabled() -> bool:
	return _settings != null and _settings.value("save_panel", 146) == 146


func _focus_side(direction: int) -> void:
	release_pointer()
	_quick_focus = 0 if direction < 0 else -1
	_save_focus = 1 if direction > 0 else -1
	_control_focus = -1
	queue_redraw()


func _side_key(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_cancel"):
		_quick_focus = -1
		_save_focus = -1
	elif _quick_focus >= 0:
		if event.is_action_pressed("ui_up", true):
			_quick_focus = posmod(_quick_focus - 1, QUICK_KEYS.size())
		elif event.is_action_pressed("ui_down", true):
			_quick_focus = posmod(_quick_focus + 1, QUICK_KEYS.size())
		elif _quick_focus in [5, 6, 7, 8] and (event.is_action_pressed("ui_left", true) \
				or event.is_action_pressed("ui_right", true)):
			var amount := 5 if event.is_action_pressed("ui_right", true) else -5
			var key: String = QUICK_KEYS[_quick_focus]
			_settings.set_value(key, clampi(int(_settings.value(key, QUICK_DEFAULTS[_quick_focus])) + amount, 0, 100))
		elif event.is_action_pressed("ui_accept"):
			_quick_activate(_quick_focus)
		else:
			return false
	elif event.is_action_pressed("ui_up", true):
		_save_focus = posmod(_save_focus - 1, SAVE_ROWS + 3)
	elif event.is_action_pressed("ui_down", true):
		_save_focus = posmod(_save_focus + 1, SAVE_ROWS + 3)
	elif event.is_action_pressed("ui_accept"):
		_save_activate(_save_focus)
	else:
		return false
	queue_redraw()
	return true


func _quick_origin() -> Vector2:
	return Vector2(lerpf(-QUICK_AREA.size.x, 0.0, _travel(_quick_progress)), QUICK_AREA.position.y)


func _quick_clicked(point: Vector2) -> void:
	var origin := _quick_origin()
	for index in QUICK_KEYS.size():
		if _quick.bounds(index, origin).has_point(point):
			if index in [5, 6, 7, 8]:
				_slider_drag = index
				_set_slider(index, point.x)
			else:
				_quick_activate(index)
			break


func _quick_activate(index: int) -> void:
	if index < QUICK_VALUES.size():
		_settings.set_value(QUICK_KEYS[index], QUICK_VALUES[index])
	elif index == 9:
		_settings.set_value("quick_config_panel", 149)
		_quick_focus = -1


func _set_slider(index: int, x: float) -> void:
	_settings.set_value(QUICK_KEYS[index], _slider_value(index, x))


## True while keys and controller are moving inside one of the panels.
func has_key_focus() -> bool:
	return _control_focus >= 0 or _quick_focus >= 0 or _save_focus >= 0


func set_speed_mode(key: String) -> void:
	_speed_key = key
	_speed_drag = false
	_dismiss_controls()
	queue_redraw()


func _change_speed(x: float) -> void:
	_settings.set_value(_speed_key, _speed_value(x))


func _save_clicked(event: InputEvent, y: float) -> void:
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_scroll_save(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			return
		if event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			var slot := _save_item(y)
			if slot > 0 and slot <= SAVE_ROWS:
				var absolute := _save_page * SAVE_ROWS + slot
				if event.button_index == MOUSE_BUTTON_MIDDLE:
					if absolute >= Saves.AUTO_FIRST:
						slot_failed.emit("MSG_SAVE_CANT_REMOVE_PROTECT", 0)
					else:
						slot_lock_requested.emit(absolute)
				else:
					if save_cards != null and not save_cards.store.peek(absolute).has("snapshot"):
						slot_failed.emit("MSG_SAVE_NOTFOUND_SAVENO", absolute)
					else:
						slot_requested.emit(absolute, false)
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
	_save_activate(_save_item(y))


func _save_item(y: float) -> int:
	var slot := floori((y - 59) / 77)
	if slot >= 0 and slot < SAVE_ROWS and y - (59 + slot * 77) < 68:
		return slot + 1
	if y >= 10 and y < 50:
		return 0
	if y >= 983 and y < 1023:
		return SAVE_ROWS + 1
	if y >= 1040 and y < 1080:
		return SAVE_ROWS + 2
	return -1


func _save_activate(item: int) -> void:
	match item:
		0:
			_scroll_save(-1)
		SAVE_ROWS + 1:
			_scroll_save(1)
		SAVE_ROWS + 2:
			_save_locked = not _save_locked
		_:
			if item > 0 and item <= SAVE_ROWS:
				var slot := _save_page * SAVE_ROWS + item
				if _protected(slot):
					slot_failed.emit("MSG_SAVE_PROTECT", 0)
				else:
					slot_requested.emit(slot, true)


func _scroll_save(direction: int) -> void:
	_save_touch_preview = -1
	_save_page = clampi(_save_page + direction, 0, SAVE_PAGES - 1)


func preview_slot() -> int:
	if not _save_enabled() or _save_progress < 0.8:
		return -1
	if _save_touch_preview > 0:
		return _save_page * SAVE_ROWS + _save_touch_preview
	var slot := _save_item(_pointer.y) if _pointer.x >= SAVE_X and _pointer.x < SCREEN.x else _save_focus
	if adapted_touch():
		var target := _adaptive_target(_pointer)
		slot = target.y if target.x == PanelButton.SAVE else _save_focus
	return _save_page * SAVE_ROWS + slot if slot > 0 and slot <= SAVE_ROWS else -1


func _save_x() -> float:
	return lerpf(SCREEN.x, SAVE_X, _travel(_save_progress))


func _save_mark(index: int) -> Vector2:
	return Vector2(_save_x() + 5, float(_rows[21 + index][1]))


func _save_nav(index: int) -> Vector2:
	return Vector2(_save_x() + 5, [10, 983, 1040][index])


func _preview_rect(slot: int) -> Rect2:
	var y := float(_rows[21 + (slot - 1) % SAVE_ROWS][1])
	var card := SaveCards.CARD_SIZE
	return Rect2(Vector2((_save_transform(0, TOUCH_BAR_SCALE) * Vector2(_save_x(), 0)).x - card.x - 1, clampf(y - 53, 0, SCREEN.y - card.y)), card)


func _activate(index: int) -> void:
	var sequence: int = _rows[CONTROL_ROWS[index]][3]
	match sequence:
		1:
			_control_locked = not _control_locked
			if not _control_locked:
				_dismiss_controls()
		3:
			_dismiss_controls()
			_quick_focus = -1
			_save_focus = -1
			control_pressed.emit(sequence)
		_:
			control_pressed.emit(sequence)


func _dismiss_controls() -> void:
	if _touch_rail == PanelButton.CONTROL:
		_touch_rail = PanelButton.NONE
	_control_focus = -1
	_prevent_hover = true


func _control_origin() -> Vector2:
	return Vector2(0, lerpf(1080.0, CONTROL_Y, _travel(_control_progress)))


func _travel(progress: float) -> float:
	return BarMotion.travel(progress * _motion_ticks, _motion_ticks)


func _control_point(index: int) -> Vector2:
	var row: Array = _rows[CONTROL_ROWS[index]]
	return _control_origin() + Vector2(row[0], row[1])


func _control_bounds(index: int) -> Rect2:
	var row: Array = _rows[CONTROL_ROWS[index]]
	var bounds := _control.bounds(_control.first_page(int(row[3])))
	bounds.position += _control_point(index)
	return bounds


func _draw() -> void:
	if _control == null:
		return
	draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	if _quick_progress > 0:
		_draw_quick()
	if _control_progress > 0:
		_draw_control()
	for key: String in _speed_bars:
		var bar: SpeedBar = _speed_bars[key]
		if bar.alpha > 0:
			_draw_speed(key, bar)
	if _save_progress > 0:
		_draw_save()
	if save_cards != null:
		var outer := Transform2D(0.0, size / SCREEN, 0.0, Vector2.ZERO)
		draw_set_transform_matrix(outer)
		for preview in _previews:
			save_cards.draw_card(self, preview.slot, _preview_rect(preview.slot).position, true,
				false, preview.opacity(), false, outer)
		save_cards.finish_pictures(self)


## Stock bar buttons use their first sequence when pinned and their second when free.
static func _pin_sequence(row: Array, pinned: bool) -> int:
	return int(row[3] if pinned else row[4])


func _draw_control() -> void:
	var origin := _control_origin()
	var bar := Transform2D(0.0, Vector2(1103.0 / 660.0, 1), 0.0, origin + Vector2(817, 15))
	_use_transform(self, _control_transform() * bar)
	_control.draw_page(self, _control.first_page(0), Vector2.ZERO, 1)
	_use_transform(self, _control_transform())
	for index in CONTROL_ROWS.size():
		var row: Array = _rows[CONTROL_ROWS[index]]
		var sequence := _pin_sequence(row, _control_locked) if CONTROL_ROWS[index] == 4 else int(row[3])
		var point := origin + Vector2(row[0], row[1])
		_control.draw_page(self, _control.first_page(sequence), point, 1)


func _draw_quick() -> void:
	_use_transform(self, _quick_transform())
	var pending := {QUICK_KEYS[_slider_drag]: _preview_slider} if _preview_slider >= 0 and _slider_drag >= 0 else {}
	_quick.draw_panel(self, _quick_origin(), _settings, pending)


func _draw_speed(key: String, bar: SpeedBar) -> void:
	var skip := key == "skip_speed"
	var row := 76 if skip else 72
	var origin := Vector2(bar.x, bar.y)
	var opacity := bar.alpha / 256.0
	_use_transform(self, _speed_transform(bar))
	_speed.draw_page(self, _speed.first_page(int(skip)), origin, opacity)
	for i in 2:
		var button: Array = _rows[row + i]
		var sequence := _pin_sequence(button, bar.pinned) if i == 0 else int(button[3])
		_speed.draw_page(self, _speed.first_page(sequence), origin + Vector2(button[0], button[1]), opacity)
	var slider: Array = _rows[row + 2]
	var value := float(_preview_slider if _speed_drag and _preview_slider >= 0 and key == _speed_key else _settings.value(key, 50))
	_slider.draw_page(self, _slider.first_page(0),
		origin + Vector2(slider[0] + slider[2] * value / 100, slider[1]), opacity)


func _draw_save_pin(canvas: CanvasItem) -> void:
	var row: Array = _rows[42]
	var point := Vector2(_save_x() + row[0], row[1])
	_use_transform(canvas, _save_transform(SCREEN.y, TOUCH_BAR_SCALE))
	_save.draw_page(canvas, _save.first_page(_pin_sequence(row, _save_locked)), point, 1)


func _draw_save() -> void:
	var origin := Vector2(_save_x(), 0)
	# The long rail backing keeps its vertical extent. Each actual button
	# (including the digits) is scaled uniformly, without changing row order.
	var width := TOUCH_BAR_SCALE if _touch_large else 1.0
	_use_transform(self, Transform2D(Vector2(width, 0), Vector2(0, 1), Vector2(SCREEN.x * (1.0 - width), 0)))
	_save.draw_page(self, _save.first_page(0), origin + Vector2(0, 45), 1)
	_use_transform(self, _save_transform(30, TOUCH_BAR_SCALE))
	_save.draw_page(self, _save.first_page(40), origin + Vector2(5, 10), 1)
	_use_transform(self, _save_transform(1003, TOUCH_BAR_SCALE))
	_save.draw_page(self, _save.first_page(41), origin + Vector2(5, 983), 1)
	_draw_save_pin(self)
	for index in SAVE_ROWS:
		var slot := _save_page * SAVE_ROWS + index + 1
		var y: float = _rows[21 + index][1]
		var point := origin + Vector2(5, y)
		_use_transform(self, _save_transform(y + 34))
		SavePanelArt.draw(self, _save, point, slot, _protected(slot))


func _update_preview(delta: float) -> void:
	var target := preview_slot()
	if target != _preview_target:
		if not _previews.is_empty():
			_previews.back().closing = true
		if target > 0:
			# Touch strokes may cross many slots faster than the normal fade.
			# Never queue their obsolete thumbnails behind the current target.
			if _touch_rail == PanelButton.SAVE:
				while _previews.size() > 1:
					_previews.pop_front()
				if not _previews.is_empty() and _previews.back().age <= 1.0:
					_previews.pop_back()
			_previews.append(SlotPreview.new(target, _motion_ticks))
		_preview_target = target
	if _previews.is_empty() or (_previews.size() == 1 and not _previews[0].closing
			and _previews[0].age >= _previews[0].duration):
		return
	for i in range(_previews.size() - 1, -1, -1):
		var preview := _previews[i]
		var before := preview.age
		preview.age = clampf(before + delta * (-60 if preview.closing else 60), 0, preview.duration)
		if preview.closing and preview.age <= 0:
			_previews.remove_at(i)
			queue_redraw()
		elif before != preview.age:
			queue_redraw()


func _update_badge(delta: float) -> void:
	var target := 0
	if (_save_progress == 1.0 and new_icon != null and save_cards != null
			and _settings.value("option_150", 150) == 150):
		var latest := save_cards.store.newest_slot()
		if latest > 0 and (latest - 1) / SAVE_ROWS == _save_page:
			target = latest
	if _badge == null:
		if target == 0:
			return
		_badge = NewBadge.new(_motion_ticks)
		_badge_slot = target
		_badge_fraction = 0.0
	_badge_fraction += delta * 60.0
	var frames := floori(_badge_fraction + 0.000001)
	if frames == 0:
		return
	_badge_fraction -= frames
	_badge.advance(frames, target == _badge_slot)
	if _badge.level == 0:
		_badge = null
	_badge_layer.queue_redraw()


func _draw_new_badge() -> void:
	if _badge == null or new_icon == null:
		return
	var point := _save_mark((_badge_slot - 1) % SAVE_ROWS) + Vector2(22, 34 + NewBadge.offset(_badge.tick))
	_use_transform(_badge_layer, _save_transform(_save_mark((_badge_slot - 1) % SAVE_ROWS).y + 34))
	new_icon.draw_page(_badge_layer, new_icon.first_page(0), point, _badge.opacity())


func save_atlas() -> Pages:
	return _save


func _update_feedback(delta: float) -> void:
	var was_lit := _glow_feedback.progress > 0
	var choice := _focused_button()
	if choice != _button:
		_button = choice
		if choice.x != PanelButton.NONE:
			_glow_button = choice
			_glow_feedback.progress = 0
	if not adapted_touch() and _button.x in [PanelButton.CONTROL, PanelButton.QUICK] and PcHelp.enabled(_settings):
		var control := _button.x == PanelButton.CONTROL
		var bounds := _control_bounds(_button.y) if control else _quick.bounds(_button.y, _quick_origin())
		var row: int = CONTROL_ROWS[_button.y] if control else 80 + _button.y
		var scale := size / SCREEN
		_help.present(_rows[row][6], Rect2(bounds.position * scale, bounds.size * scale), size, row, PcHelp.row_key(row))
	else:
		_help.hide()
	_glow_feedback.advance(delta, _button.x != PanelButton.NONE)
	# Clear the last lit frame, then leave the empty canvas alone.
	if was_lit or _glow_feedback.progress > 0:
		_glow.queue_redraw()


func _focused_button() -> Vector2i:
	if _save_touch_preview > 0 and _save_progress >= 0.8:
		return Vector2i(PanelButton.SAVE, _save_touch_preview - 1)
	if _slider_drag >= 0:
		return Vector2i(PanelButton.QUICK, _slider_drag)
	if adapted_touch():
		var target := _adaptive_target(_pointer)
		if target.x == PanelButton.SAVE:
			if target.y in range(1, SAVE_ROWS + 1):
				return Vector2i(PanelButton.SAVE, target.y - 1)
			if target.y == SAVE_ROWS + 2:
				return Vector2i(PanelButton.SAVE_PIN, 0)
			return Vector2i.ZERO
		return target
	var slot := preview_slot()
	if slot > 0:
		return Vector2i(PanelButton.SAVE, (slot - 1) % SAVE_ROWS)
	if _save_enabled() and _save_progress > 0.8:
		var item := _save_item(_pointer.y) if _pointer.x >= SAVE_X and _pointer.x < SCREEN.x else _save_focus
		if item == SAVE_ROWS + 2:
			return Vector2i(PanelButton.SAVE_PIN, 0)
	if _quick_progress > 0.8:
		var origin := _quick_origin()
		for index in QUICK_KEYS.size():
			if _quick.bounds(index, origin).has_point(_pointer):
				return Vector2i(PanelButton.QUICK, index)
		if _quick_focus >= 0:
			return Vector2i(PanelButton.QUICK, _quick_focus)
	if _control_progress > 0.8:
		for index in CONTROL_ROWS.size():
			if _control_bounds(index).has_point(_pointer):
				return Vector2i(PanelButton.CONTROL, index)
		if _control_focus >= 0:
			return Vector2i(PanelButton.CONTROL, _control_focus)
	return Vector2i.ZERO


func _draw_glow() -> void:
	var strength := _glow_feedback.strength()
	if strength <= 0.0:
		return
	_glow.modulate = Feedback.additive(strength)
	_glow.draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	var index := _glow_button.y
	match _glow_button.x:
		PanelButton.QUICK:
			if _quick_progress > 0.8:
				_use_transform(_glow, _quick_transform())
				var pending := {QUICK_KEYS[index]: _preview_slider} if index == _slider_drag and _preview_slider >= 0 else {}
				_quick.draw_button(_glow, index, _quick_origin(), _settings, pending)
		PanelButton.CONTROL:
			if _control_progress <= 0.8:
				return
			var row: Array = _rows[CONTROL_ROWS[index]]
			var sequence := _pin_sequence(row, _control_locked) if CONTROL_ROWS[index] == 4 else int(row[3])
			_use_transform(_glow, _control_transform())
			_control.draw_page(_glow, _control.first_page(sequence), _control_point(index), 1)
		PanelButton.SAVE_PIN:
			if _save_progress > 0.8:
				_draw_save_pin(_glow)
		PanelButton.SAVE:
			if _save_progress <= 0.8:
				return
			var slot := _save_page * SAVE_ROWS + index + 1
			_use_transform(_glow, _save_transform(_save_mark(index).y + 34))
			SavePanelArt.draw(_glow, _save, _save_mark(index), slot, _protected(slot))


func _protected(slot: int) -> bool:
	return save_cards.store.manual_write_protected(slot) if save_cards != null else slot >= Saves.AUTO_FIRST
