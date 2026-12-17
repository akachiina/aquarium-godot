extends Control
## One tile in the command palette or one of the original assignment positions.

signal assigned(command_id: int, moved_from: Control)
signal middle_clicked

const Pages := preload("res://presentation/sprite_pages.gd")
const AdditiveHighlight := preload("res://presentation/additive_highlight.gd")
const Feedback := preload("res://presentation/button_feedback.gd")

var icons: Pages
var keys: Pages
var key_page := -1
var command := 0:
	set(value):
		command = value
		queue_redraw()
var enabled := true:
	set(value):
		enabled = value
		_update_tint()
var muted_during_drag := false:
	set(value):
		muted_during_drag = value
		_update_tint()
var is_slot := false
var _origin := Vector2.ZERO
var _dragging := false
var _highlighted := false
var feedback := Feedback.new()
var _highlight_progress: int:
	get: return feedback.progress
	set(value): feedback.progress = value
var _highlight_phase: int:
	get: return feedback.phase
	set(value): feedback.phase = value
var _tick_remainder := 0.0
var highlight_opacity := 0.0
var _additive_highlight: Control


func _ready() -> void:
	mouse_entered.connect(_animate_highlight.call_deferred)
	mouse_exited.connect(_animate_highlight.call_deferred)


func _animate_highlight() -> void:
	if not is_inside_tree():
		return
	_highlighted = enabled and get_viewport().gui_get_hovered_control() == self


func _process(delta: float) -> void:
	_tick_remainder += delta
	while _tick_remainder >= 1.0 / 60.0:
		_tick_remainder -= 1.0 / 60.0
		_tick_highlight()


func _tick_highlight() -> void:
	feedback.tick(_highlighted)
	highlight_opacity = feedback.strength()
	if _additive_highlight != null:
		var strength := highlight_opacity if enabled and not muted_during_drag else 0.0
		_additive_highlight.modulate = Feedback.additive(strength)
	queue_redraw()


func _update_tint() -> void:
	self_modulate = Color(0.48, 0.48, 0.48) if not enabled or muted_during_drag else Color.WHITE
	if _additive_highlight != null and (not enabled or muted_during_drag):
		_additive_highlight.modulate = Color(0, 0, 0, 1)


func setup(atlas: Pages, at: Vector2, initially: int, slot: bool, keyboard: Pages = null, key: int = -1) -> void:
	icons = atlas
	keys = keyboard
	key_page = key
	command = initially
	is_slot = slot
	var bounds := atlas.bounds(atlas.first_page(0))
	if keys != null:
		bounds = keys.bounds(key_page)
	_origin = -bounds.position
	position = at + bounds.position
	size = bounds.size
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_additive_highlight = AdditiveHighlight.new()
	_additive_highlight.atlas = keys if keys != null else icons
	_additive_highlight.page = key_page if keys != null else icons.first_page(0)
	_additive_highlight.offset = _origin
	_additive_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_additive_highlight.modulate = Color(0, 0, 0, 1)
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_additive_highlight.material = additive
	add_child(_additive_highlight)


func _draw() -> void:
	_update_tint()
	if icons == null:
		return
	if keys == null:
		icons.draw_page(self, icons.first_page(0), _origin, 1.0)
	else:
		keys.draw_page(self, key_page, _origin, 1.0)
	if command <= 0:
		return
	var scale_factor := 1.0 if keys == null else 0.60
	draw_set_transform(_origin, 0.0, Vector2.ONE * scale_factor)
	icons.draw_page(self, icons.first_page(command), Vector2.ZERO, 1.0)
	draw_set_transform(Vector2.ZERO)


func _get_drag_data(grab_position: Vector2) -> Variant:
	if not enabled or command <= 0:
		return null
	_dragging = true
	return {"type": "aquarium_command", "command": command, "source": self, "offset": _origin - grab_position}


func cancel_drag() -> void:
	# A modal opening is not a drop on blank space; preserve a slot's command.
	_dragging = false


func _can_drop_data(_position: Vector2, data: Variant) -> bool:
	return is_slot and enabled and data is Dictionary and data.get("type") == "aquarium_command"


func _drop_data(position_in_tile: Vector2, data: Variant) -> void:
	if not _can_drop_data(position_in_tile, data):
		return
	var source: Control = data.source
	if source == self:
		return
	var moved_from: Control = source if is_instance_valid(source) and source.get("is_slot") else null
	assigned.emit(0 if int(data.command) == 28 else int(data.command), moved_from)


func _gui_input(event: InputEvent) -> void:
	if enabled and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_MIDDLE:
		if is_slot:
			assigned.emit(0, null)
		else:
			middle_clicked.emit()
		accept_event()


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END and _dragging:
		_dragging = false
		if is_slot and not is_drag_successful():
			assigned.emit(0, null)
