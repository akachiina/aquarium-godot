extends RefCounted
## The story panel and the CONFIG sample draw the same PC button rows and sprites.

const Pages := preload("res://presentation/sprite_pages.gd")
const Settings := preload("res://config/settings.gd")
const SliderThumb := preload("res://presentation/slider_thumb.gd")
const AREA := Rect2(0, 630, 330, 450)
const KEYS := ["window_mode", "window_mode", "window_mode", "skip_mode", "skip_mode",
	"text_speed", "textbox_opacity", "voice_speed", "master_volume", "quick_config_panel"]
const OPTIONS := [176, 177, 178, 278, 279]
const DEFAULTS := [178, 178, 178, 279, 279, 50, 75, 0, 100, 148]

var _rows: Array
var _art: Pages
var _slider: Pages


func _init(rows: Array, art: Pages, slider: Pages) -> void:
	_rows = rows
	_art = art
	_slider = slider


func bounds(index: int, origin: Vector2) -> Rect2:
	var row: Array = _rows[80 + index]
	var rect := _art.bounds(_art.first_page(row[5] if index == 9 else row[3]))
	if index in [5, 6, 7, 8]:
		rect = Rect2(-12, -12, row[2] + 24, 24)
	rect.position += origin + Vector2(row[0], row[1])
	return rect


func draw_panel(canvas: CanvasItem, origin: Vector2, settings: Settings, overrides := {}) -> void:
	_art.draw_page(canvas, _art.first_page(0), origin, 1)
	for index in KEYS.size():
		draw_button(canvas, index, origin, settings, overrides)


func draw_button(canvas: CanvasItem, index: int, origin: Vector2, settings: Settings, overrides := {}) -> void:
	var row: Array = _rows[80 + index]
	var point := origin + Vector2(row[0], row[1])
	var value := int(overrides.get(KEYS[index], settings.value(KEYS[index], DEFAULTS[index])))
	if index < OPTIONS.size():
		var sequence: int = row[3] if value == OPTIONS[index] else row[4]
		_art.draw_page(canvas, _art.first_page(sequence), point, 1)
	elif index == 9:
		_art.draw_page(canvas, _art.first_page(row[4] if value == 148 else row[3]), point, 1)
	else:
		SliderThumb.draw(canvas, _slider, point, row[2], value / 100.0)
