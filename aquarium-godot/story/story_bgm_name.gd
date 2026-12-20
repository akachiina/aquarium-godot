extends Control
const UiLocale := preload("res://presentation/ui_locale.gd")
## The musical note and localized BGM name use the original's separate text windows.

const Table := preload("res://config/button_table.gd")
const Settings := preload("res://config/settings.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const StoryFont := preload("res://presentation/story_font.gd")
const Glyphs := preload("res://story/narration_glyphs.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const SCREEN := Vector2(1920, 1080)
const STYLE := 961 # system.dat font style 11
const RIGHT_MARGIN := 442
const NOTE := 0x266a
const HOLD_TICKS := 160
const BOB := [1, 1, 0, -1, -1, -1, 0, 1, 0, 0, 1, 1, 0, -1, -1, -1, 0, 1]

var _path := ""
var _settings: Settings
var _base: FontFile
var _face: FontFile
var _glyphs: Glyphs
var _titles := PackedStringArray()
var _track := -1
var _right := 0
var _width := 0
var _height := 0
var _ink := Color.BLACK
var _slide := 1
var _ticks := 0.0
var _age_at_entry := 0
var _transient := false


func setup(path: String, language: String, font: FontFile, settings: Settings) -> bool:
	var table := Table.new().load_table(path.path_join("config/system.dat"))
	if not table.ok or table.rows.is_empty() or table.rows[0].size() <= STYLE + 10 or font == null:
		return false
	var row: Array = table.rows[0]
	_width = int(row[STYLE])
	_height = int(row[STYLE + 1])
	if _width <= 0 or _height <= 0:
		return false
	_right = int(SCREEN.x) - int(row[RIGHT_MARGIN]) - 4
	_ink = Color8(int(row[STYLE + 8]), int(row[STYLE + 9]), int(row[STYLE + 10]))
	_path = path
	_settings = settings
	_base = font
	_glyphs = Glyphs.new(font, _height)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 1
	resized.connect(queue_redraw)
	set_language(language)
	clear()
	return true


func set_language(language: String) -> void:
	var data := Table.new().load_table(Localized.table(_path, language, "bgm.dat"))
	_titles.clear()
	if data.ok:
		for row: Array in data.rows:
			_titles.append(str(row[1]) if row.size() > 1 else "")
	if visible:
		if _has_title(_track):
			queue_redraw()
		else:
			clear()


func _has_title(track: int) -> bool:
	return track >= 0 and track < _titles.size() and not _titles[track].is_empty()


func present(track: int, transient: bool, keep_current := false) -> void:
	if not _has_title(track):
		clear()
		return
	if keep_current and visible and _track == track:
		_transient = false # SAVE/LOAD and CONFIG keep a name that is already on screen.
		return
	_track = track
	_transient = transient
	_ticks = 0.0
	_age_at_entry = 0 if transient else HOLD_TICKS
	_slide = BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	refresh_style()
	show()
	set_process(true)


func clear() -> void:
	_track = -1
	hide()
	set_process(false)


func close_menu() -> void:
	if not _transient:
		clear()


func refresh_style() -> void:
	_face = StoryFont.resolve_for(_base, StoryFont.requested_family(_settings))
	_glyphs.set_face(_face)
	_glyphs.apply_style(_settings)
	queue_redraw()


func _process(delta: float) -> void:
	var previous := int(_ticks)
	_ticks += minf(delta, 1.0 / 30.0) * 60.0
	var age := _age_at_entry + int(_ticks)
	if _transient and age > HOLD_TICKS:
		clear()
	else:
		if age >= HOLD_TICKS and int(_ticks) >= _slide and not _transient:
			set_process(false)
		var step := int(_ticks)
		if previous == step:
			return
		var old_age := _age_at_entry + previous
		if previous < _slide or (old_age < 68 and age >= 32 and bob_pixels(old_age) != bob_pixels(age)):
			queue_redraw()


## The slider uses the original counter's descending triangular steps.
static func slide_pixels(ticks: int, frames: int) -> int:
	var remaining := frames - clampi(ticks, 0, frames)
	var total := frames * (frames + 1)
	return 32 * (total - remaining * (remaining + 1)) / total


static func bob_pixels(age: int) -> int:
	var offset := 0
	for i in BOB.size():
		offset += int(BOB[i]) * clampi(age - (32 + i * 2), 0, 2)
	return offset


func _advance(character: int) -> int:
	return _width / 2 if character < 128 else _width


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	draw_name(self, _track, int(_ticks), _slide, _age_at_entry + int(_ticks), int(_ticks) == 0)


## The CONFIG sample uses the same original note glyph and title spacing, with its own clocks.
func draw_name(canvas: CanvasItem, track: int, step: int, frames: int, age: int, entering := false) -> void:
	if not _has_title(track):
		return
	var title := track_name(track, _titles[track])
	var width := 0
	for character: String in title:
		width += _advance(character.unicode_at(0))
	var y := 4.0 + _face.get_ascent(_height)
	var note_x := float(_right - width - _width - 2 - 32 + slide_pixels(step, frames))
	_glyphs.draw(canvas, NOTE, Vector2(note_x, y + bob_pixels(age)), 1.0, _ink)
	# The title window starts one pixel below the note before its first update.
	if entering:
		y += 1.0
	var x := note_x + _width + 2
	for character: String in title:
		var codepoint := character.unicode_at(0)
		if codepoint != 32:
			_glyphs.draw(canvas, codepoint, Vector2(x, y), 1.0, _ink)
		x += _advance(codepoint)

## The BGM table row is the same integer used to start playback.
static func track_name(track: int, source: String) -> String:
	return UiLocale.text("music.track.%d.title" % track, source) if not source.is_empty() else source
