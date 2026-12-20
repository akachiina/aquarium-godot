extends Label
## Live sample for preferences whose normal consumer is in the novel.

const UiLocale := preload("res://presentation/ui_locale.gd")
const Settings := preload("res://config/settings.gd")
const Table := preload("res://config/button_table.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const StoryFont := preload("res://presentation/story_font.gd")
const DialogueView := preload("res://story/dialogue_view.gd")
const NarrationGlyphs := preload("res://story/narration_glyphs.gd")
const SequentialFade := preload("res://presentation/sequential_fade.gd")

var sample_color := Color("#303030")
var _settings: Settings
var _game_message := ""
var _samples: Array[String] = []
var _sample_index := 0
var _starts := PackedFloat32Array()
var _ticks := 0.0
var _reveal_end := 0
var _hold_ticks := 1
var _shown := false
var _original_font: FontFile
var _fallback_font: Font
var _original_font_name := ""
var _root := ""
var _resolved_family := ""
var _resolved_font: FontFile
var _sample_canvas: Node2D
var _sample_glyphs: NarrationGlyphs
var _sample_source: FontFile


func setup(settings: Settings, root: String) -> void:
	_settings = settings
	_root = root
	_fallback_font = get_theme_font("font")
	var data := Table.new().load_table(Localized.table(root,
		str(settings.value("ui_language")), "configsamplemessage.dat"))
	_samples.clear()
	_game_message = ""
	if data.ok and not data.rows.is_empty():
		var row: Array = data.rows[0]
		_game_message = str(row[1]) if row.size() > 1 else ""
		for column in range(2, mini(row.size(), 7)):
			var message := str(row[column]).strip_edges()
			if not message.is_empty():
				_samples.append(UiLocale.text("config.sample.text.%d" % (column - 1), message))
	var font_data := Table.new().load_table(root.path_join("config/fontresource.dat"))
	_original_font = StoryFont.resolve(root, "")
	_resolved_font = _original_font
	if font_data.ok and not font_data.rows.is_empty() and font_data.rows[0].size() >= 2:
		_original_font_name = str(font_data.rows[0][1])


func font_name() -> String:
	var resolved := _selected_font()
	return default_font_name() if resolved == null or resolved == _original_font else resolved.get_font_name()


func default_font_name() -> String:
	if not _original_font_name.is_empty():
		return _original_font_name
	return "既定のフォント" if _settings.value("ui_language") == "jp" else "Default font"


func font_choices() -> PackedStringArray:
	return StoryFont.families(_root)


func select_font(family: String) -> void:
	_settings.set_value("text_font_family", family)


func selected_font_index(choices: PackedStringArray) -> int:
	if _selected_font() == _original_font:
		return 0
	return maxi(0, choices.find(StoryFont.requested_family(_settings)))


func cycle_font(direction: int) -> void:
	var choices := font_choices()
	var current := maxi(0, choices.find(StoryFont.requested_family(_settings)))
	if choices.size() > 1:
		select_font(choices[posmod(current + direction, choices.size())])


func _selected_font() -> FontFile:
	var family := StoryFont.requested_family(_settings)
	if family != _resolved_family:
		_resolved_family = family
		_resolved_font = StoryFont.resolve_for(_original_font, family)
	return _resolved_font


func sample_font() -> Font:
	return _original_font if _original_font != null else _fallback_font


func sample_text() -> String:
	return UiLocale.text("config.sample.game", _game_message) if not _game_message.is_empty() else ""


func preview() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color.WHITE
	style.border_color = Color("#f383a6")
	style.set_border_width_all(2)
	style.set_corner_radius_all(16)
	style.content_margin_left = 22
	add_theme_stylebox_override("normal", style)
	var base := sample_font()
	var resolved := _selected_font()
	var face := FontVariation.new()
	face.base_font = base if resolved == null else resolved
	if resolved != null and resolved != base:
		face.fallbacks = [base]
	add_theme_font_override("font", face)
	add_theme_constant_override("outline_size", 0)
	add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	add_theme_color_override("font_color", sample_color if _original_font == null else Color.TRANSPARENT)
	if _original_font != null:
		_prepare_sample_glyphs(resolved)
	_sample_index = 0
	_shown = bool(_settings.value("text_sample_shown", true)) and not _samples.is_empty()
	set_process(_shown and is_visible_in_tree())
	_begin_message()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_ENTER_TREE:
		set_process(_shown and is_visible_in_tree())


func _begin_message() -> void:
	text = _samples[_sample_index] if _shown else ""
	var speed := SequentialFade.speed_level(float(_settings.value("text_speed", 50)))
	var span := Vector2i(0, text.length())
	_starts = SequentialFade.starts([text], speed, _settings.value("option_280", 280) == 280, span)
	_reveal_end = SequentialFade.end_tick(_starts, speed, span)
	_hold_ticks = SequentialFade.auto_hold_ticks(text, float(_settings.value("auto_speed", 50)))
	_ticks = 0.0
	_redraw_message()


func _process(delta: float) -> void:
	if not _shown or _samples.is_empty():
		return
	var previous := _ticks
	_ticks += delta * 60.0
	if _ticks >= _reveal_end + _hold_ticks:
		_sample_index = (_sample_index + 1) % _samples.size()
		_begin_message()
	elif previous < _reveal_end and floori(previous) != floori(_ticks):
		_redraw_message()


func _redraw_message() -> void:
	if _sample_canvas != null:
		visible_characters = -1 # the Label supplies the plate; the glyph canvas supplies the ink
		_sample_canvas.queue_redraw()
	elif _ticks >= _reveal_end:
		visible_characters = -1
	else:
		var glyph := 0
		var count := 0
		for character in text:
			if character != " ":
				if _ticks <= _starts[glyph]:
					break
				glyph += 1
			count += 1
		visible_characters = count


func _prepare_sample_glyphs(resolved: FontFile) -> void:
	if _sample_glyphs == null:
		_sample_glyphs = NarrationGlyphs.new(_copy_font(_original_font), DialogueView.TEXT_SIZE)
		_sample_canvas = Node2D.new()
		_sample_canvas.draw.connect(_draw_sample)
		resized.connect(_sample_canvas.queue_redraw)
		clip_contents = true
		add_child(_sample_canvas)
	if resolved != _sample_source:
		_sample_source = resolved
		_sample_glyphs.set_face(_copy_font(resolved) if resolved != null and resolved != _original_font else null)
	_sample_glyphs.apply_style(_settings)


## The rasterizer configures its font RID; keep the face shared by menus unchanged.
static func _copy_font(source: FontFile) -> FontFile:
	var copy := FontFile.new()
	copy.set_face_index(0, source.get_face_index(0))
	copy.data = source.data
	copy.allow_system_fallback = false
	return copy


func _draw_sample() -> void:
	var height := DialogueView.TEXT_SIZE
	var layout_font := get_theme_font("font")
	var left := get_theme_stylebox("normal").get_margin(SIDE_LEFT)
	var at := Vector2(left, floorf((size.y - layout_font.get_height(height)) / 2.0) + layout_font.get_ascent(height))
	var stretch := Vector2(float(DialogueView.FULL_GLYPH_WIDTH) / height, 1.0)
	_sample_canvas.draw_set_transform(Vector2.ZERO, 0.0, stretch)
	var glyph := 0
	for index in text.length():
		var character := text.unicode_at(index)
		if character != 32:
			var opacity := 1.0 if _ticks >= _reveal_end else SequentialFade.alpha(
				_ticks, _starts[glyph], SequentialFade.GLYPH_TICKS)
			if opacity <= 0.0:
				break
			_sample_glyphs.draw(_sample_canvas, character, at / stretch, opacity, sample_color)
			glyph += 1
		at.x += DialogueView.advance_of(text[index], 1.0)
