extends SceneTree
## Render author-owned text only; the original texture is never opened.

func _initialize() -> void:
	call_deferred("_render", OS.get_cmdline_user_args())

func _render(args: PackedStringArray) -> void:
	if args.size() != 2 or not args[1].is_absolute_path() or not args[1].ends_with(".png") \
			or FileAccess.file_exists(args[1]):
		_fail("Usage: -- SPEC.json NEW_ABSOLUTE_OUTPUT.png")
		return
	if DisplayServer.get_name() == "headless":
		_fail("A graphical renderer is required; do not pass --headless.")
		return
	var file := FileAccess.open(args[0], FileAccess.READ)
	if file == null or file.get_length() > 65536:
		_fail("Could not read spec or spec exceeds 64 KiB.")
		return
	var spec: Variant = JSON.parse_string(file.get_as_text())
	if not spec is Dictionary or not spec.get("text") is String or spec.text.strip_edges().is_empty():
		_fail("Spec requires non-empty text.")
		return
	var w := _integer(spec.get("width"), 1, 4096)
	var h := _integer(spec.get("height"), 1, 4096)
	var size_px := _integer(spec.get("font_size", 26), 1, 256)
	var outline := _integer(spec.get("outline", 0), 0, 32)
	var inset := _integer(spec.get("padding", 2), 0, 256)
	var align: Variant = {"left": HORIZONTAL_ALIGNMENT_LEFT, "center": HORIZONTAL_ALIGNMENT_CENTER,
		"right": HORIZONTAL_ALIGNMENT_RIGHT}.get(spec.get("align", "center"))
	if mini(w, h) < 1 or size_px < 1 or outline < 0 or inset < 0 or align == null:
		_fail("Invalid width, height, font_size, outline, padding or alignment.")
		return
	for key: String in ["color", "outline_color", "fill"]:
		if spec.has(key) and (not spec[key] is String or not Color.html_is_valid(spec[key])):
			_fail("Colors must be HTML hex strings.")
			return
	var font: Font = ThemeDB.fallback_font
	if spec.has("font"):
		if not spec.font is String or not spec.font.is_absolute_path() or spec.font.get_extension().to_lower() not in ["ttf", "otf"]:
			_fail("font must be an absolute path to a local .ttf or .otf you are allowed to use.")
			return
		var author_font := FontFile.new()
		if author_font.load_dynamic_font(spec.font) != OK:
			_fail("Could not load author font.")
			return
		font = author_font
	var viewport := SubViewport.new()
	viewport.size = Vector2i(w, h)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	root.add_child(viewport)
	if spec.has("fill"):
		var fill := ColorRect.new()
		fill.size = Vector2(w, h)
		fill.color = Color.html(spec.fill)
		viewport.add_child(fill)
	var label := Label.new()
	label.text = spec.text
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size_px)
	label.add_theme_color_override("font_color", Color.html(spec.get("color", "#212121")))
	label.add_theme_color_override("font_outline_color", Color.html(spec.get("outline_color", "#ffffff")))
	label.add_theme_constant_override("outline_size", outline)
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	viewport.add_child(label)
	var margin := inset + outline + 1 # leave a pixel for antialiased edges
	var interior := Vector2(w - 2 * margin, h - 2 * margin)
	var minimum := label.get_minimum_size()
	if interior.x < minimum.x or interior.y < minimum.y:
		_fail("Text does not fit (%d×%d required; %.0f×%.0f available)." % [
			ceili(minimum.x), ceili(minimum.y), interior.x, interior.y])
		return
	label.position = Vector2(margin, margin)
	label.size = interior
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != viewport.size:
		_fail("The renderer produced no valid image.")
		return
	if FileAccess.file_exists(args[1]) or image.save_png(args[1]) != OK:
		_fail("Output exists or PNG could not be saved.")
		return
	quit()

func _integer(value: Variant, minimum: int, maximum: int) -> int:
	if not (value is int or value is float) or value < minimum or value > maximum or value != int(value):
		return -1
	return int(value)

func _fail(message: String) -> void:
	printerr(message)
	quit(2)
