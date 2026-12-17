extends Control
## Reconstructs the miniature GAME preview from the PC's scene and interface art.

const Assets := preload("res://presentation/game_assets.gd")
const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const QuickConfig := preload("res://presentation/quick_config_art.gd")
const SCREEN := Vector2(1920, 1080)

var _background: Texture2D
var _layout: Layout
var _settings: Settings
var _font: Font
var _text: String
var _quick: QuickConfig
var _preview := {}


func setup(layout: Layout, settings: Settings, root: String, font: Font, text: String) -> void:
	_background = layout.sample_background
	if _background == null:
		_background = Assets.ui_image("visual/bg14a")
	_layout = layout
	_settings = settings
	_font = font
	_text = text
	_quick = QuickConfig.new(layout.rows, layout.atlases.quickconfigbar, layout.atlases.slider)


func preview_option(key: String = "", value: Variant = null) -> void:
	var next := {} if key.is_empty() else {key: value}
	if next != _preview:
		_preview = next
		queue_redraw()


func preview_value(key: String, fallback: Variant = null) -> Variant:
	return _preview.get(key, _settings.value(key, fallback))


func _draw() -> void:
	if _settings == null:
		return
	draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	if _background != null:
		var dimensions := _background.get_size()
		draw_texture_rect_region(_background, Rect2(Vector2.ZERO, SCREEN),
			Rect2((dimensions - SCREEN) * 0.5, SCREEN))
	_page("sample_portrait", 8, Vector2(960, 1110))
	var opacity := float(_settings.value("textbox_opacity")) / 100.0
	_page("messagewindow", 0, Vector2(0, 720), opacity)
	var baseline := Vector2(400, 904)
	draw_string_outline(_font, baseline, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, 5, Color.WHITE)
	draw_string(_font, baseline, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color("#303030"))
	if preview_value("option_171") == 171:
		var line_width := _font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x
		draw_line(baseline + Vector2(0, 5), baseline + Vector2(line_width, 5), Color("#303030"), 2)
	if preview_value("option_169") == 169:
		_page("messageicon", 0, Vector2(1810, 1040))
	if preview_value("option_167") == 167:
		_page("messageicon", 3, Vector2(1820, 744))
	if preview_value("option_152") == 152:
		_page("timegauge", 0, Vector2(40, 1044))
		_page("timegauge", 1, Vector2(40, 1044))
	if preview_value("option_154") == 154:
		_page("timegauge", 2, Vector2(330, 1044))
		_page("timegauge", 3, Vector2(330, 1044))
	if preview_value("option_156") == 156:
		_page("bgmname", 0, Vector2(1510, 56))
	_page("speedcontrolbar", 0, Vector2(1245, 1044))
	_page("slider", 0, Vector2(1324, 1063))
	if preview_value("quick_config_panel") == 148:
		_quick.draw_panel(self, QuickConfig.AREA.position, _settings)
	if preview_value("save_panel") == 146:
		_draw_save_panel()


func _draw_save_panel() -> void:
	_page("save", 40, Vector2(1880, 4))
	for slot in range(1, 13):
		var y := 60 + (slot - 1) * 76
		_page("save", 1, Vector2(1880, y))
		var number := str(slot)
		var label_size := _font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
		draw_string(_font, Vector2(1900 - label_size.x / 2, y + 44), number,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color("#f383a6"))
	_page("save", 41, Vector2(1880, 984))
	if preview_value("option_150", 150) == 150:
		_page("newicon", 0, Vector2(1880, 370))


func _page(atlas: String, sequence: int, origin: Vector2, opacity: float = 1.0) -> void:
	var pages: Pages = _layout.atlases.get(atlas)
	if pages != null:
		pages.draw_page(self, pages.first_page(sequence), origin, opacity)
