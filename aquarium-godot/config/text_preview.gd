extends Label
## Live sample for preferences whose normal consumer is in the novel.

const Settings := preload("res://config/settings.gd")
const Table := preload("res://config/button_table.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const LEGACY_FONTS := ["", "sans-serif", "serif", "monospace"]
const SPEEDS := ["text_speed", "auto_speed", "skip_speed"]
const SAMPLE_COLUMNS := [1, 3, 2]

var sample_color := Color("#303030")
var _settings: Settings
var _samples: Array[String] = ["", "", ""]
var _reveal: Tween
var _original_font: FontFile
var _fallback_font: Font
var _original_font_name := ""
var _font_families := PackedStringArray()


func setup(settings: Settings, root: String) -> void:
	_settings = settings
	_fallback_font = get_theme_font("font")
	_font_families = OS.get_system_fonts()
	_font_families.sort()
	_font_families.insert(0, "")
	var data := Table.new().load_table(Localized.table(root,
		str(settings.value("ui_language")), "configsamplemessage.dat"))
	if data.ok and not data.rows.is_empty():
		for index in _samples.size():
			var column: int = SAMPLE_COLUMNS[index]
			if column < data.rows[0].size():
				_samples[index] = str(data.rows[0][column]).strip_edges()
	var font_data := Table.new().load_table(root.path_join("config/fontresource.dat"))
	if font_data.ok and not font_data.rows.is_empty() and font_data.rows[0].size() >= 2:
		var filename := str(font_data.rows[0][0]).to_lower()
		var font := FontFile.new()
		if font.load_dynamic_font(root.path_join("system/" + filename)) == OK:
			_original_font = font
			_original_font_name = str(font_data.rows[0][1])


func font_name() -> String:
	var family := _font_family()
	return _original_font_name if family.is_empty() else family


func cycle_font(direction: int) -> void:
	var current := maxi(0, _font_families.find(_font_family()))
	var index := posmod(current + direction, _font_families.size())
	_settings.set_value("text_font_family", _font_families[index])


func _font_family() -> String:
	var legacy_choice := posmod(int(_settings.value("text_font")), LEGACY_FONTS.size())
	return str(_settings.value("text_font_family", LEGACY_FONTS[legacy_choice]))


func sample_font() -> Font:
	return _original_font if _original_font != null else _fallback_font


func sample_text() -> String:
	return _samples[0]


func preview(speed_option: String = "text_speed") -> void:
	if _reveal != null and _reveal.is_running():
		_reveal.kill()
	var style := StyleBoxFlat.new()
	style.bg_color = Color.WHITE
	style.border_color = Color("#f383a6")
	style.set_border_width_all(2)
	style.set_corner_radius_all(16)
	style.content_margin_left = 22
	add_theme_stylebox_override("normal", style)
	var family := _font_family()
	var base := sample_font()
	if not family.is_empty():
		var system := SystemFont.new()
		system.font_names = PackedStringArray([family])
		base = system
	var face := FontVariation.new()
	face.base_font = base
	face.variation_embolden = float(int(_settings.value("text_bold")) - 269) * 0.35
	add_theme_font_override("font", face)
	var shade := clampf(1.0 - float(int(_settings.value("text_gradient")) - 265) / 6.0, 0.0, 1.0)
	add_theme_color_override("font_color", sample_color.darkened(1.0 - shade))
	add_theme_constant_override("outline_size", maxi(0, int(_settings.value("text_outline")) - 272) * 2)
	add_theme_color_override("font_outline_color", Color(1.0, 1.0, 1.0, 0.95))
	add_theme_color_override("font_shadow_color", Color(0, 0, 0, float(int(_settings.value("text_shadow")) - 275) * 0.3))
	var index := maxi(0, SPEEDS.find(speed_option))
	text = _samples[index]
	var speed := float(_settings.value(SPEEDS[index], 50))
	if speed >= 100:
		visible_characters = -1
		return
	visible_characters = 0
	var letters_per_second := lerpf(8.0, 96.0, speed / 100.0)
	_reveal = create_tween()
	_reveal.tween_property(self, "visible_characters", text.length(), text.length() / letters_per_second)
