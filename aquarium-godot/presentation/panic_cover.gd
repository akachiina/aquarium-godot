extends Control
## Panic Mode: the game screen is replaced by a plain notepad window and the sound is muted until a click or the
## key returns (manual, "Shortcut Keys", F1). Use the installed notepad image when available.

signal dismissed

const TITLE := "Untitled - Notepad"

var _art: Texture2D


func setup(root: String) -> void:
	var path := root.path_join("system/panicmode.bmp")
	if FileAccess.file_exists(path):
		var image := Image.load_from_file(path)
		if image != null and not image.is_empty():
			_art = ImageTexture.create_from_image(image)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	z_index = 4000
	grab_focus()


func _draw() -> void:
	if _art != null:
		draw_texture_rect(_art, Rect2(Vector2.ZERO, size), false)
		return
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)
	draw_rect(Rect2(0, 0, size.x, 30), Color("#ffffff"))
	draw_string(font, Vector2(34, 21), TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.BLACK)
	draw_rect(Rect2(0, 30, size.x, 24), Color("#f0f0f0"))
	draw_string(font, Vector2(10, 47), "File     Edit     Format     View     Help", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.BLACK)
	draw_line(Vector2(0, 54), Vector2(size.x, 54), Color("#d0d0d0"))


func _input(event: InputEvent) -> void:
	# Consume a touch before it can advance the story behind the cover. Its emulated click
	# is not another dismissal (the story already ignores emulated mouse events).
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		get_viewport().set_input_as_handled()
		if event is InputEventScreenTouch and event.pressed:
			dismissed.emit()
		return
	var leaves: bool = (event is InputEventMouseButton and event.pressed
		and event.device != InputEvent.DEVICE_ID_EMULATION) 		or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1)
	if event is InputEventAction or event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()
	if leaves:
		dismissed.emit()
