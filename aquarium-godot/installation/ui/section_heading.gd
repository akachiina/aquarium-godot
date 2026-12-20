extends VBoxContainer
## A heading as CONFIG draws them: the anchor bullet, the title in pink and a 2 px pale rule across the
## column. English shows the title alone ("UI Settings"); Japanese adds the English words, small, right
## after it ("表示  Screen Display"), on the same baseline side.

const Art := preload("res://installation/ui/installer_art.gd")
const Theme_ := preload("res://installation/ui/port_theme.gd")
const ConfigText := preload("res://installation/ui/config_text.gd")

var _row := HBoxContainer.new()
var _bullet := TextureRect.new()
var _title := ConfigText.new()
var _caption := ConfigText.new()


func _init() -> void:
	add_theme_constant_override(&"separation", 10)
	var row := _row
	row.add_theme_constant_override(&"separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(row)
	_bullet.texture = Art.texture("bullet")
	_bullet.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	_bullet.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_bullet)
	_title.style = "heading"
	_title.rivals_width = false
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_title)
	_caption.style = "caption"
	_caption.size_flags_vertical = Control.SIZE_SHRINK_END
	row.add_child(_caption)
	var rule := ColorRect.new()
	rule.color = Theme_.HAIRLINE
	rule.custom_minimum_size = Vector2(0, 2)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rule)


## `english` is the English title; `japanese` its translation, shown as the title in Japanese.
func set_texts(english: String, japanese: String, language: String) -> void:
	_title.language = language
	_caption.language = language
	_title.text = japanese if language == "jp" else english
	_caption.text = english if language == "jp" else ""
	_caption.visible = language == "jp"
	# both languages' room, so that changing language moves nothing
	_title.rivals = {"en": english, "jp": japanese}
	# the row keeps the width of the wider language too (Japanese adds the English caption)
	var lead := _bullet.texture.get_width() + 14.0
	var in_english := lead + _title.measure(english, "en").x
	var in_japanese := lead + _title.measure(japanese, "jp").x + 14.0 + _caption.measure(english, "jp").x
	_row.custom_minimum_size.x = ceilf(maxf(in_english, in_japanese))



## Draws the title in other looks per language (see ConfigText.look_override). Call before set_texts, which
## measures the row with them.
func set_title_looks(looks: Dictionary) -> void:
	_title.look_override = looks
