extends Label
## Shared bottom-edge status strip for messages which cannot use a modal.


func setup(font: Font) -> void:
	remove_theme_font_override("font")
	var background := StyleBoxFlat.new()
	background.bg_color = Color("#a6b9e0")
	background.border_color = Color("#555575")
	background.set_border_width_all(1)
	background.set_content_margin_all(3)
	add_theme_stylebox_override("normal", background)
	add_theme_font_override("font", font)
	add_theme_font_size_override("font_size", 24)
	add_theme_color_override("font_color", Color.RED)
	add_theme_color_override("font_outline_color", Color.BLACK)
	add_theme_constant_override("outline_size", 5)
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 100
	hide()


func present(message: String, available: Vector2) -> void:
	text = message
	reset_size()
	position = Vector2(8, available.y - size.y - 4)
	show()
