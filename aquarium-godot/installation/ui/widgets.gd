extends RefCounted
## The installer's buttons, each with the original art and behaviour it comes from (ORIGINS.md):
## big     checkwindowbutton YES pill: grey, fading to pink when focused (STEADY)
## small   the same pill at 0.62 for the other actions inside the sheet (Choose folder, Cancel, Retry)
## light   CONFIG's "Restore default settings" pill: white with pink letters, fading to pink (STEADY); it
##         lives off the white sheet, as in CONFIG's tab bar (Skip over the prologue)
## system  the system bar's tab: white with pink letters, pulse (PULSE)
## language  lang.png: pink when chosen, white otherwise, pulse (PULSE), at CONFIG's own size
## check   checkwindowbutton's box with a label after it, pulse (PULSE)

const PillButton := preload("res://installation/ui/pill_button.gd")
const CheckOption := preload("res://installation/ui/check_option.gd")
const Art := preload("res://installation/ui/installer_art.gd")

const TOUCH := 48.0 # smallest target, in design pixels (≥ 48 physical px at 1920x1080 and above)


static func big(text: String) -> PillButton:
	var button := PillButton.new()
	button.look = PillButton.Look.STEADY
	button.text_style = "big"
	button.padding = 64.0
	button.min_width = 300.0
	button.art = Art.cell("pill_big", 0, 2)
	button.focus_art = Art.cell("pill_big", 1, 2)
	button.cap = 44.0
	button.disabled_look = PillButton.DisabledLook.FADE
	button.text = text
	return button


static func small(text: String) -> PillButton:
	var button := PillButton.new()
	button.look = PillButton.Look.STEADY
	button.text_style = "small"
	button.padding = 34.0
	button.min_width = 200.0
	button.art_scale = 0.62
	button.art = Art.cell("pill_big", 0, 2)
	button.focus_art = Art.cell("pill_big", 1, 2)
	button.cap = 44.0
	button.disabled_look = PillButton.DisabledLook.FADE
	button.hit_margin = 2.0
	button.text = text
	return button


static func light(text: String) -> PillButton:
	var button := PillButton.new()
	button.look = PillButton.Look.STEADY
	button.text_style = "light"
	button.padding = 30.0
	button.min_width = 196.0
	button.art = Art.cell("pill_action", 0, 2)
	button.focus_art = Art.cell("pill_action", 1, 2)
	button.plain_fill = Color.WHITE
	button.cap = 22.0
	button.hit_margin = (TOUCH - 44.0) / 2.0 + 4.0
	button.text = text
	return button


static func system(text: String) -> PillButton:
	var button := PillButton.new()
	button.look = PillButton.Look.PULSE
	button.text_style = "system"
	button.padding = 24.0
	button.min_width = 120.0
	button.art = Art.texture("pill_system")
	button.plain_fill = Color.WHITE
	button.cap = 16.0
	button.hit_margin = 4.0
	button.text = "" if button.art != null else text # the art carries the word, as the original's tabs do
	return button


## `code`: "jp" or "en", the language the pill names.
static func language(code: String) -> PillButton:
	var button := PillButton.new()
	button.look = PillButton.Look.PULSE
	button.name = "Japanese" if code == "jp" else "English"
	button.set_meta("code", code)
	set_chosen(button, false)
	return button


static func set_chosen(button: PillButton, chosen: bool) -> void:
	var code: String = button.get_meta("code")
	button.art = Art.region("lang", Art.LANG_RECTS[code + ("_chosen" if chosen else "_other")])
	button.set_meta("chosen", chosen)
	if button.art == null: # plain look: the names drawn on flat pills
		button.text_style = "light"
		button.padding = 60.0
		button.plain_fill = Color("F587AA") if chosen else Color.WHITE
		button.text = "日本語" if code == "jp" else "English"


static func check(text: String) -> CheckOption:
	var option := CheckOption.new()
	option.text = text
	return option
