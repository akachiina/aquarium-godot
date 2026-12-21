extends RefCounted
## The message window's text: which glyphs of a line show at a given tick (pauses, speed), how the line wraps,
## and how it is drawn (name, glyphs with their own delay and opacity, readings). It knows nothing of the
## story's position, stage or menus: whoever owns it gives it a way to ask for the current line and calls
## begin_reveal() / advance() / paint(). StoryScreen uses it for the story and the welcome scene for its text.
##
## The original has no crossfade between names; `name_crossfade` (off for the story) adds one of 12 ticks for
## scenes that change the speaker's name over the same picture.

const NarrationGlyphs := preload("res://story/narration_glyphs.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const StoryFont := preload("res://presentation/story_font.gd")
const SequentialFade := preload("res://presentation/sequential_fade.gd")

const SCREEN := Vector2(1920, 1080)
const DIALOGUE_NAME := Vector2(382, 854) # measured against the EN recording (1280 frames: within 1.5 px)
const DIALOGUE_TEXT := Vector2(400, 907) # recorded EN and JP: 3 px below the former 904
const DIALOGUE_WIDTH := 1250 # system.dat field 348 (344 is the text's x); 33 full or 65 half glyphs a line, as recorded
const TEXT_SIZE := 40
const FULL_GLYPH_WIDTH := 36
const RUBY_SIZE := 18
const RUBY_ADVANCE := 16.3 # measured: seven reading glyphs span 114
const RUBY_RAISE := 40.0
const GLYPH_SPACING := 1
const GLYPH_FADE_TICKS := SequentialFade.GLYPH_TICKS
const TEXT_LINE_HEIGHT := 58.0
const NAME_FADE_TICKS := 12
const READING_NAVY := Color("#142a45")
const READING_IVORY := Color("#fff3da")
# Bounds for the opt-in reflow, in the original 1920x1080 composition.
const READING_BOTTOM := 1035.0
const READING_TOP := 789.0
const READING_TOP_NAMED := 835.0
const READING_NAME_WIDTH := DIALOGUE_WIDTH + DIALOGUE_TEXT.x - DIALOGUE_NAME.x

var font: Font
var locale_font: Font
var locale_base: FontFile
var glyphs: NarrationGlyphs
var segment := 0 # part of the line between two pauses
var reveal_ticks := 0.0
var reveal_end := 0
var name_crossfade := false
var reading_scale := 1.0
var reading_palette := "original"
var _reading_key := []
var _reading_layout := {}
## () -> int: where the line's own voice is, in milliseconds, or -1 when it does not play.
var voice_clock := Callable()
## (milliseconds): makes the line's voice jump there.
var voice_seek := Callable()

var _host: Control
var _line_of: Callable
var _inks: Array = [] # fontcolor.dat: names, then red, green and blue in sixteenths
var _settings: Object
var _name_from := ""
var _name_from_ink := Color.WHITE
var _name_shown := ""
var _name_ink := Color.WHITE
var _name_ticks := float(NAME_FADE_TICKS)
var _starts := PackedFloat32Array() # the tick each glyph of the line starts to show at
var _marks: Array = [] # @t marks of this part still ahead: {glyph, ms}
var _ruby_glyphs: NarrationGlyphs


## `host` sizes the drawing; `line_of` returns the line on screen ({} when none).
func setup(p_font: Font, p_inks: Array, p_settings: Object, host: Control, line_of: Callable) -> void:
	font = p_font
	glyphs = NarrationGlyphs.new(font, TEXT_SIZE)
	_ruby_glyphs = NarrationGlyphs.new(font, RUBY_SIZE)
	_inks = p_inks
	_settings = p_settings
	_host = host
	_line_of = line_of
	_update_face()
	_update_style()
	if _settings.has_signal("changed"):
		_settings.connect("changed", _on_text_style_changed)


func _on_text_style_changed(key: String, _value: Variant) -> void:
	if key in ["text_bold", "text_gradient", "text_outline", "text_shadow"]:
		_update_style()
	elif key == "text_font_family" or key == "text_font":
		_update_face()
	else:
		return
	if is_instance_valid(_host):
		_host.queue_redraw()


func _update_face() -> void:
	var base := locale_base if locale_base != null else font as FontFile
	var face := StoryFont.resolve_for(base, StoryFont.requested_family(_settings))
	if locale_font != null:
		face = UiFont.extend(face, locale_font)
	glyphs.set_face(face)
	_ruby_glyphs.set_face(face)


func _update_style() -> void:
	for cache: NarrationGlyphs in [glyphs, _ruby_glyphs]:
		cache.apply_style(_settings)
	_configure_reading_cache(line().get("stage", {}).get("window", false))


func _configure_reading_cache(dialogue: bool) -> void:
	var enabled := dialogue and reading_palette != "original"
	var backdrop: Color = reading_colors(reading_palette).background if enabled else Color.WHITE
	glyphs.set_reading_style(enabled, backdrop)
	_ruby_glyphs.set_reading_style(enabled, backdrop)


func set_reading_palette(palette: String) -> void:
	if reading_palette == palette:
		return
	reading_palette = palette
	if glyphs != null:
		_update_style()


func line() -> Dictionary:
	return _line_of.call()


func stops() -> Array:
	return line().get("stops", [])


func current_text() -> String:
	return line().get("text", "")


func current_speaker() -> String:
	return line().get("speaker", "")


func current_ink() -> Color:
	return ink_of(line().get("character", -1))


## The script gives each line a character; the last row is narration.
func ink_of(swatch: int) -> Color:
	if swatch < 0 or swatch >= _inks.size() - 1:
		return NarrationGlyphs.NARRATION_INK
	var channels: Array[float] = []
	for channel in 3:
		var fallback := roundi(float(_inks[swatch][2 + channel]) * 100.0 / 16.0)
		var key: String = ["text_red_%d", "text_green_%d", "text_blue_%d"][channel] % swatch
		channels.append(float(_settings.value(key, fallback)) / 100.0)
	return Color(channels[0], channels[1], channels[2])


## Glyphs of the current part of the line, as [first, past the last].
func segment_span() -> Vector2i:
	var parts := stops()
	return Vector2i(0 if segment == 0 else parts[segment - 1],
		parts[segment] if segment < parts.size() else 1 << 30)


func complete() -> bool:
	return reveal_ticks >= reveal_end


## Each reached body row can show an underline before its glyphs are fully opaque.
func underline_rows() -> PackedInt32Array:
	var rows := PackedInt32Array()
	var span := segment_span()
	var built := mini(span.y, _starts.size())
	var first_pending := mini(span.x, built)
	while first_pending < built and (complete() or _starts[first_pending] <= reveal_ticks):
		first_pending += 1
	var glyph := 0
	var wrapped := rendered_lines()
	for row in wrapped.size():
		if glyph >= built or glyph > first_pending:
			break
		var has_ink := false
		for character: String in wrapped[row]:
			if character != " ":
				has_ink = has_ink or (glyph < built and character != "　")
				glyph += 1
		if has_ink:
			rows.append(row)
	return rows


func body_row_spacing() -> float:
	return TEXT_SIZE * float(line().get("glyph_scale", Vector2.ONE).y) * body_factor() + (TEXT_LINE_HEIGHT - TEXT_SIZE)


func glyph_advance(character: String) -> int:
	return advance_of(character, float(line().get("glyph_scale", Vector2.ONE).x) * body_factor())


## The advance of a glyph in cells `scale_x` times the normal 36: a half glyph is half as wide, then the spacing.
static func advance_of(character: String, scale_x := 1.0) -> int:
	var width := roundi(FULL_GLYPH_WIDTH * scale_x)
	return width / (2 if character.unicode_at(0) < 128 else 1) + GLYPH_SPACING


## Starts the part of the line at `segment` from its first glyph.
func begin_reveal() -> void:
	var has_window: bool = line().get("stage", {}).get("window", false)
	_configure_reading_cache(has_window)
	var ink: Color = reading_colors(reading_palette).ink if has_window and reading_palette != "original" else current_ink()
	glyphs.prepare(current_text(), ink)
	var speed := SequentialFade.speed_level(float(_settings.value("text_speed", 50)))
	if int(line().get("text_speed", -1)) >= 0: # @mNN in the line
		speed = int(line().text_speed)
	var span := segment_span()
	reveal_ticks = 0.0
	_starts = SequentialFade.starts(rendered_lines(), speed, _settings.value("option_280", 280) == 280, span)
	reveal_end = SequentialFade.end_tick(_starts, speed, span)
	_marks = line().get("voice_marks", []).filter(func(mark: Dictionary) -> bool:
		return mark.glyph >= span.x and mark.glyph < mini(span.y, _starts.size()))
	if not _marks.is_empty():
		reveal_end = maxi(reveal_end, GLYPH_FADE_TICKS)
	_follow_name()


## Shows the part whole. A voice still short of the mark the text waits at jumps to it (FUN_005b3ee0).
func finish_reveal(wait_for_mark := false) -> void:
	if not _marks.is_empty() and voice_seek.is_valid():
		var clock := _voice_at()
		for mark: Dictionary in _marks:
			if clock < 0 or clock >= int(mark.ms):
				continue
			if wait_for_mark:
				reveal_ticks = maxf(reveal_ticks, _starts[mark.glyph])
				return
			voice_seek.call(int(mark.ms))
			break
	_marks.clear()
	reveal_ticks = reveal_end


## Moves the reveal on by `ticks` (60 a second). At an @t mark the glyphs that follow wait for the line's
## voice to reach its time; with no voice playing they show at once, the text speed going to 32
## (FUN_00686470, waited on in FUN_005b3ee0).
func advance(ticks: float) -> void:
	if reveal_ticks < reveal_end:
		var next := reveal_ticks + ticks
		while not _marks.is_empty() and next >= _starts[_marks[0].glyph]:
			var mark: Dictionary = _marks[0]
			var at := _starts[mark.glyph]
			var clock := _voice_at()
			if clock < 0:
				for glyph in range(mark.glyph, _starts.size()):
					_starts[glyph] = minf(_starts[glyph], at)
				reveal_end = ceili(at) + GLYPH_FADE_TICKS
				_marks.clear()
			elif clock < int(mark.ms):
				for glyph in range(mark.glyph, _starts.size()):
					_starts[glyph] += next - at
				reveal_end += ceili(next - at)
				break
			else:
				_marks.pop_front()
		reveal_ticks = minf(next, reveal_end)
	if _name_ticks < NAME_FADE_TICKS:
		_name_ticks = minf(_name_ticks + ticks, NAME_FADE_TICKS)


## Whether something is still changing on its own (reveal or name).
func _voice_at() -> int:
	return int(voice_clock.call()) if voice_clock.is_valid() else -1


func moving() -> bool:
	return reveal_ticks < reveal_end or _name_ticks < NAME_FADE_TICKS


## A jump (load, backlog, language change) shows the name as it is, without fading from another.
func snap_name() -> void:
	_name_shown = current_speaker()
	_name_ink = current_ink()
	_name_from = ""
	_name_ticks = NAME_FADE_TICKS


func _follow_name() -> void:
	var speaker := current_speaker()
	if speaker == _name_shown:
		_name_ink = current_ink()
		return
	if name_crossfade and not _name_shown.is_empty() and not speaker.is_empty():
		_name_from = _name_shown
		_name_from_ink = _name_ink
		_name_ticks = 0.0
	else:
		_name_from = ""
		_name_ticks = NAME_FADE_TICKS
	_name_shown = speaker
	_name_ink = current_ink()


## The original indents what follows the opening bracket of a quoted line.
static func indent_of(text: String) -> String:
	return text.left(1) if text.begins_with("「") else ""


## The message window's lines. The original breaks before the glyph that would pass the window's width,
## wherever it is (in a word, or before a space, which then opens the next line), except where Japanese
## punctuation forbids it (_breaks_early). FUN_00682cd0 / FUN_006833b0.
func rendered_lines() -> Array[String]:
	var current := line()
	if _can_enlarge(current):
		return _fit_reading(current).lines
	var scale_x := float(current.get("glyph_scale", Vector2.ONE).x)
	var has_window: bool = current.get("stage", {}).get("window", false)
	if current.get("localized_wrap", false):
		return wrap_lines(current_text(), scale_x, DIALOGUE_WIDTH if has_window else SCREEN.x - 240.0, true)
	if not has_window:
		var whole: Array[String] = []
		whole.assign(current_text().split("\n"))
		return whole
	return wrap_lines(current_text(), scale_x)


func _can_enlarge(current: Dictionary) -> bool:
	# Special authored typography and ruby keep their original composition for now.
	return reading_scale > 1.0 and current.get("stage", {}).get("window", false) \
		and current.get("ruby", []).is_empty() and current.get("glyph_scale", Vector2.ONE) == Vector2.ONE


func _fit_reading(current: Dictionary) -> Dictionary:
	var source: String = current.get("text", "")
	# A space-delimited original EN sentence gets the same word-friendly reflow as
	# a translation mod; Japanese punctuation rules remain active in either mode.
	var key := [source, reading_scale, bool(current.get("localized_wrap", false)) or " " in source,
		not str(current.get("speaker", "")).is_empty()]
	if key == _reading_key:
		return _reading_layout
	_reading_key = key
	_reading_layout = fit_dialogue(key[0], reading_scale, key[2], key[3])
	return _reading_layout


static func fit_dialogue(text: String, scale_wanted: float, words: bool, named := false) -> Dictionary:
	var factor := clampf(scale_wanted, 1.0, 1.3)
	var safe_top := READING_TOP_NAMED if named else READING_TOP
	while true:
		var lines := wrap_lines(text, factor, DIALOGUE_WIDTH, words)
		var pitch := TEXT_SIZE * factor + TEXT_LINE_HEIGHT - TEXT_SIZE
		var first := minf(DIALOGUE_TEXT.y, READING_BOTTOM - (lines.size() - 1) * pitch)
		if first >= safe_top or is_equal_approx(factor, 1.0):
			# A 100%-fallback still moves up to fit. Never shrink body type below
			# native size to squeeze in abnormally long custom dialogue.
			return {"factor": factor, "lines": lines, "baseline": maxf(first, READING_TOP)}
		factor = maxf(1.0, snappedf(factor - 0.05, 0.01))
	return {}


static func fit_speaker(text: String, preferred: float) -> float:
	var factor := clampf(preferred, 1.0, 1.3)
	while factor > 0.5:
		var width := 0
		for character in text:
			width += advance_of(character, factor)
		if width <= READING_NAME_WIDTH:
			break
		factor = maxf(0.5, snappedf(factor - 0.05, 0.01))
	return factor


func body_factor() -> float:
	var current := line()
	return _fit_reading(current).factor if _can_enlarge(current) else 1.0


func dialogue_baseline() -> float:
	var current := line()
	return _fit_reading(current).baseline if _can_enlarge(current) else DIALOGUE_TEXT.y


static func reading_colors(palette: String) -> Dictionary:
	if palette == "dark":
		return {"background": READING_NAVY, "ink": READING_IVORY}
	return {"background": READING_IVORY, "ink": READING_NAVY}


## `text` broken into the window's lines, for glyph cells `scale_x` times the normal width. The backlog
## breaks its entries the same way.
static func wrap_lines(text: String, scale_x := 1.0, width := DIALOGUE_WIDTH, words := false) -> Array[String]:
	var lines: Array[String] = []
	var hang := indent_of(text)
	for paragraph: String in text.split("\n"):
		var start := 0
		while true:
			var room := width - (0 if lines.is_empty() or hang.is_empty() else advance_of(hang, scale_x))
			var index := start
			var used := 0
			var separator := -1
			while index < paragraph.length():
				var advance := advance_of(paragraph[index], scale_x)
				if index > start and (used + advance > room or _breaks_early(paragraph, index, room - used - advance, scale_x)):
					break
				if words and paragraph[index] == " " and index > start:
					separator = index + 1
				used += advance
				index += 1
			if words and index < paragraph.length():
				if paragraph[index] == " ":
					index += 1
				elif separator > start:
					index = separator
			lines.append(paragraph.substr(start, index - start))
			start = index
			if start >= paragraph.length():
				break
	return lines


## Glyphs that may not open a line and glyphs that may not close one (the tables at 0x8bf758 and 0x8bf7b4).
const NO_LINE_START := "・：；！？゛゜‐’”）〕］｝〉》」』】、。，．"
const NO_LINE_END := "‘“（〔［｛〈《「『【"


## With fewer than four full glyphs of room left after the glyph at `index` and more text than that, the
## original looks for a place to break among the next ones; with none allowed (a closing mark would open
## the next line, or an opening one close this) it breaks before `index` (FUN_006833b0, FUN_006831d0).
static func _breaks_early(text: String, index: int, left: int, scale_x: float) -> bool:
	var slots := left / (roundi(FULL_GLYPH_WIDTH * scale_x) + GLYPH_SPACING)
	if slots >= 4 or 4 + slots * 2 >= SequentialFade.half_widths(text.substr(index)):
		return false
	for k in slots + 1:
		var first := index + k + 1
		if first >= text.length():
			return false
		var second := text[first + 1] if first + 1 < text.length() else ""
		if not (second != "" and second in NO_LINE_START) and not text[first] in NO_LINE_END:
			return false
	return true


## Draws the name (when `dialogue`) and the glyphs of the current line.
func paint(canvas: CanvasItem, dialogue: bool) -> void:
	_configure_reading_cache(dialogue)
	var ink := current_ink()
	var scale := _host.size / SCREEN
	if dialogue and reading_palette != "original":
		ink = reading_colors(reading_palette).ink
	if dialogue:
		_paint_name(canvas, ink)
	var lines := rendered_lines()
	glyphs.prepare(current_text(), ink)
	var first_baseline := SCREEN.y / 2.0 - TEXT_LINE_HEIGHT * (lines.size() - 1) / 2.0 \
		+ (font.get_ascent(TEXT_SIZE) - font.get_descent(TEXT_SIZE)) / 2.0
	if dialogue:
		first_baseline = dialogue_baseline()
	# The original draws each glyph at a fixed position, with its own delay and opacity.
	var glyph_scale: Vector2 = line().glyph_scale * body_factor()
	var line_height := TEXT_SIZE * glyph_scale.y + (TEXT_LINE_HEIGHT - TEXT_SIZE)
	var stretch := Vector2(float(FULL_GLYPH_WIDTH) / TEXT_SIZE, 1.0) * glyph_scale
	canvas.draw_set_transform(Vector2.ZERO, 0.0, scale * stretch)
	var span := segment_span()
	var done := complete()
	var glyph := 0
	for index in lines.size():
		var text := lines[index]
		var width := 0
		for character in text:
			width += advance_of(character, glyph_scale.x)
		var x := DIALOGUE_TEXT.x if dialogue else (SCREEN.x - width) / 2.0
		if dialogue and index > 0:
			var hang := indent_of(current_text())
			x += 0 if hang.is_empty() else advance_of(hang, glyph_scale.x)
		# A glyph cell of another height keeps the bottom of the normal one (FUN_00686330 moves the pen by the
		# difference), and its lines are its height plus the same spacing apart (FUN_00683760).
		var y := first_baseline + line_height * index + (TEXT_SIZE - font.get_ascent(TEXT_SIZE)) * (1.0 - glyph_scale.y)
		for character in text:
			var inside := glyph >= span.x and glyph < span.y
			if character != " ":
				var reading := _ruby_at(glyph)
				var spread := _ruby_spread(reading)
				if not reading.is_empty() and glyph == reading.from:
					_draw_ruby(canvas, reading, Vector2(x, y - RUBY_RAISE), stretch, ink, glyph < span.x or done)
					x += spread
				var alpha := 0.0
				if glyph < span.x or (inside and done):
					alpha = 1.0
				elif inside:
					alpha = SequentialFade.alpha(reveal_ticks, _starts[glyph] if glyph < _starts.size() else 0.0,
						GLYPH_FADE_TICKS)
				if alpha > 0.0:
					glyphs.draw(canvas, character.unicode_at(0), Vector2(x, y) / stretch, alpha, ink)
				glyph += 1
				if not reading.is_empty() and glyph == reading.from + reading.count:
					x += spread
			x += advance_of(character, glyph_scale.x)


func _paint_name(canvas: CanvasItem, ink: Color) -> void:
	var speaker := current_speaker()
	if speaker.is_empty() and _name_from.is_empty():
		return
	canvas.draw_set_transform(Vector2.ZERO, 0.0, _host.size / SCREEN)
	if _name_ticks < NAME_FADE_TICKS and not _name_from.is_empty():
		var fraction := _name_ticks / NAME_FADE_TICKS
		_draw_name(canvas, _name_from, Color(_name_from_ink, 1.0 - fraction), 1.0 - fraction)
		_draw_name(canvas, speaker, Color(ink, fraction), fraction)
	elif not speaker.is_empty():
		_draw_name(canvas, speaker, ink, 1.0)


func _draw_name(canvas: CanvasItem, text: String, ink: Color, alpha: float) -> void:
	var origin := DIALOGUE_NAME
	var factor := fit_speaker(text, body_factor()) if reading_scale > 1.0 else 1.0
	origin.y = minf(origin.y, dialogue_baseline() - 53.0 - 23.0 * (body_factor() - 1.0))
	var paint_ink: Color = reading_colors(reading_palette).ink if reading_palette != "original" else ink
	draw_cells(canvas, text, origin, paint_ink, alpha, _host.size / SCREEN, factor)


## Draws `text` in the message's glyph cells (36x40 and one pixel apart, outlined like the line), all shown,
## from the baseline `origin` in screen coordinates. The name and the backlog are drawn so in the original.
func draw_cells(canvas: CanvasItem, text: String, origin: Vector2, ink: Color, alpha: float, scale: Vector2, factor := 1.0) -> void:
	glyphs.prepare(text, ink)
	var stretch := Vector2(float(FULL_GLYPH_WIDTH) / TEXT_SIZE, 1.0) * factor
	canvas.draw_set_transform(Vector2.ZERO, 0.0, scale * stretch)
	var x := origin.x
	for character in text:
		if character != " ":
			glyphs.draw(canvas, character.unicode_at(0), Vector2(x, origin.y) / stretch, alpha, ink)
		x += advance_of(character, factor)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, scale)




