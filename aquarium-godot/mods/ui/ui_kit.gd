extends RefCounted
## Theme for live, translatable text. The host may supply the installed menu font.

const InstallerTheme := preload("res://installation/ui/port_theme.gd")
const Widgets := preload("res://installation/ui/widgets.gd")
const Pill := preload("res://installation/ui/pill_button.gd")
const ConfigText := preload("res://installation/ui/config_text.gd")
const Section := preload("res://installation/ui/section_heading.gd")
const UiBases := preload("res://presentation/ui_bases.gd")
const UiType := preload("res://presentation/ui_type.gd")
const PlateGlow := preload("res://presentation/plate_glow.gd")
const DialogButton := preload("res://presentation/dialog_button_style.gd")
const ConfirmPlate := preload("res://mods/ui/confirmation_plate.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Backdrop := preload("res://installation/ui/wave_backdrop.gd")
const CONFIG_TITLED_AREA := Rect2(28, 19, 194, 66)
const CONFIG_TILE_OFFSET := Vector2(220, 0)

const PINK := Color("#f283aa")
const ROSE := Color("#b14370")
const BLUSH := Color("#fbe4ec")
const SKY := Color("#b3e2f6")
const INK := Color("#423940")
const LABEL_PINK := Color("#F587AA") # ink of the original tab labels
const CONFIRM_INK := Color("#FCFAF8") # ink of the original YES / NO
const CONFIRM_SIZE := Vector2(280, 81)
const DIALOG_SIZE := Vector2i(840, 380)

## Pills on the game's own plates: footer = CONFIG's "Restore default settings" (white, pink with focus, the
## option role); otherwise the confirmation window's YES at the installer's 0.62 (grey, pink with focus).
const PLATE_PILLS := {
	true: {"normal": "restorepill.white", "focus": "restorepill.pink", "scale": 1.0, "cap": 17.0,
		"role": "option", "ink": Color("#F587AA"), "focus_ink": Color.WHITE},
	false: {"normal": "confirm.gray", "focus": "confirm.pink", "scale": 0.62, "cap": 36.0,
		"role": "display", "ink": Color("#FCFAF8"), "focus_ink": Color("#FCFAF8")},
}
## Tabs on original plates (see ui_bases.gd and ui_type.gd): plate per state, size, baseline, role, side padding.
const PLATE_TABS := {
	false: {"selected": "tab.selected", "normal": "tab.idle", "size": Vector2(148, 68), "baseline": 44.0,
		"role": "tab", "pad": 8.0},
	true: {"selected": "sysbtn.white", "normal": "sysbtn.white", "size": Vector2(120, 46), "baseline": 32.0,
		"role": "system", "pad": 6.0},
}

## Use the installed CONFIG artwork without its baked title on host mod pages.
static func add_menu_backdrop(parent: Control) -> void:
	var installed := Assets.ui_image(Assets.PATHS["config.background"])
	if installed != null and installed.get_size() == Vector2(1920, 1080):
		var bg := TextureRect.new()
		bg.texture = installed
		bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		bg.name = "MenuBackdrop"
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(bg)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		# CONFIG is baked into the installed sheet. Sample a clean repeat of the
		# same pink/dot pattern before drawing the live MOD MENU title.
		var clean := AtlasTexture.new()
		clean.atlas = installed
		clean.region = Rect2(CONFIG_TITLED_AREA.position + CONFIG_TILE_OFFSET, CONFIG_TITLED_AREA.size)
		clean.filter_clip = true
		var title_backdrop := TextureRect.new()
		title_backdrop.name = "TitleBackdrop"
		title_backdrop.texture = clean
		title_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		title_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg.add_child(title_backdrop)
		title_backdrop.anchor_left = CONFIG_TITLED_AREA.position.x / 1920.0
		title_backdrop.anchor_right = CONFIG_TITLED_AREA.end.x / 1920.0
		title_backdrop.anchor_top = CONFIG_TITLED_AREA.position.y / 1080.0
		title_backdrop.anchor_bottom = CONFIG_TITLED_AREA.end.y / 1080.0
	else:
		var bg := Backdrop.new()
		bg.name = "MenuBackdrop"
		bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		parent.add_child(bg)
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		# Keep the procedural fallback when the player's CONFIG art is absent.
		(bg.material as ShaderMaterial).set_shader_parameter("band_a", Color("#b5e1f5"))
		(bg.material as ShaderMaterial).set_shader_parameter("band_b", Color("#f6b8d1"))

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
	_style_selectors(result)
	return result

static func _style_selectors(theme: Theme) -> void:
	var neutral := plate(Color.WHITE, 21, LABEL_PINK, 2)
	neutral.content_margin_left = 18
	neutral.content_margin_right = 18
	neutral.content_margin_top = 4
	neutral.content_margin_bottom = 4
	for state in ["normal", "disabled"]:
		theme.set_stylebox(state, "OptionButton", neutral)
	var highlight := neutral.duplicate() as StyleBoxFlat
	highlight.bg_color = BLUSH
	for state in ["hover", "pressed", "hover_pressed"]:
		theme.set_stylebox(state, "OptionButton", highlight)
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		theme.set_color(state, "OptionButton", INK)
	theme.set_font_size("font_size", "OptionButton", 23)
	var arrow := Image.new()
	arrow.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="10"><path d="M1 1h14L8 9Z" fill="#F587AA"/></svg>')
	theme.set_icon("arrow", "OptionButton", ImageTexture.create_from_image(arrow))
	theme.set_constant("arrow_margin", "OptionButton", 16)
	var plate_box := plate(Color.WHITE, 12, LABEL_PINK, 2)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		plate_box.set_content_margin(side, 8)
	theme.set_stylebox("panel", "PopupMenu", plate_box)
	theme.set_stylebox("hover", "PopupMenu", plate(SKY, 8))
	theme.set_color("font_color", "PopupMenu", INK)
	theme.set_color("font_hover_color", "PopupMenu", INK)
	theme.set_color("font_disabled_color", "PopupMenu", Color("#756d72"))
	theme.set_font_size("font_size", "PopupMenu", 23)
	theme.set_constant("v_separation", "PopupMenu", 14)
	# Use the prototype's dark ink and pink mark instead of Godot's pale
	# radio icons (which disappear on a light popup).
	for icon in ["radio_checked", "radio_unchecked"]:
		var glyph := Image.new()
		var fill := "#B14370" if icon == "radio_checked" else "none"
		glyph.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16"><circle cx="8" cy="8" r="5" fill="%s" stroke="#B14370" stroke-width="2"/></svg>' % fill)
		theme.set_icon(icon, "PopupMenu", ImageTexture.create_from_image(glyph))


static func notice(title: String, caption: String, font: Font = null) -> AcceptDialog:
	var dialog := AcceptDialog.new()
	dialog.title = title
	dialog.dialog_text = caption
	dialog.dialog_autowrap = true
	dialog.borderless = true
	dialog.transparent_bg = true
	dialog.exclusive = true
	dialog.theme = make_theme(font)
	dialog.min_size = Vector2i(840, 300)
	dialog.max_size = Vector2i(840, 0)
	var margins := Rect2(54, 35, 54, 32)
	var installed := UiBases.stylebox("dialog.frame", margins)
	var frame: StyleBox = installed
	if installed != null:
		installed.region_rect = Rect2(60, 32, 720, 316)
	else:
		frame = plate(Color.WHITE, 16, LABEL_PINK, 4)
		frame.content_margin_left = margins.position.x
		frame.content_margin_right = margins.size.x
		frame.content_margin_top = margins.position.y
		frame.content_margin_bottom = margins.size.y
	dialog.add_theme_stylebox_override("panel", frame)
	dialog.add_theme_constant_override("buttons_min_width", DialogButton.SIZE.x)
	dialog.add_theme_constant_override("buttons_min_height", DialogButton.SIZE.y)
	dialog.add_theme_constant_override("buttons_separation", 18)
	DialogButton.apply(dialog.get_ok_button())
	var label := dialog.get_label()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", INK)
	return dialog


static func confirmation(title: String, caption: String, font: Font = null) -> ConfirmationDialog:
	var dialog := ConfirmationDialog.new()
	dialog.title = title
	dialog.dialog_text = caption
	dialog.theme = make_theme(font)
	dialog.visibility_changed.connect(func():
		if dialog.visible:
			dialog.get_cancel_button().grab_focus.call_deferred())
	if plates(["dialog.frame", "confirm.pink", "confirm.gray"]):
		_plate_dialog(dialog)
	return dialog

## True when every listed base can be made from the installed game (ui_bases.gd). The kit then draws the
## original look: the game's own plates with live text in the measured roles (ui_type.gd). Without the game,
## or when a recipe refuses an atlas, each component keeps its procedural look.
static func plates(ids: Array) -> bool:
	for id: String in ids:
		if not UiBases.available(id) or UiBases.texture(id) == null:
			return false
	return true

## The installed game's look for the confirmation window (checkwindow05 + checkwindowbutton): the frame with
## its text removed, the question in the heading role, YES / NO on the grey plate that turns pink with focus.
## The window draws no title bar, as in the original; `title` stays the window's accessible title.
static func _plate_dialog(dialog: ConfirmationDialog) -> void:
	dialog.borderless = true
	dialog.exclusive = true
	dialog.transparent_bg = true
	dialog.min_size = DIALOG_SIZE
	dialog.max_size = Vector2i(DIALOG_SIZE.x, 0)
	dialog.dialog_autowrap = true
	# frame: opaque box from (80, 52) to (759, 327) inside 840 x 380; the question's baseline sits at 124
	dialog.add_theme_stylebox_override("panel", UiBases.stylebox("dialog.frame", Rect2(120, 69, 120, 105)))
	dialog.add_theme_constant_override("buttons_separation", 24)
	# AcceptDialog sets these on every resize; overriding a child minimum alone does not stick.
	dialog.add_theme_constant_override("buttons_min_width", int(CONFIRM_SIZE.x))
	dialog.add_theme_constant_override("buttons_min_height", int(CONFIRM_SIZE.y))
	var label := dialog.get_label()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", UiType.font("heading"))
	label.add_theme_font_size_override("font_size", UiType.size("heading"))
	label.add_theme_color_override("font_color", LABEL_PINK)
	var yes := dialog.get_ok_button()
	var no := dialog.get_cancel_button()
	# The original places YES on the left. Keep the native buttons/signals,
	# but don't inherit Godot's platform-dependent OK/Cancel order.
	var row := yes.get_parent() as Container
	row.layout_direction = Control.LAYOUT_DIRECTION_LTR
	if yes.get_index() > no.get_index():
		var right := yes.get_index()
		row.move_child(yes, no.get_index())
		row.move_child(no, right)
	for button: Button in [yes, no]:
		_plate_confirm_button(button)
		var other := no if button == yes else yes
		var across := button.get_path_to(other)
		button.focus_next = across
		button.focus_previous = across
		button.focus_neighbor_left = across
		button.focus_neighbor_right = across
		button.focus_neighbor_top = ^"."
		button.focus_neighbor_bottom = ^"."
	dialog.add_child(DialogCancel.new())
	dialog.about_to_popup.connect(_fit_question.bind(dialog))


class DialogCancel extends Node:
	const Events := preload("res://presentation/input_events.gd")

	func _input(event: InputEvent) -> void:
		var dialog := get_parent() as ConfirmationDialog
		if dialog.visible and Events.is_cancel(event):
			dialog.set_input_as_handled()
			dialog.get_cancel_button().pressed.emit()

## The original asks short questions at the heading size; longer messages (warnings) step down so that they keep
## to four lines in the frame's text room.
static func _fit_question(dialog: ConfirmationDialog) -> void:
	var label := dialog.get_label()
	var room := float(DIALOG_SIZE.x - 240)
	var font := UiType.font("heading")
	var font_size := UiType.size("heading")
	while font_size > 26:
		var lines := ceilf(font.get_string_size(dialog.dialog_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x / room)
		if lines <= (2.0 if font_size == UiType.size("heading") else 3.5):
			break
		font_size -= 2
	label.add_theme_font_size_override("font_size", font_size)
	for button: Button in [dialog.get_ok_button(), dialog.get_cancel_button()]:
		_fit_confirm_caption(button)

static func _plate_confirm_button(control: Button) -> void:
	control.set_meta(&"plate_confirm", true)
	control.custom_minimum_size = CONFIRM_SIZE
	var idle := UiBases.stylebox("confirm.gray", Rect2(36, 0, 36, 0))
	var lit := UiBases.stylebox("confirm.pink", Rect2(36, 0, 36, 0))
	# Keep Godot's button text/focus handling. A child draws the plates
	# behind its text so the losing button can fade out smoothly too.
	var spacing := idle.duplicate() as StyleBoxTexture
	spacing.modulate_color.a = 0.0
	for state in ["normal", "hover", "disabled", "pressed", "hover_pressed", "focus"]:
		control.add_theme_stylebox_override(state, spacing)
	var appearance := ConfirmPlate.new()
	appearance.idle = idle
	appearance.lit = lit
	control.add_child(appearance)
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		control.add_theme_color_override(state, CONFIRM_INK)
	control.add_theme_color_override("font_disabled_color", Color(CONFIRM_INK, 0.6))
	_fit_confirm_caption(control)
	control.mouse_entered.connect(func():
		if not control.disabled and control.focus_mode != Control.FOCUS_NONE:
			control.grab_focus())

## Refits YES / NO captions after a change of text (the dialog's ok_button_text / cancel_button_text).
static func _fit_confirm_caption(control: Button) -> void:
	UiType.apply(control, "display", CONFIRM_SIZE.x - 2.0 * 36.0)


static func heading(caption: String, size := 38) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", PINK)
	if faithful():
		label.add_theme_font_override("font", UiType.font("heading"))
	return label

static func button(caption: String, action: Callable, sound: Callable) -> Button:
	var control := Button.new()
	control.text = caption
	control.custom_minimum_size.y = 60
	PlateGlow.attach(control)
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
	if faithful():
		var look := {"font": UiType.font("display"), "size": 44} # 30 px cap ink, measured against CONFIG
		label.look_override = {"en": look, "jp": look}
	label.text = caption
	return label

static func section(caption: String) -> Section:
	var heading := Section.new()
	if faithful():
		var look := {"font": UiType.font("heading"), "size": UiType.size("heading")}
		heading.set_title_looks({"en": look, "jp": look})
		heading.add_theme_constant_override("separation", 8)
	heading.set_texts(caption, caption, "en")
	return heading

## The installed game's look is there (its tab plates can be made): titles and headings take the measured roles.
static func faithful() -> bool:
	return plates([PLATE_TABS[false].selected, PLATE_TABS[false].normal])

static func pill(caption: String, action: Callable, sound: Callable, footer := false) -> Pill:
	var control := Widgets.light(caption) if footer else Widgets.small(caption)
	control.accessibility_name = caption
	var spec: Dictionary = PLATE_PILLS[footer]
	if plates([spec.normal, spec.focus]):
		control.art = UiBases.texture(spec.normal)
		control.focus_art = UiBases.texture(spec.focus)
		control.art_scale = spec.scale
		control.cap = spec.cap
		control.hit_margin = maxf(0.0, (Widgets.TOUCH - control.art.get_height() * spec.scale) / 2.0) + 2.0
		control.type_role = {"font": UiType.font(spec.role), "size": roundi(UiType.size(spec.role) * spec.scale),
			"color": spec.ink, "focus_color": spec.focus_ink}
		control.set_meta(&"plate_pill", true)
	control.pressed.connect(func():
		if sound.is_valid(): sound.call("select")
		if action.is_valid(): action.call())
	control.focus_entered.connect(func():
		if sound.is_valid() and not control.disabled: sound.call("cursor"))
	return control

## CONFIG-shaped tabs with live labels. Text is baked into the original atlas, so when the installed game is
## there the tab uses its own plate with the label removed (ui_bases.gd) and draws the caption in the measured
## role (ui_type.gd); otherwise it draws the same top-rounded silhouette procedurally.
static func tab(caption: String, action: Callable, sound: Callable, selected := false, footer := false) -> Button:
	var control := button(caption, action, sound)
	control.set_meta(&"footer_tab", footer)
	var spec: Dictionary = PLATE_TABS[footer]
	if UiBases.available(spec.selected) and UiBases.available(spec.normal) and UiBases.texture(spec.selected) != null \
			and UiBases.texture(spec.normal) != null:
		control.set_meta(&"plate_tab", true)
		control.custom_minimum_size = spec.size
		var fitted := _fit_tab_caption(control, spec)
		control.set_meta(&"plate_margins", fitted.margins)
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			control.add_theme_color_override(state, LABEL_PINK)
		control.add_theme_color_override("font_disabled_color", Color("#F9C3D4"))
		set_tab_selected(control, selected)
		return control
	control.custom_minimum_size = Vector2(153 if footer else 163, 46 if footer else 72)
	control.add_theme_font_override("font", InstallerTheme.display(600))
	control.add_theme_font_size_override("font_size", 23 if footer else 25)
	set_tab_selected(control, selected)
	return control

## A new caption for a tab: refits it to its plate (plate tabs) or just sets it.
static func set_tab_caption(control: Button, caption: String) -> void:
	control.text = caption
	control.accessibility_name = caption
	if control.get_meta(&"plate_tab", false):
		var spec: Dictionary = PLATE_TABS[bool(control.get_meta(&"footer_tab", false))]
		var fitted := _fit_tab_caption(control, spec)
		control.set_meta(&"plate_margins", fitted.margins)
		set_tab_selected(control, bool(control.get_meta(&"tab_selected", false)))

static func _fit_tab_caption(control: Button, spec: Dictionary) -> Dictionary:
	var room: float = spec.size.x - 2.0 * spec.pad
	if control.get_meta(&"footer_tab", false):
		# The system plate keeps its corner caps; add a little room for translated actions.
		var width: float = UiType.font(spec.role).get_string_size(control.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		control.custom_minimum_size.x = clampf(ceilf(width + spec.pad * 2.0), spec.size.x, 204.0)
		room = control.custom_minimum_size.x - 2.0 * spec.pad
	var fitted := UiType.fit(spec.role, control.text, room)
	# Do not render readable words as a tiny line when a localization is long.
	var font: Font = fitted.font
	var size_px := maxi(fitted.size, 17)
	control.add_theme_font_override("font", font)
	control.add_theme_font_size_override("font_size", size_px)
	control.clip_text = true
	control.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var overflow := font.get_string_size(control.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x > room
	var wraps := false
	if overflow and not control.get_meta(&"footer_tab", false):
		var paragraph := TextParagraph.new()
		paragraph.width = room
		paragraph.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		paragraph.add_string(control.text, font, size_px)
		wraps = paragraph.get_line_count() <= 2
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wraps else TextServer.AUTOWRAP_OFF
	control.tooltip_text = control.text if overflow and not wraps else ""
	control.accessibility_name = control.text
	var margins := Vector2(4.0, 0.0) if wraps else UiType.baseline_margins(font, size_px, spec.size.y, spec.baseline)
	return {"margins": margins}


static func set_tab_selected(control: Button, selected: bool) -> void:
	control.set_meta(&"tab_selected", selected)
	var footer := bool(control.get_meta(&"footer_tab", false))
	if control.get_meta(&"plate_tab", false):
		var spec: Dictionary = PLATE_TABS[footer]
		var margins: Vector2 = control.get_meta(&"plate_margins")
		var box := UiBases.stylebox(spec.selected if selected else spec.normal,
			Rect2(spec.pad, margins.x, spec.pad, margins.y))
		var glow := control.get_node_or_null(^"PlateGlow") as PlateGlow
		if glow != null:
			glow.set_plate(box)
		return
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
