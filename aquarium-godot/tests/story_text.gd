extends SceneTree
## What the message window draws of the font style marks: the line's glyphs read back from the viewport.
## @s0001 (system.dat style row 0, 22x27) is smaller than the story's 36x40, @s6060 larger, and all keep the
## bottom of the normal glyph cell (FUN_00686330). Needs a display (gamescope in the checks).

const DialogueView := preload("res://story/dialogue_view.gd")
const Library := preload("res://story/story_library.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const Table := preload("res://config/button_table.gd")

var _failed := false
var _finished := false
var _line := {}


class Settings:
	var values := {}

	func value(key: String, fallback: Variant = null) -> Variant:
		return values.get(key, fallback)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1920, 1080)
	for _frame in 4:
		await process_frame
	await _checks()
	if not _finished:
		_check(false, "A check stopped before its end")
	if not _failed:
		print("Story text checks passed")
	quit(1 if _failed else 0)


func _checks() -> void:
	var inks := Table.new().load_table("user://game/config/fontcolor.dat")
	if not _check(inks.get("ok", false), "The installed font colours are there"):
		return
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(black)
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	var settings := Settings.new()
	var dialogue := DialogueView.new()
	dialogue.setup(UiFont.menu_font("user://game"), inks.rows, settings, host, func() -> Dictionary: return _line)
	host.draw.connect(func() -> void: if not _line.is_empty(): dialogue.paint(host, true))
	_check_punctuation(dialogue, settings)
	var normal := await _glyphs(dialogue, host, "「ご主人様」")
	# Repair replaces files at the same root, not the root itself.
	var original_root := Library.game_root
	var repair := "user://test-text-repair-%d" % OS.get_process_id()
	var config := repair.path_join("config")
	var table := config.path_join("system.dat")
	DirAccess.make_dir_recursive_absolute(config)
	Library.game_root = repair
	var fallback := await _glyphs(dialogue, host, "@s0001「ご主人様」@s0003")
	_check(fallback == normal, "An unavailable style table uses normal-size text")
	_check(DirAccess.copy_absolute(original_root.path_join("config/system.dat"), table) == OK,
		"The repaired installation has its style table")
	Library.invalidate_cache()
	var muttered := await _glyphs(dialogue, host, "@s0001「ご主人様」@s0003")
	Library.game_root = original_root
	Library.invalidate_cache()
	DirAccess.remove_absolute(table)
	DirAccess.remove_absolute(config)
	DirAccess.remove_absolute(repair)
	var shouted := await _glyphs(dialogue, host, "@s6060「ご主人様」")
	_check(normal.size.y > 20, "The normal line is drawn: %s" % normal)
	var small := float(muttered.size.y) / normal.size.y
	var large := float(shouted.size.y) / normal.size.y
	_check(absf(small - 27.0 / 40.0) < 0.08, "@s0001 is 27/40 of the normal height: %.3f %s %s" % [small, muttered, normal])
	_check(absf(large - 60.0 / 40.0) < 0.08, "@s6060 is 60/40 of it: %.3f" % large)
	_check(absf(float(muttered.size.x) / normal.size.x - 22.0 / 36.0) < 0.08, "and 22/36 of its width")
	_check(absi(muttered.end.y - normal.end.y) <= 4 and absi(shouted.end.y - normal.end.y) <= 6,
		"All keep the bottom of the line: %d %d %d" % [normal.end.y, muttered.end.y, shouted.end.y])

	# The name is drawn in the same glyph cells; recorded in English "Theo" spans x 382-453, y 823-852.
	_line = Library._markup("「ご主人様」")
	_line.merge({"speaker": "Theo", "character": 0})
	dialogue.segment = 0
	dialogue.begin_reveal()
	dialogue.reveal_ticks = 100000.0
	var named := await _paint(host)
	var name_box := Rect2i()
	for y in range(780, 870):
		for x in range(360, 520):
			if named.get_pixel(x, y).get_luminance() > 0.3:
				name_box = Rect2i(x, y, 1, 1) if name_box.size == Vector2i.ZERO else name_box.expand(Vector2i(x, y)).expand(Vector2i(x + 1, y + 1))
	_check(absi(name_box.position.x - 382) <= 3 and absi(name_box.end.x - 454) <= 4 and absi(name_box.end.y - 853) <= 4,
		"The name sits where the original draws it: %s" % name_box)

	# @t: what follows the mark waits for the line's voice; with no voice it shows at once.
	var clock := [1000]
	var sought := [-1]
	dialogue.voice_clock = func() -> int: return clock[0]
	dialogue.voice_seek = func(milliseconds: int) -> void: sought[0] = milliseconds
	var before := Rect2i(400, 820, 4 * 37, 260) # the four glyphs before the mark
	var after := Rect2i(400 + 4 * 37 + 2, 820, 6 * 37, 260)
	_line = Library._markup("くせに～@t0397このこの～")
	_line.merge({"speaker": "", "character": -1})
	dialogue.segment = 0
	dialogue.begin_reveal()
	dialogue.advance(300.0)
	var held := await _paint(host)
	_check(_lit_in(held, before) > 50 and _lit_in(held, after) == 0 and not dialogue.complete(),
		"Before the voice reaches 3.97 s the text stops at the mark: %d %d" % [_lit_in(held, before), _lit_in(held, after)])
	clock[0] = 3980
	dialogue.advance(1.0)
	dialogue.advance(300.0)
	var went := await _paint(host)
	_check(_lit_in(went, after) > 50 and dialogue.complete(), "then it goes on: %d" % _lit_in(went, after))
	dialogue.begin_reveal()
	clock[0] = 1000
	dialogue.advance(300.0)
	dialogue.finish_reveal(true)
	_check(not dialogue.complete() and sought[0] == -1, "Wait for voice keeps a click at the active mark without seeking")
	dialogue.finish_reveal()
	_check(sought[0] == 3970, "A click while it waits takes the voice to the mark: %d" % sought[0])
	clock[0] = -1
	dialogue.begin_reveal()
	var reach := 4 * 32 / 8.0 # four glyphs at the default speed, in ticks
	dialogue.advance(reach + DialogueView.GLYPH_FADE_TICKS + 1.0)
	_check(dialogue.complete(), "With no voice the rest shows at once")

	# Line breaks as recorded in English: 65 half glyphs, in the middle of a word, a space opening the next line.
	var lines := _wrapped(dialogue, "Miss Marine let me borrow this popular romance novel, but it's not really my cup of tea.")
	_check(lines == ["Miss Marine let me borrow this popular romance novel, but it's no", "t really my cup of tea."],
		"A word is cut where the line is full: %s" % [lines])
	lines = _wrapped(dialogue, "And so, the two embraced each other, stepping as if with one will into the eternal abyss")
	_check(lines.size() == 2 and lines[1].begins_with(" into"), "A space can open the next line: %s" % [lines])
	# Japanese: with no allowed break left within reach, the line ends early so that 」 and 。 do not open one.
	lines = _wrapped(dialogue, "あ".repeat(31) + "いる」。")
	_check(lines == ["あ".repeat(31), "いる」。"], "Closing marks do not open a line: %s" % [lines])
	lines = _wrapped(dialogue, "あ".repeat(40))
	_check(lines.size() == 2 and lines[0].length() == 33, "33 full glyphs make a line: %d" % lines[0].length())
	_finished = true


