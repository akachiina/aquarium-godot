extends RefCounted
## Experimental factory API for native-style controls. The caller owns the
## returned nodes and chooses where they are displayed.
const Kit := preload("res://mods/ui/ui_kit.gd")
const PlateControl := preload("res://mods/ui/ui_plate_control.gd")
const ListRow := preload("res://mods/ui/mod_list_row.gd")
const Help := preload("res://mods/ui/mod_help.gd")
const TitleButton := preload("res://title/dynamic_title_button.gd")
const Art := preload("res://installation/ui/installer_art.gd")
const Panels := preload("res://story/story_panels.gd")
const Source := preload("res://presentation/image_source.gd")

var _font: Font
var _sound: Callable
var _theme: Theme
var _help_settings: Help.Settings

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
	for layer: String in Source.layers:
		if not FileAccess.file_exists(layer.path_join("system/slider.spm")):
			continue
		var atlas := Panels.load_atlas(layer, "slider", "jp")
		if atlas != null:
			var thumb := atlas.region_texture(atlas.first_page(0))
			if thumb != null:
				for state in ["grabber", "grabber_highlight", "grabber_disabled"]:
					slider.add_theme_icon_override(state, thumb)
		break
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

## A free-standing TITLE-style control. For placement in the real TITLE use
## register_title_action(); this factory never attaches to the game's screen.
func make_title_button(caption: String, subtitle := "", action := Callable()) -> BaseButton:
	var button := TitleButton.new()
	button.custom_minimum_size = Vector2(280, 110)
	button.setup_caption(Rect2(Vector2.ZERO, button.custom_minimum_size), caption, subtitle, "")
	button.set_entry_tick(30)
	button.disabled = false
	var sound := _sound
	var update := func() -> void:
		button.set_selected(not button.disabled and (button.is_hovered() or button.has_focus()))
	button.mouse_entered.connect(func() -> void:
		update.call()
		if sound.is_valid() and not button.disabled:
			sound.call("cursor"))
	button.mouse_exited.connect(update)
	button.focus_entered.connect(func() -> void:
		update.call()
		if sound.is_valid() and not button.disabled and not button.is_hovered():
			sound.call("cursor"))
	button.focus_exited.connect(update)
	button.pressed.connect(func() -> void:
		button.flash_selection()
		button._hover_animation.finished.connect(func() -> void:
			button.set_selected(false)
			update.call(), CONNECT_ONE_SHOT)
		if sound.is_valid():
			sound.call("select")
		if action.is_valid():
			action.call())
	return button


func set_title_button_caption(control: BaseButton, caption: String, subtitle := "") -> bool:
	if not is_instance_valid(control) or not control is TitleButton:
		return false
	control.set_caption(caption, subtitle)
	return true


## CONFIG by default; "save" and "extra" select the other stock tab families.
func make_tab(caption: String, action := Callable(), selected := false, family := "config") -> Button:
	if family == "save" or family == "extra":
		return _plate_control(family, caption, action, selected)
	return Kit.tab(caption, action, _sound, selected)


func make_quick_action(caption: String, action := Callable(), selected := false) -> Button:
	return _plate_control("quick", caption, action, selected)


func make_save_action(caption: String, action := Callable(), selected := false) -> Button:
	return _plate_control("save_action", caption, action, selected)


func make_option(caption: String, action := Callable(), selected := false) -> Button:
	return _plate_control("option", caption, action, selected)


func make_list_row(caption: String, action := Callable(), selected := false) -> Button:
	var sound := _sound
	var button := ListRow.new()
	button.theme = make_theme()
	set_caption(button, caption)
	button.use_installed_plates()
	button.set_selected(selected)
	button.pressed.connect(func():
		if sound.is_valid(): sound.call("select")
		if action.is_valid(): action.call())
	button.mouse_entered.connect(func():
		if sound.is_valid() and not button.disabled: sound.call("cursor"))
	button.focus_entered.connect(func():
		if sound.is_valid() and not button.disabled and not button.is_hovered(): sound.call("cursor"))
	return button


func make_checkbox(caption: String, checked := false) -> CheckBox:
	var sound := _sound
	var control := CheckBox.new()
	Kit.PlateGlow.attach(control)
	control.theme = make_theme()
	control.custom_minimum_size.y = 48
	control.button_pressed = checked
	set_caption(control, caption)
	var yes := Art.cell("checkbox", 1, 2, false)
	var no := Art.cell("checkbox", 0, 2, false)
	if yes != null and no != null:
		control.add_theme_icon_override("checked", yes)
		control.add_theme_icon_override("unchecked", no)
	control.toggled.connect(func(_checked: bool):
		if sound.is_valid(): sound.call("select"))
	return control


func make_selector() -> OptionButton:
	var sound := _sound
	var control := OptionButton.new()
	Kit.PlateGlow.attach(control)
	control.theme = make_theme()
	control.custom_minimum_size.y = 48
	control.item_selected.connect(func(_index: int):
		if sound.is_valid(): sound.call("select"))
	return control


func _plate_control(family: String, caption: String, action: Callable, selected: bool) -> Button:
	var control := PlateControl.new()
	control.setup(family, caption, action, _sound, selected)
	return control

func set_tab_selected(tab: Button, selected: bool) -> void:
	if tab is PlateControl or tab is ListRow:
		tab.set_selected(selected)
	else:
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
	if control is PlateControl:
		control.set_caption(caption)
		return true
	if control is Button and control.has_meta(&"footer_tab"):
		Kit.set_tab_caption(control, caption)
		return true
	if control is Button or control is Label:
		control.text = caption
		control.accessibility_name = caption
		return true
	return false

static func _language(locale: String) -> String:
	var language := locale.to_lower().replace("-", "_").get_slice("_", 0)
	return "jp" if language in ["ja", "jp"] else "en"

## Attach CONFIG-style contextual help to a control already parented under
## the mod's own UI surface. An empty description clears the binding.
func bind_help(surface: Control, control: Control, description: String) -> bool:
	if not is_instance_valid(surface) or not is_instance_valid(control) or not surface.is_ancestor_of(control):
		return false
	var chip: Variant = Help.for_surface(surface, _font, _help_settings)
	chip.bind_control(control, description)
	return true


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
