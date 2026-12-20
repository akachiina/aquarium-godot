extends "res://presentation/atlas_button.gd"
## CFontColorDropDownList: original artwork, labels and hit areas; no native popup.

signal item_selected(index: int)
const UiLocale := preload("res://presentation/ui_locale.gd")

signal hover_description(text: String, bounds: Rect2)

const AtlasButton := preload("res://presentation/atlas_button.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const ROW_HEIGHT := 45.0

var artwork: Pages
var item_list: Control
var item_count := 0
var selected := 0
var text := ""

var _names: Array[String] = []
var _colors: Array[Color] = []
var _font: Font
var _label: Label
var _item_labels: Array[Label] = []


class ColorRows:
	extends Control

	var atlas: Pages

	func _draw() -> void:
		if atlas == null:
			return
		for index in get_child_count():
			var sequence := 109 if index > 0 and index < get_child_count() - 1 else (108 if index == 0 else 110)
			atlas.draw_page(self, atlas.first_page(sequence), Vector2(180, 22 + index * 45), 1.0)


func setup_dropdown(atlas: Pages, center: Vector2, names: Array[String], colors: Array[Color], font: Font) -> void:
	artwork = atlas
	_names = names
	_colors = colors
	_font = font
	item_count = names.size()
	setup(atlas, [108, -1, 111], center)


func _ready() -> void:
	super._ready()
	pressed.connect(_toggle_list)
	_label = _make_label(self)
	_select_label_color()
	item_list = ColorRows.new()
	item_list.name = "Items"
	item_list.position = Vector2(0, ROW_HEIGHT)
	item_list.size = Vector2(360, item_count * ROW_HEIGHT)
	item_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item_list.z_index = 50
	item_list.set("atlas", artwork)
	add_child(item_list)
	for index in item_count:
		var item := AtlasButton.new()
		item.name = "Item%d" % index
		item.setup(artwork, [-1, -1, 111], Vector2(180, 22 + index * ROW_HEIGHT))
		item.pressed.connect(_choose.bind(index))
		item.mouse_entered.connect(_describe_item.bind(index, item))
		item.mouse_exited.connect(hover_description.emit.bind("", Rect2()))
		item_list.add_child(item)
		var label := _make_label(item)
		_set_name(label, index)
		label.add_theme_color_override("font_color", _colors[index])
		_item_labels.append(label)
	item_list.hide()
	select(item_count - 1)


func _make_label(parent: Control) -> Label:
	var label := Label.new()
	label.position = Vector2.ZERO
	label.size = Vector2(360, 45)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", _font)
	label.add_theme_font_size_override("font_size", 28)
	parent.add_child(label)
	return label


func select(index: int) -> void:
	if index < 0 or index >= item_count:
		return
	selected = index
	text = palette_name(index, _names[index])
	if _label != null:
		_set_name(_label, index)
		_select_label_color()


func set_item_color(index: int, color: Color) -> void:
	if index < 0 or index >= _colors.size():
		return
	_colors[index] = color
	if index < _item_labels.size():
		_item_labels[index].add_theme_color_override("font_color", color)
	_select_label_color()


func _select_label_color() -> void:
	if _label != null and selected >= 0 and selected < _colors.size():
		_label.add_theme_color_override("font_color", _colors[selected])


func _toggle_list() -> void:
	item_list.visible = not item_list.visible


func close() -> void:
	item_list.hide()


func _choose(index: int) -> void:
	select(index)
	close()
	item_selected.emit(index)


func _describe_item(index: int, item: Control) -> void:
	hover_description.emit(palette_name(index, _names[index]), item.get_global_rect())


func _input(event: InputEvent) -> void:
	if item_list == null or not item_list.visible:
		return
	var cancel: bool = InputEvents.is_cancel(event)
	var outside: bool = event is InputEventMouseButton and event.pressed \
		and not get_global_rect().has_point(event.position) and not item_list.get_global_rect().has_point(event.position)
	if cancel or outside:
		close()
		get_viewport().set_input_as_handled()

static func palette_name(index: int, source: String) -> String:
	return UiLocale.text("config.font_color.%d" % (index + 1), source)


func _set_name(label: Label, index: int) -> void:
	var translated := palette_name(index, _names[index])
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if translated != _names[index] else TextServer.OVERRUN_NO_TRIMMING
	label.text = translated
