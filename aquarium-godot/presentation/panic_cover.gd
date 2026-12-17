extends Control
## Panic Mode: the game screen is replaced by a plain notepad window and the sound is muted until a click or the
## key returns (manual, "Shortcut Keys", F1). The original's notepad picture is not recorded: this is a generic
## one (white page, title bar, menu line), the behaviour is the manual's.

signal dismissed

const TITLE := "Untitled - Notepad"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	z_index = 4000
	grab_focus()


func _draw() -> void:
	var font := ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)
	draw_rect(Rect2(0, 0, size.x, 30), Color("#ffffff"))
	draw_string(font, Vector2(34, 21), TITLE, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.BLACK)
	draw_rect(Rect2(0, 30, size.x, 24), Color("#f0f0f0"))
	draw_string(font, Vector2(10, 47), "File     Edit     Format     View     Help", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.BLACK)
	draw_line(Vector2(0, 54), Vector2(size.x, 54), Color("#d0d0d0"))


func _input(event: InputEvent) -> void:
	# Seen before the story underneath, which must not move: a click or F1 (the default key) returns, anything
	# else is swallowed.
	var leaves: bool = (event is InputEventMouseButton and event.pressed) \
		or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1)
	if leaves:
		dismissed.emit()
	if leaves or event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton:
		get_viewport().set_input_as_handled()