func _wrapped(dialogue: DialogueView, text: String) -> Array[String]:
	_line = {"text": text, "stage": {"window": true}, "glyph_scale": Vector2.ONE, "speaker": "", "character": -1}
	return dialogue.rendered_lines()


func _paint(host: Control) -> Image:
	host.queue_redraw()
	for _frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _check_punctuation(dialogue: DialogueView, settings: Settings) -> void:
	_line = Library._markup("あ、い。う…え.")
	for option in [281, 280]:
		settings.values["option_280"] = option
		dialogue.begin_reveal()
		var want := PackedFloat32Array([0, 2, 4, 6, 8, 10, 12, 14]) if option == 281 \
			else PackedFloat32Array([0, 2, 10, 12, 20, 22, 30, 32])
		_check(dialogue._starts == want, "Punctuation delay %d sets the glyph start ticks: %s" % [option, dialogue._starts])
	# Library markup's per-line @m32 overrides the setting and removes even punctuation delays.
	_line = Library._markup("@m32A…B")
	dialogue.begin_reveal()
	_check(dialogue._starts == PackedFloat32Array([0, 0, 0]), "Maximum text speed bypasses punctuation delay")
	settings.values.clear()


func _lit_in(image: Image, area: Rect2i) -> int:
	var count := 0
	for y in range(area.position.y, area.end.y, 2):
		for x in range(area.position.x, area.end.x, 2):
			if image.get_pixel(x, y).get_luminance() > 0.3:
				count += 1
	return count


## The box of the lit pixels of the text area for a line shown whole.
func _glyphs(dialogue: DialogueView, host: Control, raw: String) -> Rect2i:
	_line = Library._markup(raw)
	_line.merge({"speaker": "", "character": -1})
	dialogue.segment = 0
	dialogue.begin_reveal()
	dialogue.reveal_ticks = 100000.0
	host.queue_redraw()
	for _frame in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var box := Rect2i()
	for y in range(820, 1080):
		for x in range(380, 1900):
			if image.get_pixel(x, y).get_luminance() > 0.3:
				box = Rect2i(x, y, 1, 1) if box.size == Vector2i.ZERO else box.expand(Vector2i(x, y)).expand(Vector2i(x + 1, y + 1))
	return box


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failed = true
		push_error(message)
	return condition
