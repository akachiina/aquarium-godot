extends RefCounted
## Experimental factory API for native-style controls. The caller owns the
## returned nodes and chooses where they are displayed.
const Kit := preload("res://mods/ui/ui_kit.gd")

var _font: Font
var _sound: Callable
var _theme: Theme

func _init(font: Font = null, sound := Callable()) -> void:
	_font = font
	_sound = sound

## Apply this to a caller-owned container to style ordinary Godot controls.
func make_theme() -> Theme:
	if _theme == null:
		_theme = Kit.make_theme(_font)
	return _theme

func make_label(caption: String) -> Label:
	var label := Label.new()
	label.theme = make_theme()
	set_caption(label, caption)
	return label

func make_section(caption: String, locale := "en") -> Control:
	var section := Kit.section(caption)
	set_caption(section, caption, locale)
	return section

func make_slider() -> HSlider:
	var slider := HSlider.new()
	slider.theme = make_theme()
	slider.custom_minimum_size.y = 36
	return slider

func make_list() -> ItemList:
	var list := ItemList.new()
	list.theme = make_theme()
	return list

## The caller parents, opens and frees this native dialog. On opening,
## cancel owns the initial focus, like the host's confirmation.
func make_confirmation(title: String, caption: String, accepted := Callable(),
		canceled := Callable()) -> ConfirmationDialog:
	var dialog := Kit.confirmation(title, caption, _font)
	if accepted.is_valid():
		dialog.confirmed.connect(accepted)
	if canceled.is_valid():
		dialog.canceled.connect(canceled)
	return dialog


func make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.theme = make_theme()
	panel.add_theme_stylebox_override("panel", Kit.plate(Color.WHITE, 21))
	return panel

func make_title(caption: String, locale := "en") -> Control:
	var title := Kit.title(caption)
	set_caption(title, caption, locale)
	return title

func make_button(caption: String, action := Callable(), locale := "en") -> BaseButton:
	var button := Kit.pill(caption, action, _sound)
	button.language = _language(locale)
	return button

func make_tab(caption: String, action := Callable(), selected := false) -> Button:
	return Kit.tab(caption, action, _sound, selected)

func set_tab_selected(tab: Button, selected: bool) -> void:
	Kit.set_tab_selected(tab, selected)

func set_caption(control: Control, caption: String, locale := "en") -> bool:
	if control is Kit.ConfigText or control is Kit.Pill:
		control.language = _language(locale)
		control.text = caption
		control.accessibility_name = caption
		return true
	if control is Kit.Section:
		control.set_texts(caption, caption, _language(locale))
		control.accessibility_name = caption
		return true
	if control is Button or control is Label:
		control.text = caption
		control.accessibility_name = caption
		return true
	return false

static func _language(locale: String) -> String:
	var language := locale.to_lower().replace("-", "_").get_slice("_", 0)
	return "jp" if language in ["ja", "jp"] else "en"

## A settings-panel status, not the original story-wide system notification.
## Parent once, then replace or dismiss messages. Never captures input or focus.
func make_notice() -> Label:
	var label := make_label("")
	label.hide()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.focus_mode = Control.FOCUS_NONE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var timer := Timer.new()
	timer.name = "Lifetime"
	timer.one_shot = true
	label.add_child(timer)
	timer.timeout.connect(label.hide)
	label.set_meta(&"aquarium_notice", true)
	return label

## Zero seconds keeps the notice until dismissed or replaced.
func show_notice(label: Label, caption: String, seconds := 0.0) -> bool:
	if not is_instance_valid(label) or not label.has_meta(&"aquarium_notice") or not label.is_inside_tree():
		return false
	if seconds < 0.0 or not is_finite(seconds):
		return false
	var timer := label.get_node_or_null("Lifetime") as Timer
	if timer == null:
		return false
	timer.stop()
	set_caption(label, caption)
	label.visible = not caption.is_empty()
	if label.visible and seconds > 0.0:
		timer.start(seconds)
	return true

func dismiss_notice(label: Label) -> bool:
	return show_notice(label, "")

## The footer shares the same CONFIG tab styling and activation feedback
## as the manager. Parent it in the caller's own navigation container.
func make_footer_action(caption: String, action := Callable()) -> Button:
	return Kit.tab(caption, action, _sound, false, true)
