extends Control
## The non-blocking CInfoMessage drawn above the game, independent of which screen sent it.

const Table := preload("res://config/button_table.gd")
const Settings := preload("res://config/settings.gd")
const SCREEN := Vector2(1920, 1080)
const INFO_STYLE := 950 # System.dat's CInfoMessage cell dimensions.
const INFO_HOLD := 128
var message := ""
var _font: Font
var _settings: Settings
var _root := ""
static var _catalogues := {}
var _entrance_speed := 16
var _notice_cell := Vector2i(31, 25)
var _notice_ink := Color8(0, 255, 0)
var _persistent_ink := Color8(0, 255, 255)
var _failure_ink := Color8(255, 0, 0)
var _failed := false
var _persistent := false
var _leaving: Array[Dictionary] = []
var _notice_plate := Color8(0, 0, 64)
var _notice_tick := 0.0
var _blocked := false


func setup(root: String, font: Font, entrance_speed: int, settings: Settings = null) -> void:
	_font = font if font != null else ThemeDB.fallback_font
	_root = root
	_settings = settings
	_entrance_speed = entrance_speed
	var data := Table.new().load_table(root.path_join("config/system.dat"))
	if data.ok and not data.rows.is_empty() and data.rows[0].size() > INFO_STYLE + 1:
		var row: Array = data.rows[0]
		_notice_cell = Vector2i(int(row[INFO_STYLE]), int(row[INFO_STYLE + 1]))
		_notice_ink = Color8(int(row[825]), int(row[826]), int(row[827]))
		_persistent_ink = Color8(int(row[828]), int(row[829]), int(row[830]))
		_failure_ink = Color8(int(row[831]), int(row[832]), int(row[833]))
		_notice_plate = Color8(int(row[834]), int(row[835]), int(row[836]))


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sync_visibility()


func present(text: String, failed := false, speed := -1, persistent := false) -> void:
	# The original tells the current object to leave before it checks the next text or preference.
	dismiss()
	if text.is_empty() or (_settings != null and int(_settings.value("option_193", 193)) != 193):
		return
	if speed >= 0:
		_entrance_speed = speed
	else:
		_entrance_speed = _menu_speed()
	message = text
	_failed = failed
	_persistent = persistent
	_notice_tick = 0.0
	_sync_visibility()
	queue_redraw()


func clear() -> void:
	message = ""
	_leaving.clear()
	_sync_visibility()


func dismiss(overflow := 0.0) -> void:
	if message.is_empty():
		return
	var speed := _menu_speed()
	var end := _notice_slide(speed) + INFO_HOLD
	_leaving.append({"text": message, "speed": speed, "age": end + overflow,
		"glyph_speed": _entrance_speed, "ink": _ink()})
	message = ""
	_sync_visibility()
	queue_redraw()


func dismiss_instruction() -> void:
	if _persistent:
		dismiss()


func set_blocked(blocked: bool) -> void:
	_blocked = blocked
	_sync_visibility()


func _sync_visibility() -> void:
	visible = not _blocked and (not message.is_empty() or not _leaving.is_empty())
	set_process(visible)


const UiLocale := preload("res://presentation/ui_locale.gd")


## The two original interface catalogues are kept in memory. The story script's selected language
## does not affect these system messages.
static func text_for(root: String, language: String, key: String, fallback := "") -> String:
	var source := _original_text(root, language, key)
	return UiLocale.template(key, fallback if source.is_empty() else source)


static func _original_text(root: String, language: String, key: String) -> String:
	var locale := "english" if language == "en" else "japanese"
	var path := root.path_join("language/nexas_%s.lngt" % locale)
	if not _catalogues.has(path):
		var entries := {}
		if FileAccess.file_exists(path):
			for line: String in FileAccess.get_file_as_string(path).split("\n"):
				var fields := line.split(":", true, 1)
				if fields.size() == 2 and fields[0].begins_with("MSG_"):
					var value: Variant = JSON.parse_string(fields[1].strip_edges())
					if value is String:
						entries[fields[0].strip_edges()] = value
		_catalogues[path] = entries
	return str(_catalogues[path].get(key, ""))


func present_key(key: String, values: Array = [], failed := false, fallback := "", persistent := false) -> void:
	var language := str(_settings.value("ui_language", "jp")) if _settings != null else "jp"
	var text := text_for(_root, language, key, fallback)
	present(text if values.is_empty() or text.is_empty() else text % values, failed, -1, persistent)


func _process(delta: float) -> void:
	var step := minf(delta, 1.0 / 30.0) * 60.0
	for index in range(_leaving.size() - 1, -1, -1):
		var notice := _leaving[index]
		notice.age += step
		if notice.age >= INFO_HOLD + 2 * _notice_slide(notice.speed):
			_leaving.remove_at(index)
	if not message.is_empty():
		_notice_tick += step
		var slide := _notice_slide(_entrance_speed)
		if _notice_tick >= slide + INFO_HOLD:
			if _persistent:
				_notice_tick = slide + fmod(_notice_tick - slide, INFO_HOLD)
			else:
				dismiss(_notice_tick - slide - INFO_HOLD)
	_sync_visibility()
	queue_redraw()


