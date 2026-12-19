extends Control

const AtlasButton := preload("res://presentation/atlas_button.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const CENTER := Vector2(960, 540)

signal answered(yes: bool, skip_next_time: bool)
signal feedback(sound: String)

var _atlas: Pages
var _artwork: TextureRect
var _yes: AtlasButton
var _no: AtlasButton
var _skip: AtlasButton
var _previous_focus: Control
var _fade: Tween
var _fade_ticks: int
var _opening := false
var _answering := false
var _pointer_position := Vector2.INF


func setup(atlas: Pages, rows: Array) -> void:
	_atlas = atlas
	_artwork = TextureRect.new()
	_artwork.name = "Artwork"
	_artwork.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_artwork)
	_yes = _make_choice("Yes", rows[0])
	_no = _make_choice("No", rows[1])
	_skip = _make_choice("DoNotShowAgain", rows[2])
	_yes.steady_highlight = true
	_no.steady_highlight = true
	_skip.steady_highlight = true
	_yes.pressed.connect(answer.bind(true))
	_no.pressed.connect(answer.bind(false))
	_skip.pressed.connect(_toggle_skip)
	var choices := [_yes, _no, _skip]
	for i in choices.size():
		var button: Control = choices[i]
		button.mouse_entered.connect(_hover.bind(button))
		var next := button.get_path_to(choices[(i + 1) % choices.size()])
		var previous := button.get_path_to(choices[posmod(i - 1, choices.size())])
		button.focus_next = next
		button.focus_previous = previous
		button.focus_neighbor_right = next
		button.focus_neighbor_bottom = next
		button.focus_neighbor_left = previous
		button.focus_neighbor_top = previous


func set_message_atlas(atlas: Pages) -> void:
	_atlas = atlas


func _make_choice(button_name: String, row: Array) -> AtlasButton:
	var button := AtlasButton.new()
	button.name = button_name
	button.setup(_atlas, [int(row[3]), int(row[4]), int(row[5])], CENTER + Vector2(row[0], row[1]))
	if button_name in ["Yes", "No"]:
		# These normal gray crops are present in CheckWindowButton.png but have
		# no corresponding pages in CheckWindow.spm; the pink pages are the focus state.
		var normal := AtlasTexture.new()
		normal.atlas = _atlas.region_texture(_atlas.first_page(15)).atlas
		normal.region = Rect2(24 if button_name == "Yes" else 324, 120, 280, 81)
		button.base_texture = normal
	add_child(button)
	return button


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_pointer_position = event.position
	elif (_opening or _answering) and is_visible_in_tree():
		get_viewport().set_input_as_handled()


func is_ready_for_input() -> bool:
	return is_visible_in_tree() and not _opening and not _answering


func _toggle_skip() -> void:
	if not is_ready_for_input():
		return
	_skip.active = not _skip.active
	feedback.emit("select")


func _hover(button: Control) -> void:
	if is_ready_for_input() and not button.has_focus():
		button.grab_focus()
		feedback.emit("cursor")


func ask(sequence: int, speed: float) -> void:
	var page := _atlas.first_page(sequence)
	_artwork.texture = _atlas.region_texture(page)
	_artwork.position = CENTER + _atlas.bounds(page).position
	_artwork.size = _atlas.bounds(page).size
	# CCheckWindow accumulates n, n-1, …, 1 over n ticks, where n is half the
	# remaining menu-speed steps. Its artwork stays in place during both fades.
	_fade_ticks = maxi(1, floori((32 - roundi(speed * 32.0 / 100.0)) / 2.0))
	_opening = true
	_answering = false
	_skip.active = false
	_previous_focus = get_viewport().gui_get_focus_owner()
	_yes.show()
	_no.show()
	_skip.show()
	# Exactly zero alpha removes the children from Godot's mouse picking.
	# Keep the first frame effectively transparent without making clicks race the fade.
	modulate.a = 1.0 / 256.0
	show()
	var initial_focus := _no
	var pointer := _pointer_position if _pointer_position != Vector2.INF else get_global_mouse_position()
	for choice: AtlasButton in [_yes, _no, _skip]:
		if choice.get_global_rect().has_point(pointer):
			initial_focus = choice
			break
	initial_focus.grab_focus()
	_fade_to(1.0)
	_fade.finished.connect(func(): _opening = false, CONNECT_ONE_SHOT)


func answer(yes: bool) -> void:
	if not is_ready_for_input():
		return
	_answering = true
	feedback.emit("select" if yes else "cancel")
	_yes.hide()
	_no.hide()
	_skip.hide()
	_fade_to(0.0)
	await _fade.finished
	hide()
	if is_instance_valid(_previous_focus):
		_previous_focus.grab_focus()
	answered.emit(yes, _skip.active)


func _fade_to(alpha: float) -> void:
	if _fade != null and _fade.is_valid():
		_fade.kill()
	var initial_alpha := modulate.a
	_fade = create_tween().bind_node(self)
	_fade.tween_method(_apply_fade_tick.bind(initial_alpha, alpha), 0.0, float(_fade_ticks), _fade_ticks / 60.0)


func _apply_fade_tick(elapsed: float, initial_alpha: float, target_alpha: float) -> void:
	var remaining := _fade_ticks - clampi(floori(elapsed), 0, _fade_ticks)
	var total := _fade_ticks * (_fade_ticks + 1)
	var progress := 1.0 - float(remaining * (remaining + 1)) / total
	modulate.a = initial_alpha + int((target_alpha - initial_alpha) * progress * 256.0) / 256.0
