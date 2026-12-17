extends Label
## Original help chip and screen-edge placement, shared by CONFIG and story buttons.

const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")


static func enabled(settings: Settings) -> bool:
	return int(settings.value("tooltips", 191)) == 191


func setup(root: String, face: Font) -> void:
	remove_theme_font_override("font")
	var box := StyleBoxTexture.new()
	box.texture = Assets.ui_image("system/helpchip")
	box.set_texture_margin(SIDE_LEFT, 10)
	box.set_texture_margin(SIDE_TOP, 10)
	box.set_texture_margin(SIDE_RIGHT, 15)
	box.set_texture_margin(SIDE_BOTTOM, 14)
	for side: int in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, 6)
	add_theme_stylebox_override("normal", box)
	add_theme_font_override("font", face)
	add_theme_color_override("font_color", Color(0.05, 0.85, 0.98, 1))
	add_theme_color_override("font_outline_color", Color.BLACK)
	add_theme_constant_override("outline_size", 6)
	add_theme_font_size_override("font_size", 30)
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 100
	hide()


func present(description: String, bounds: Rect2, available: Vector2) -> void:
	visible = not description.is_empty()
	if not visible:
		return
	if text != description:
		text = description
		reset_size()
	var at := Vector2(bounds.get_center().x - size.x * 0.5, bounds.end.y + 2)
	if at.y + size.y > available.y - 8:
		at.y = bounds.position.y - size.y - 2
	var margin := Vector2(8, 8)
	position = at.clamp(margin, (available - size - margin).max(margin)).round()


## Shows `description` over `control` while the pointer is on it, as CONFIG's buttons do, when tooltips are on.
## The chip sits among the control's siblings, in the coordinates of its parent.
func attach(control: Control, description: String, settings: Settings) -> void:
	control.mouse_entered.connect(func() -> void:
		if enabled(settings):
			present(description, control.get_global_rect(), (get_parent() as Control).size))
	control.mouse_exited.connect(func() -> void: present("", Rect2(), Vector2.ZERO))
