extends Control
## Development scene for the installer's components (not shipped to players). `show_states` draws every
## button kind in each state, headings and text styles, beside nothing else; otherwise it shows the real
## INSTALL MENU with a sample folder. tests/installer_gallery.gd renders it in both languages and several
## window shapes.

const Theme_ := preload("res://installation/ui/port_theme.gd")
const Backdrop := preload("res://installation/ui/wave_backdrop.gd")
const Widgets := preload("res://installation/ui/widgets.gd")
const Heading := preload("res://installation/ui/section_heading.gd")
const ConfigText := preload("res://installation/ui/config_text.gd")
const Strings := preload("res://installation/ui/port_strings.gd")
const Sheet := preload("res://installation/ui/sheet.gd")
const SCREEN := "res://installation/install_screen.tscn"

var language := "en"
var show_states := false
var sample := {"state": "ok", "count": 14, "need": 3 * 1073741824 + 322122547, "have": 41 * 1073741824}
var sample_folder := "~/Games/Aquarium"
var screen: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if show_states:
		_states()
		return
	screen = load(SCREEN).instantiate()
	screen.animate = false
	screen.setup("user://game", "", language)
	screen.welcome_available = true # shown in the gallery as it will be once the prologue exists
	add_child(screen)
	screen.preview(sample_folder, sample)


func _states() -> void:
	var strings := Strings.new(language)
	var backdrop := Backdrop.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var sheet := Sheet.new()
	sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(sheet)
	var title := ConfigText.new()
	title.style = "title"
	title.text = "INSTALL MENU"
	title.position = Vector2(46, 18)
	add_child(title)
	var inner := MarginContainer.new()
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		inner.add_theme_constant_override("margin_" + side, 96)
	inner.add_theme_constant_override("margin_top", 134)
	inner.add_theme_constant_override("margin_bottom", 90)
	add_child(inner)
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 26)
	inner.add_child(column)
	var heading := Heading.new()
	heading.set_texts("Button states", "ボタンの状態", language)
	column.add_child(heading)
	for state: String in ["normal", "focus", "disabled"]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 34)
		var name := ConfigText.new()
		name.language = language
		name.text = state
		name.custom_minimum_size = Vector2(150, 0)
		name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(name)
		var buttons: Array = [Widgets.big(strings.t("INSTALL")), Widgets.small(strings.t("Choose folder…")),
			Widgets.system("EXIT"), Widgets.light("Skip ▸▸"), Widgets.language("jp"), Widgets.language("en"), Widgets.check(strings.t("Show a welcome scene while installing"))]
		Widgets.set_chosen(buttons[5], true)
		for button: Control in buttons:
			button.language = language
			button.focus_mode = Control.FOCUS_NONE
			button.set_process(false)
			if state == "focus":
				button.force_lit = true
				button.show_state(8)
			elif state == "disabled":
				button.set_enabled(false)
			row.add_child(button)
		column.add_child(row)
	for style: String in ["label", "body", "status", "error", "muted"]:
		var sample_text := ConfigText.new()
		sample_text.language = language
		sample_text.style = style
		sample_text.text = "%s — %s" % [style, strings.t("Found it! Aquarium.exe and %d archives · %s free") % [14, "4.0 GB"]]
		column.add_child(sample_text)
