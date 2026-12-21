extends AcceptDialog
## Port-only notices keep the original check-window artwork and the native
## modal input path. The baked question and button labels are not reused.

const Art := preload("res://installation/ui/installer_art.gd")
const Bases := preload("res://presentation/ui_bases.gd")
const Type := preload("res://presentation/ui_type.gd")
const Colors := preload("res://installation/ui/port_theme.gd")
const DialogButton := preload("res://presentation/dialog_button_style.gd")
const FRAME_MARGINS := Rect2(84, 56, 84, 52)
const NOTICE_SIZE := Vector2i(840, 322)

var _styled := false


func _style_notice() -> void:
	_styled = true
	borderless = true
	transparent_bg = true
	transient = true
	exclusive = true
	dialog_autowrap = true
	min_size = NOTICE_SIZE
	max_size = Vector2i(NOTICE_SIZE.x, 0)
	var frame := Bases.stylebox("dialog.frame", FRAME_MARGINS)
	if frame == null:
		frame = _texture_box(Art.texture("checkwindow"), 114, 84, FRAME_MARGINS)
	if frame != null:
		frame.region_rect = Rect2(60, 32, 720, 316)
	var panel: StyleBox = frame
	if panel == null:
		panel = _plate(Color.WHITE, Colors.PINK, 16, FRAME_MARGINS)
	add_theme_stylebox_override("panel", panel)
	add_theme_constant_override("buttons_min_width", DialogButton.SIZE.x)
	add_theme_constant_override("buttons_min_height", DialogButton.SIZE.y)
	add_theme_constant_override("buttons_separation", 18)
	var label := get_label()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", Type.font("option"))
	label.add_theme_font_size_override("font_size", 30)
	label.add_theme_color_override("font_color", Colors.INK)
	DialogButton.apply(get_ok_button())


func show_message(message: String) -> void:
	if not _styled:
		_style_notice()
	dialog_text = message
	reset_size()
	popup_centered(NOTICE_SIZE)


static func _texture_box(texture: Texture2D, left_right: int, top_bottom: int, margins: Rect2) -> StyleBoxTexture:
	if texture == null:
		return null
	var box := StyleBoxTexture.new()
	box.texture = texture
	box.texture_margin_left = left_right
	box.texture_margin_right = left_right
	box.texture_margin_top = top_bottom
	box.texture_margin_bottom = top_bottom
	_margins(box, margins)
	return box


static func _plate(fill: Color, border: Color, radius: int, margins: Rect2) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(3 if border.a > 0.0 else 0)
	box.set_corner_radius_all(radius)
	_margins(box, margins)
	return box


static func _margins(box: StyleBox, margins: Rect2) -> void:
	box.content_margin_left = margins.position.x
	box.content_margin_top = margins.position.y
	box.content_margin_right = margins.size.x
	box.content_margin_bottom = margins.size.y
