extends ConfirmationDialog
## The PC game's font control opens a modal list (dialog resource 113), not a
## dropdown. Keep a pending selection here; CONFIG only sees a confirmed family.

signal family_confirmed(family: String)

const Bases := preload("res://presentation/ui_bases.gd")
const UiType := preload("res://presentation/ui_type.gd")
const Colors := preload("res://installation/ui/port_theme.gd")
const UiLocale := preload("res://presentation/ui_locale.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const DialogButton := preload("res://presentation/dialog_button_style.gd")
const ROW_FONT_SIZE := 27
const DIALOG_SIZE := Vector2i(840, 760)
const SELECTED := Color("#FBE4EC")

var _choices: PackedStringArray
var _list := Tree.new()
var _rows: Array[TreeItem] = []


func setup(choices: PackedStringArray, current: int, default_name: String, japanese: bool, original_font: Font = null) -> void:
	_choices = choices
	title = UiLocale.text("aquarium.config.font_picker.title", "フォント選択" if japanese else "Select font")
	ok_button_text = UiLocale.text("aquarium.config.font_picker.confirm", "決定" if japanese else "OK")
	cancel_button_text = UiLocale.text("aquarium.config.font_picker.cancel", "キャンセル" if japanese else "Cancel")
	borderless = true
	transparent_bg = true
	exclusive = true
	transient = true
	min_size = DIALOG_SIZE
	get_label().hide()
	var frame := _frame()
	add_theme_stylebox_override("panel", frame)
	var content_width := DIALOG_SIZE.x - frame.get_minimum_size().x
	add_theme_constant_override("buttons_min_width", DialogButton.SIZE.x)
	add_theme_constant_override("buttons_min_height", DialogButton.SIZE.y)
	add_theme_constant_override("buttons_separation", 20)

	var content := VBoxContainer.new()
	content.custom_minimum_size.x = content_width
	content.add_theme_constant_override("separation", 14)
	add_child(content)
	var heading := Label.new()
	heading.text = title
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_override("font", UiType.font("heading"))
	heading.add_theme_font_size_override("font_size", 40)
	heading.add_theme_color_override("font_color", Colors.PINK)
	content.add_child(heading)
	_list.name = "Families"
	_list.accessibility_name = title
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.hide_root = true
	_list.hide_folding = true
	_list.set_column_clip_content(0, true)
	_list.add_theme_font_override("font", UiType.font("option"))
	_list.add_theme_font_size_override("font_size", ROW_FONT_SIZE)
	_list.add_theme_constant_override("v_separation", 10)
	_list.add_theme_color_override("font_color", Colors.INK)
	_list.add_theme_color_override("font_selected_color", Colors.INK)
	_list.add_theme_stylebox_override("panel", _plate(Color.WHITE, Colors.HAIRLINE))
	_list.add_theme_stylebox_override("selected", _plate(SELECTED, Color.TRANSPARENT))
	_list.add_theme_stylebox_override("selected_focus", _plate(SELECTED, Colors.PINK))
	_list.add_theme_stylebox_override("hovered", _plate(Color("#FFF4F8"), Color.TRANSPARENT))
	content.add_child(_list)
	var items := _list.create_item()
	for i in choices.size():
		var row := _list.create_item(items)
		var family := choices[i]
		row.set_text(0, default_name if family.is_empty() else family)
		row.set_auto_translate_mode(0, Node.AUTO_TRANSLATE_MODE_DISABLED)
		row.set_metadata(0, i)
		row.set_text_overrun_behavior(0, TextServer.OVERRUN_TRIM_ELLIPSIS)
		var preview := _family_preview(family, original_font)
		if preview != null:
			row.set_custom_font(0, preview)
		_rows.append(row)
	if not _rows.is_empty():
		_list.set_selected(_rows[clampi(current, 0, _rows.size() - 1)], 0)
	get_ok_button().disabled = choices.is_empty()
	var note := Label.new()
	note.text = UiLocale.text("aquarium.config.font_picker.notice", "フォントによっては正常に表示されない場合があります。" if japanese
		else "Some fonts may not display correctly.")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_override("font", UiType.font("option"))
	note.add_theme_font_size_override("font_size", 23)
	note.add_theme_color_override("font_color", Colors.MUTED)
	content.add_child(note)
	note.size.x = content_width
	note.get_line_count()
	var yes := get_ok_button()
	var no := get_cancel_button()
	var row := yes.get_parent() as HBoxContainer
	# AcceptDialog's expanding spacers distribute buttons across the window.
	# The original check window instead centers a pair with a fixed 24 px gap.
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	for child in row.get_children():
		if child is Control and not child is Button:
			child.hide()
	if yes.get_index() > no.get_index():
		var right := yes.get_index()
		row.move_child(yes, no.get_index())
		row.move_child(no, right)
	for button: Button in [yes, no]:
		DialogButton.apply(button)
		button.focus_neighbor_top = button.get_path_to(_list)
	yes.focus_neighbor_right = yes.get_path_to(no)
	no.focus_neighbor_left = no.get_path_to(yes)
	_list.focus_next = _list.get_path_to(yes)
	_list.focus_previous = _list.get_path_to(no)
	confirmed.connect(_confirm_family)
	_list.item_activated.connect(func() -> void:
		if _list.get_selected() != null and not get_ok_button().disabled:
			get_ok_button().pressed.emit())
	window_input.connect(func(event: InputEvent) -> void:
		if InputEvents.is_cancel(event):
			set_input_as_handled()
			close_requested.emit())


func open() -> void:
	popup_centered(DIALOG_SIZE)
	_focus_list.call_deferred()


func _focus_list() -> void:
	if visible:
		_list.grab_focus()
		if _list.get_selected() != null:
			_list.scroll_to_item(_list.get_selected())


func _confirm_family() -> void:
	var index := selected_index()
	if index >= 0:
		family_confirmed.emit(_choices[index])


func selected_index() -> int:
	var row := _list.get_selected()
	return -1 if row == null else int(row.get_metadata(0))


static func _family_preview(family: String, original_font: Font) -> Font:
	if family.is_empty():
		if original_font == null:
			return null
		var original := FontVariation.new()
		original.base_font = original_font
		original.fallbacks = [UiType.font("option")]
		return original
	# Use the host's family resolution, not a game font applied to every name.
	# A missing glyph still falls back without changing the requested family.
	var preview := SystemFont.new()
	preview.font_names = PackedStringArray([family])
	preview.fallbacks = [UiType.font("option")]
	return preview


static func _plate(fill: Color, border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(2)
	box.set_corner_radius_all(8)
	return box


static func _frame() -> StyleBox:
	# Use the installed check-window frame with live text, never the stock
	# question baked into that image. A clean profile uses a plain light frame.
	var box := Bases.stylebox("dialog.frame", Rect2(48, 34, 48, 34))
	if box != null:
		box.region_rect = Rect2(63, 32, 714, 316)
		return box
	var fallback := _plate(Color.WHITE, Colors.PINK)
	for side: int in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		fallback.set_content_margin(side, 34)
	return fallback
