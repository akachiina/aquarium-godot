extends Control
## Host-owned navigation around a fresh mod settings page.
signal back_requested

const Kit := preload("res://mods/ui/ui_kit.gd")

var _contents: Control
var _font: Font
var _heading: String
var _back_caption: String
var _sound: Callable


func setup(contents: Control, font: Font, heading: String, back_caption: String, sound: Callable) -> void:
	_contents = contents
	_font = font
	_heading = heading
	_back_caption = back_caption
	_sound = sound
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	theme = Kit.make_theme(_font)
	Kit.add_menu_backdrop(self)
	var title := Kit.title(_heading)
	add_child(title)
	title.position = Vector2(43, 21)

	# Match the MOD MENU's paper panel and leave its usual space for the footer.
	var panel := PanelContainer.new()
	panel.name = "Paper"
	panel.add_theme_stylebox_override("panel", Kit.plate(Color.WHITE, 21))
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 24
	panel.offset_right = -24
	panel.offset_top = 94
	panel.offset_bottom = -64

	var margin := MarginContainer.new()
	margin.name = "Insets"
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	panel.add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.follow_focus = true
	margin.add_child(scroll)
	if is_instance_valid(_contents):
		_contents.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(_contents)

	var footer := HBoxContainer.new()
	footer.name = "Footer"
	add_child(footer)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	footer.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	footer.grow_vertical = Control.GROW_DIRECTION_BEGIN
	footer.offset_right = -24
	footer.offset_bottom = 0
	var back := Kit.tab(_back_caption, back_requested.emit, _sound, false, true)
	back.name = "Back"
	footer.add_child(back)
	back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		back_requested.emit()