func _menu_speed() -> int:
	return _entrance_speed if _settings == null else 		roundi(clampf(float(_settings.value("menu_animation_speed", 50)), 0.0, 100.0) * 0.32)


static func _notice_slide(speed: int) -> int:
	return maxi(1, (32 - speed) / 2)


func notice_bounds() -> Rect2i:
	return _bounds(message)


func _bounds(text: String) -> Rect2i:
	var units := 0
	for character: String in text:
		units += _half_units(character.unicode_at(0))
	var height := _notice_cell.y + 8
	return Rect2i(0, int(SCREEN.y) - height, (_notice_cell.x * units) / 2 + 12, height)


static func _half_units(character: int) -> int:
	return 1 if character < 128 or (character >= 0xff61 and character <= 0xff9f) else 2


func _notice_color(alpha: int, add := 0) -> Color:
	return Color8(mini(255, _notice_plate.r8 * alpha / 256 + add),
		mini(255, _notice_plate.g8 * alpha / 256 + add), mini(255, _notice_plate.b8 * alpha / 256 + add))


## CInfoMessage uses descending triangular steps at both ends and an additive pulse in the hold.
func _notice_frame(age: int) -> Dictionary:
	return _frame(message, _entrance_speed, age)


func _frame(text: String, speed: int, age: int) -> Dictionary:
	var bounds := _bounds(text)
	var slide := _notice_slide(speed)
	var hold_age := age - slide
	if hold_age >= 0 and hold_age < INFO_HOLD:
		var pulse := hold_age % 64
		var white := 255 * 2 * mini(pulse, 64 - pulse) / 256
		return {"rect": Rect2(bounds), "fill": _notice_color(128, white), "frame": _notice_color(256, white),
			"fill_alpha": 0.5, "frame_alpha": 1.0}
	var visible_ticks := age if age < slide else slide - (hold_age - INFO_HOLD)
	var rest := slide - clampi(visible_ticks, 0, slide)
	var total := slide * (slide + 1)
	var phase := total - rest * (rest + 1)
	var dx := 32 - (32 * phase / total)
	var half_height := bounds.size.y / 2
	var dy := half_height * phase / total
	var fill := 128 * phase / total
	var frame := 256 * phase / total
	return {"rect": Rect2(-dx, int(SCREEN.y) - half_height - dy, bounds.size.x + 2 * dx, 2 * dy),
		"fill": _notice_color(fill), "frame": _notice_color(frame),
		"fill_alpha": fill / 256.0, "frame_alpha": frame / 256.0}


## The measured RGB is the contribution over black, not an opaque plate.
static func _over(ink: Color, alpha: float) -> Color:
	return Color(ink.r / alpha, ink.g / alpha, ink.b / alpha, alpha) if alpha > 0.0 else Color.TRANSPARENT


func _ink() -> Color:
	if _failed:
		return _failure_ink
	return _persistent_ink if _persistent else _notice_ink


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	for notice: Dictionary in _leaving:
		_draw_notice(notice.text, notice.speed, int(notice.age), notice.ink, notice.glyph_speed)
	if not message.is_empty():
		_draw_notice(message, _entrance_speed, int(_notice_tick), _ink())


func _draw_notice(text: String, speed: int, age: int, ink: Color, glyph_speed := -1) -> void:
	var state := _frame(text, speed, age)
	var plate: Rect2 = state.rect
	if plate.size.y > 0:
		draw_rect(plate, _over(state.fill, state.fill_alpha))
		var edge := _over(state.frame, state.frame_alpha)
		draw_rect(Rect2(plate.position, Vector2(plate.size.x, 1)), edge)
		draw_rect(Rect2(plate.position.x, plate.end.y - 1, plate.size.x, 1), edge)
		draw_rect(Rect2(plate.position, Vector2(1, plate.size.y)), edge)
		draw_rect(Rect2(plate.end.x - 1, plate.position.y, 1, plate.size.y), edge)
	var exit_age := maxi(0, age - _notice_slide(speed) - INFO_HOLD)
	var alpha := _glyph_opacity(glyph_speed if glyph_speed >= 0 else speed, exit_age) / 255.0
	if alpha == 0.0:
		return
	var at := Vector2(6, float(_bounds(text).position.y) + 4 + _font.get_ascent(_notice_cell.y))
	for character: String in text:
		draw_string_outline(_font, at, character, HORIZONTAL_ALIGNMENT_LEFT, -1, _notice_cell.y, 3, Color(Color.BLACK, alpha))
		draw_string(_font, at, character, HORIZONTAL_ALIGNMENT_LEFT, -1, _notice_cell.y, Color(ink, alpha))
		at.x += (_notice_cell.x * _half_units(character.unicode_at(0))) / 2


## Glyphs start fully readable and close using their original, separate CMessage clock.
static func _glyph_opacity(speed: int, exit_age: int) -> int:
	var ticks := maxi(1, (32 - speed) * 6 / 16)
	return mini(255, 256 - 256 * clampi(exit_age, 0, ticks) / ticks)
