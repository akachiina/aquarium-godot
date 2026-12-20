extends RefCounted
## Theme for live, translatable text. The host may supply the installed menu font.

const InstallerTheme := preload("res://installation/ui/port_theme.gd")
const Widgets := preload("res://installation/ui/widgets.gd")
const Pill := preload("res://installation/ui/pill_button.gd")
const ConfigText := preload("res://installation/ui/config_text.gd")
const Section := preload("res://installation/ui/section_heading.gd")

const PINK := Color("#f283aa")
const ROSE := Color("#b14370")
const BLUSH := Color("#fbe4ec")
const SKY := Color("#b3e2f6")
const INK := Color("#423940")

static func plate(fill: Color, radius: int, outline := Color.TRANSPARENT, width := 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = outline
	box.set_border_width_all(width)
	box.set_corner_radius_all(radius)
	box.content_margin_left = 22
	box.content_margin_right = 22
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	return box

static func make_theme(font: Font = null) -> Theme:
	var result := Theme.new()
	result.default_font = font if font != null else InstallerTheme.text()
	result.default_font_size = 26
	result.set_color("font_color", "Label", INK)
	result.set_color("font_color", "Button", ROSE)
	result.set_color("font_hover_color", "Button", ROSE)
	result.set_color("font_focus_color", "Button", ROSE)
	result.set_color("font_pressed_color", "Button", Color.WHITE)
	result.set_stylebox("normal", "Button", plate(Color.WHITE, 28, PINK, 2))
	result.set_stylebox("hover", "Button", plate(BLUSH, 28, PINK, 3))
	result.set_stylebox("pressed", "Button", plate(ROSE, 28))
	result.set_stylebox("disabled", "Button", plate(Color("#eeeeee"), 28))
	result.set_color("font_disabled_color", "Button", Color("#756d72"))
	result.set_type_variation("SelectedModButton", "Button")
	result.set_stylebox("normal", "SelectedModButton", plate(PINK, 28))
	result.set_stylebox("hover", "SelectedModButton", plate(ROSE, 28))
	for state in ["font_color", "font_hover_color", "font_focus_color"]:
		result.set_color(state, "SelectedModButton", Color.WHITE)
	var ring := plate(Color.TRANSPARENT, 28, Color("#479ac4"), 3)
	ring.draw_center = false
	result.set_stylebox("focus", "Button", ring)
	result.set_stylebox("slider", "HSlider", plate(BLUSH, 5))
	result.set_stylebox("grabber_area", "HSlider", plate(PINK, 5))
	result.set_stylebox("grabber_area_highlight", "HSlider", plate(ROSE, 5))
	var handle := Image.new()
	handle.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="10" fill="#f283aa" stroke="#fff" stroke-width="2"/></svg>')
	var grabber := ImageTexture.create_from_image(handle)
	for state in ["grabber", "grabber_highlight", "grabber_disabled"]:
		result.set_icon(state, "HSlider", grabber)
	result.set_stylebox("panel", "ItemList", plate(Color.WHITE, 15, BLUSH, 2))
	result.set_stylebox("selected", "ItemList", plate(BLUSH, 9))
	result.set_stylebox("selected_focus", "ItemList", plate(BLUSH, 9, ROSE, 2))
	result.set_color("font_color", "ItemList", INK)
	result.set_color("font_selected_color", "ItemList", ROSE)
	return result

static func confirmation(title: String, caption: String, font: Font = null) -> ConfirmationDialog:
	var dialog := ConfirmationDialog.new()
	dialog.title = title
	dialog.dialog_text = caption
	dialog.theme = make_theme(font)
	dialog.visibility_changed.connect(func():
		if dialog.visible:
			dialog.get_cancel_button().grab_focus.call_deferred())
	return dialog


static func heading(caption: String, size := 38) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", PINK)
	return label

static func button(caption: String, action: Callable, sound: Callable) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size.y = 60
	control.pressed.connect(func():
		if sound.is_valid(): sound.call("select")
		if action.is_valid(): action.call())
	control.mouse_entered.connect(func():
		if sound.is_valid() and not control.disabled: sound.call("cursor"))
	control.focus_entered.connect(func():
		if sound.is_valid() and not control.disabled and not control.is_hovered(): sound.call("cursor"))
	return control

## Reuse the INSTALL MENU typography, nine-sliced pills and feedback.
static func title(caption: String) -> ConfigText:
	var label := ConfigText.new()
	label.style = "title"
	label.text = caption
	return label

static func section(caption: String) -> Section:
	var heading := Section.new()
	heading.set_texts(caption, caption, "en")
	return heading

static func pill(caption: String, action: Callable, sound: Callable, footer := false) -> Pill:
	var control := Widgets.light(caption) if footer else Widgets.small(caption)
	control.accessibility_name = caption
	control.pressed.connect(func():
		if sound.is_valid(): sound.call("select")
		if action.is_valid(): action.call())
	control.focus_entered.connect(func():
		if sound.is_valid() and not control.disabled: sound.call("cursor"))
	return control

## CONFIG-shaped tabs with live labels. Text is baked into the original atlas;
## these draw the same top-rounded silhouette without baking new captions.
static func tab(caption: String, action: Callable, sound: Callable, selected := false, footer := false) -> Button:
	var control := button(caption, action, sound)
	control.custom_minimum_size = Vector2(153 if footer else 163, 46 if footer else 72)
	control.add_theme_font_override("font", InstallerTheme.display(600))
	control.add_theme_font_size_override("font_size", 23 if footer else 25)
	control.set_meta(&"footer_tab", footer)
	set_tab_selected(control, selected)
	return control

static func set_tab_selected(control: Button, selected: bool) -> void:
	var footer := bool(control.get_meta(&"footer_tab", false))
	var base := Color.WHITE if selected or footer else Color("#fce4ed")
	for state in ["normal", "hover", "pressed", "focus"]:
		var shade := base
		if state == "hover":
			shade = Color("#fff5f8") if selected else Color("#ffd3e2")
		elif state == "pressed":
			shade = PINK
		var box := plate(shade, 0)
		box.corner_radius_top_left = 19
		box.corner_radius_top_right = 19
		if state == "focus":
			box.draw_center = false
			box.border_color = ROSE
			box.set_border_width_all(2)
			box.border_width_bottom = 0
		control.add_theme_stylebox_override(state, box)
	for state in ["font_color", "font_hover_color", "font_focus_color"]:
		control.add_theme_color_override(state, Color("#e45d8e"))
