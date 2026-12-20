extends Control
## Private reference viewer. Only author-supplied code is exported; no image is written.

const LIMIT := 16384
var _original: Image
var _fingerprint := ""
var _start := Vector2i.ZERO
var _region := Rect2i()
var _dragging := false
var _viewer: TextureRect
var _original_id: LineEdit
var _locale: LineEdit
var _layer_path: LineEdit
var _mode: OptionButton
var _status: Label
var _result: TextEdit

func _ready() -> void:
	var columns := HBoxContainer.new()
	add_child(columns)
	columns.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	var canvas := VBoxContainer.new()
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(canvas)
	_viewer = TextureRect.new()
	_viewer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_viewer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_viewer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewer.mouse_default_cursor_shape = Control.CURSOR_CROSS
	_viewer.gui_input.connect(_on_image_input)
	_viewer.draw.connect(_draw_selection)
	canvas.add_child(_viewer)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.text = "Open a local installed PNG, then drag over the region to localize."
	canvas.add_child(_status)
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = 400
	columns.add_child(form)
	_button(form, "Open private reference PNG…", _pick_reference)
	_original_id = _field(form, "Original resource ID", "system/example.png")
	_locale = _field(form, "Locale registered by your mod", "en-demo")
	_layer_path = _field(form, "Authored PNG path relative to mod namespace", "ui/example.png")
	_mode = OptionButton.new()
	_mode.add_item("overlay")
	_mode.add_item("replace")
	_mode.add_item("erase")
	_mode.item_selected.connect(func(index: int): _layer_path.editable = index != 2)
	form.add_child(_mode)
	_button(form, "Generate registration call", _generate)
	_result = TextEdit.new()
	_result.editable = false
	_result.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_result.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form.add_child(_result)
	_button(form, "Copy registration call", func(): DisplayServer.clipboard_set(_result.text))

func _button(parent: Node, title: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(callback)
	parent.add_child(button)

func _field(parent: Node, title: String, example: String) -> LineEdit:
	var label := Label.new()
	label.text = title
	parent.add_child(label)
	var field := LineEdit.new()
	field.placeholder_text = example
	parent.add_child(field)
	return field

func _pick_reference() -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.filters = PackedStringArray(["*.png ; PNG"])
	dialog.file_selected.connect(_open_reference)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered_ratio(0.8)

func _open_reference(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > 64 * 1024 * 1024:
		_status.text = "Could not read PNG, or file exceeds 64 MiB."
		return
	var bytes := file.get_buffer(file.get_length())
	if bytes.size() < 24 or bytes.slice(0, 8).hex_encode() != "89504e470d0a1a0a" \
			or bytes.slice(12, 16).get_string_from_ascii() != "IHDR":
		_status.text = "Not a PNG."
		return
	var width := _be32(bytes, 16)
	var height := _be32(bytes, 20)
	if width < 1 or height < 1 or width > LIMIT or height > LIMIT or width * height > 16777216:
		_status.text = "Reference PNG exceeds the preview size limit."
		return
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK:
		_status.text = "Could not decode PNG."
		return
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	_fingerprint = context.finish().hex_encode()
	_original = image
	_region = Rect2i()
	_dragging = false
	_viewer.texture = ImageTexture.create_from_image(image)
	_viewer.queue_redraw()
	_result.clear()
	_status.text = "%d × %d px. Drag to select a region." % [width, height]

func _be32(bytes: PackedByteArray, offset: int) -> int:
	return (int(bytes[offset]) << 24) | (int(bytes[offset + 1]) << 16) \
		| (int(bytes[offset + 2]) << 8) | int(bytes[offset + 3])

func _image_rect() -> Rect2:
	var dimensions := Vector2(_original.get_size())
	var ratio := minf(_viewer.size.x / dimensions.x, _viewer.size.y / dimensions.y)
	var scaled := dimensions * ratio
	return Rect2((_viewer.size - scaled) / 2.0, scaled)

func _pixel(point: Vector2) -> Vector2i:
	var bounds := _image_rect()
	return Vector2i(((point - bounds.position) / bounds.size * Vector2(_original.get_size())).floor()).clamp(
		Vector2i.ZERO, _original.get_size() - Vector2i.ONE)

func _on_image_input(event: InputEvent) -> void:
	if _original == null:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and _image_rect().has_point(event.position):
			_dragging = true
			_start = _pixel(event.position)
		if _dragging:
			_select(_pixel(event.position))
			if not event.pressed:
				_dragging = false
			_viewer.accept_event()
	elif event is InputEventMouseMotion and _dragging:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_dragging = false
		else:
			_select(_pixel(event.position))

func _select(end: Vector2i) -> void:
	var start := _start.min(end)
	_region = Rect2i(start, _start.max(end) - start + Vector2i.ONE)
	_status.text = "x=%d  y=%d  w=%d  h=%d px" % [_region.position.x, _region.position.y, _region.size.x, _region.size.y]
	_result.clear()
	_viewer.queue_redraw()

func _draw_selection() -> void:
	if not _region.has_area():
		return
	var bounds := _image_rect()
	var scale := bounds.size / Vector2(_original.get_size())
	var selection := Rect2(bounds.position + Vector2(_region.position) * scale, Vector2(_region.size) * scale)
	_viewer.draw_rect(selection, Color(1.0, 0.25, 0.65, 0.22))
	_viewer.draw_rect(selection, Color.HOT_PINK, false, 2.0)

func _generate() -> void:
	var locale := _locale.text.strip_edges()
	var id := _original_id.text.strip_edges()
	var resource := _layer_path.text.strip_edges()
	var mode := _mode.get_item_text(_mode.selected)
	if not _region.has_area() or id.is_empty() or locale.is_empty() or (mode != "erase" and resource.is_empty()):
		_status.text = "Select a rectangle and enter the resource ID, locale and authored layer path."
		return
	if mode != "erase" and (resource.begins_with("/") or ":" in resource or "\\" in resource or ".." in resource.split("/") or resource.get_extension().to_lower() != "png"):
		_status.text = "Use a relative .png path under the mod namespace."
		return
	_result.text = "if not api.register_ui_regions(%s, %s, %s, [%s]):\n\treturn false" % [
		JSON.stringify(locale), JSON.stringify(id), JSON.stringify(_fingerprint),
		'{ "rect": Rect2i(%d, %d, %d, %d), "resource": %s, "mode": %s }' % [
			_region.position.x, _region.position.y, _region.size.x, _region.size.y,
			JSON.stringify("" if mode == "erase" else resource), JSON.stringify(mode)]]