func _ruby_at(glyph: int) -> Dictionary:
	for reading: Dictionary in line().get("ruby", []):
		if glyph >= reading.from and glyph < reading.from + reading.count:
			return reading
	return {}


## A reading wider than its words opens space on both sides of them.
func _ruby_spread(reading: Dictionary) -> float:
	if reading.is_empty():
		return 0.0
	return maxf(0.0, (reading.text.length() * RUBY_ADVANCE - reading.count * (FULL_GLYPH_WIDTH + GLYPH_SPACING)) / 2.0)


## Centred over its words, which start at `position` once the space is opened.
func _draw_ruby(canvas: CanvasItem, reading: Dictionary, position: Vector2, stretch: Vector2, ink: Color, shown: bool) -> void:
	if not shown:
		return
	var scale := _host.size / SCREEN
	var words: float = reading.count * (FULL_GLYPH_WIDTH + GLYPH_SPACING) + 2.0 * _ruby_spread(reading)
	var x: float = position.x + (words - reading.text.length() * RUBY_ADVANCE) / 2.0
	canvas.draw_set_transform(Vector2.ZERO, 0.0, scale)
	for character: String in reading.text:
		if character != " ":
			_ruby_glyphs.draw(canvas, character.unicode_at(0), Vector2(x, position.y), 1.0, ink)
		x += RUBY_ADVANCE
	canvas.draw_set_transform(Vector2.ZERO, 0.0, scale * stretch)
