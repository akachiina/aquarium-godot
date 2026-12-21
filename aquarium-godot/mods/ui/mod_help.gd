extends "res://presentation/pc_help.gd"
## One native-style contextual chip per UI surface. Buttons never own the overlay.
const NODE_NAME := "AquariumContextHelp"
const UiType := preload("res://presentation/ui_type.gd")

var _target: Control
var _caption := ""
var _keyboard := false
var _target_bounds := Rect2()


static func for_surface(surface: Control, font: Font = null, settings: Settings = null) -> Label:
	var chip := surface.get_node_or_null(NODE_NAME)
	if chip == null:
		chip = load("res://mods/ui/mod_help.gd").new()
		chip.name = NODE_NAME
		chip.setup(UiType.game_root, font if font != null else UiType.font("option"), settings)
		surface.add_child(chip)
	return chip


func setup(game_root: String, face: Font, settings: Settings = null) -> void:
	super.setup(game_root, face, settings)
	set_process_input(false)
	if get_theme_stylebox("normal") is StyleBoxTexture and get_theme_stylebox("normal").texture == null:
		var fallback := StyleBoxFlat.new()
		fallback.bg_color = Color.WHITE
		fallback.border_color = Color("#F587AA")
		fallback.set_border_width_all(2)
		fallback.set_corner_radius_all(5)
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			fallback.set_content_margin(side, 6)
		add_theme_stylebox_override("normal", fallback)


func bind_control(control: Control, description: String) -> void:
	control.tooltip_text = ""
	if control.has_meta(&"aq_context_help"):
		control.set_meta(&"aq_context_help", description)
		if control == _target:
			_show_target(control, _keyboard)
		return
	control.set_meta(&"aq_context_help", description)
	control.mouse_entered.connect(_show_target.bind(control, false))
	control.mouse_exited.connect(_leave.bind(control, false))
	control.focus_entered.connect(func() -> void:
		if not control.get_global_rect().has_point(control.get_global_mouse_position()):
			_show_target(control, true))
	control.focus_exited.connect(_leave.bind(control, true))
	control.visibility_changed.connect(func() -> void:
		if not control.is_visible_in_tree():
			dismiss(control))
	control.tree_exiting.connect(dismiss.bind(control))
	if control is BaseButton:
		control.button_down.connect(dismiss.bind(control))


func dismiss(control: Control = null) -> void:
	if control != null and _target != control:
		return
	_target = null
	set_process_input(false)
	present("", Rect2(), Vector2.ZERO)


func _leave(control: Control, keyboard: bool) -> void:
	if _target == control and _keyboard == keyboard:
		dismiss(control)


func _show_target(control: Control, keyboard: bool) -> void:
	var caption := str(control.get_meta(&"aq_context_help", "")).strip_edges()
	if caption.is_empty() or (_settings != null and not enabled(_settings)) or _popup_open() \
			or not control.is_visible_in_tree() or (control is BaseButton and control.disabled):
		dismiss(control)
		return
	_target = control
	_keyboard = keyboard
	_caption = caption
	_position_chip()
	set_process(true)
	set_process_input(true)


func _position_chip() -> void:
	var surface := get_parent() as Control
	var surface_size := surface.size
	_target_bounds = surface.get_global_transform().affine_inverse() * _target.get_global_rect()
	# Native help has a single line. Fit long localized labels within the visible surface.
	var description := _caption.replace("\n", " ").replace("\r", " ")
	var room := maxf(16, (surface_size.x - 16) / 1.125 - 24)
	var face := get_theme_font("font")
	var font_size := get_theme_font_size("font_size")
	if face.get_string_size(description, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > room:
		var boundaries := TextServerManager.get_primary_interface().string_get_character_breaks(description, "")
		var low := 0
		var high := boundaries.size()
		while low < high:
			var middle := (low + high) >> 1
			var sample := description.left(boundaries[middle]) + "…"
			if face.get_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= room:
				low = middle + 1
			else:
				high = middle
		description = (description.left(boundaries[low - 1]).strip_edges() if low > 0 else "") + "…"
	present(description, _target_bounds, surface_size, _target.get_instance_id())
	# The native entry starts at 112.5% around its center. Reserve that
	# extra space at the edges rather than clipping the first frames.
	var inset := Vector2(8, 8) + size * 0.0625
	position = position.clamp(inset, (surface_size - size - inset).max(inset)).round()


func _popup_open() -> bool:
	var window := get_window()
	var popup := window.get_last_exclusive_window()
	return (popup != null and popup != window) or not window.get_embedded_subwindows().is_empty()


func _input(event: InputEvent) -> void:
	# A mouse move changes the active device even if keyboard focus remains
	# on a tab. Do not keep that old tab's tooltip under the pointer.
	if _keyboard and event is InputEventMouseMotion and is_instance_valid(_target):
		var local: Vector2 = _target.get_global_transform_with_canvas().affine_inverse() * event.position
		if not Rect2(Vector2.ZERO, _target.size).has_point(local):
			dismiss()


func _process(delta: float) -> void:
	if not is_instance_valid(_target) or not _target.is_visible_in_tree() or _popup_open() \
			or (_settings != null and not enabled(_settings)) \
			or (_target is BaseButton and _target.disabled):
		dismiss()
		return
	var surface := get_parent() as Control
	if _target_bounds != surface.get_global_transform().affine_inverse() * _target.get_global_rect():
		_position_chip()
	super._process(delta)
	# PcHelp stops ticking when its entrance finishes; remain alert only while
	# a chip is visible to clear it if focus, layout or a popup takes over.
	if visible:
		set_process(true)
