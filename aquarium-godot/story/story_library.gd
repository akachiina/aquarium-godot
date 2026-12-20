extends RefCounted
## Scenes ready to play: the generated graph joined with the installed script's strings.

const Campaigns := preload("res://mods/mod_campaigns.gd")
const Limits := preload("res://presentation/resource_limits.gd")
const Reader := preload("res://story/nexas_script_reader.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const Importer := preload("res://installation/story_importer.gd")
const Stage := preload("res://story/story_stage.gd")
const FIRST_SCENE := "aqu_01_01"
const VOICE_MARK := "\uE000" # where an @tNNNN was, while the text is read
## The additional episode, started from the title once the ending has been seen (title.src: LoadScript "append").
const EXTRA_SCENE := "append"

static var game_root := "user://game"
## Why the last load failed.
static var last_error := ""
## Saved positions already worked out (see story_runner.gd); emptied with the scenes.
static var described := {}
static var _scenes := {}
static var _verified_variants := {}
static var _pending := {} # scenes being read on a worker: key -> {task, result}
static var _style_lock := Mutex.new()
static var _styles: Array = []
static var _styles_root := ""


static func invalidate_cache() -> void:
	finish_prefetches()
	_scenes.clear()
	_verified_variants.clear()
	described.clear()
	_style_lock.lock()
	_styles_root = ""
	_styles = []
	_style_lock.unlock()


## {ok, name, entry, nodes} or {ok: false, error}. Lines carry their text, options their label.
static func scene(language: String, name: String) -> Dictionary:
	if Campaigns.is_composition(name):
		var need := Campaigns.requirement(name)
		if need.is_empty():
			return {"ok": false, "error": "The required story composition is unavailable."}
		var key: String = _key(language, name) + "|" + need.revision
		if not _scenes.has(key):
			var composed := Campaigns.composed_scene(language, name, read)
			if not composed.ok:
				last_error = composed.error
				return composed
			_keep(key, composed)
		return _scenes[key]
	if Campaigns.is_branch(name):
		var requirement := Campaigns.requirement(name)
		var stamp: String = _key(language, requirement.id) + "|" + requirement.revision
		var branch_key: String = stamp + "|" + name
		if not _scenes.has(branch_key):
			var base := func(chapter: String): return scene(language, chapter)
			if not _verified_variants.has(stamp):
				var verified := Campaigns.verify_variant(name, base)
				if not verified.ok:
					last_error = verified.error
					return verified
				_verified_variants[stamp] = true
			var branch := Campaigns.branch_scene(name, base)
			if not branch.ok:
				last_error = branch.error
				return branch
			_keep(branch_key, branch)
		return _scenes[branch_key]
	if Campaigns.is_custom(name):
		return Campaigns.scene(name, language)
	language = _story_locale(language)
	var key := _key(language, name)
	if _pending.has(key):
		_take(key)
	if not _scenes.has(key):
		var loaded := _read(language, name)
		if not loaded.ok:
			last_error = loaded.error
			return loaded
		_keep(key, loaded)
		return loaded
	_keep(key, _scenes[key])
	return _scenes[key]


## Reads a scene without keeping it. Workers share only the immutable font style table.
static func read(language: String, name: String) -> Dictionary:
	if Campaigns.is_composition(name):
		return Campaigns.composed_scene(language, name, read)
	if Campaigns.is_branch(name):
		return Campaigns.branch_scene(name, func(chapter: String): return _read(_story_locale(language), chapter))
	if Campaigns.is_custom(name):
		return Campaigns.scene(name, language)
	return _read(_story_locale(language), name)


## Takes a scene read elsewhere with read().
static func adopt(language: String, loaded: Dictionary) -> void:
	if loaded.get("ok", false):
		_keep(_key(_story_locale(language), loaded.name), loaded)


## Reads a scene on a worker, so that reaching it does not wait.
static func prefetch(language: String, name: String) -> void:
	if Campaigns.is_custom(name):
		return
	language = _story_locale(language)
	var key := _key(language, name)
	if _scenes.has(key) or _pending.has(key):
		return
	var result := {}
	var task := WorkerThreadPool.add_task(func() -> void: result.scene = _read(language, name))
	_pending[key] = {"task": task, "result": result}


## Whether a scene is there to be had without reading it.
static func loaded(language: String, name: String) -> bool:
	if Campaigns.is_custom(name):
		return true
	var key := _key(_story_locale(language), name)
	if _pending.has(key) and WorkerThreadPool.is_task_completed(_pending[key].task):
		_take(key)
	return _scenes.has(key)


static func finish_prefetches() -> void:
	for key: String in _pending.keys():
		_take(key)


static func _take(key: String) -> void:
	var job: Dictionary = _pending[key]
	WorkerThreadPool.wait_for_task_completion(job.task)
	_pending.erase(key)
	var read: Dictionary = job.result.get("scene", {})
	if read.get("ok", false):
		_keep(key, read)


## Puts a scene at the recent end and lets go of the oldest beyond the limit. Whoever is playing one
## holds it itself.
static func _keep(key: String, scene_read: Dictionary) -> void:
	_scenes.erase(key)
	_scenes[key] = scene_read
	while _scenes.size() > Limits.SCENES:
		_scenes.erase(_scenes.keys()[0])


static func _story_locale(language: String) -> String:
	return language if Campaigns.locales != null and Campaigns.locales.supports("story", language) else _normal(language)


static func _normal(language: String) -> String:
	return "en" if language == "en" else "jp"


static func _key(language: String, name: String) -> String:
	return "%s|%s|%s" % [game_root, language, name]


## The screen as each line of a scene leaves it, for loading its textures ahead.
static func pictures(loaded: Dictionary) -> Array:
	var stage := Stage.new()
	var states: Array = []
	for node: Dictionary in loaded.nodes:
		stage.play(node.cues)
		stage.complete()
		stage.play(node.get("after", []))
		stage.complete()
		states.append(stage.state())
	return states


static func _read(language: String, name: String) -> Dictionary:
	var translate := Campaigns.locales != null and Campaigns.locales.supports("story", language)
	var source := "jp" if translate else language
	var imported: Dictionary = Importer.ensure(game_root, source, name)
	if not imported.ok:
		return imported
	var path := Localized.script(game_root, source, name)
	var parsed := Reader.new().read_text_table(FileAccess.get_file_as_bytes(path))
	if not parsed.get("ok", false):
		return {"ok": false, "error": "%s: %s" % [path, parsed.get("error", "invalid script")]}
	var strings: Array = parsed.constant_strings
	# ensure() parses a fresh manifest for this read, including worker reads. Enrich those
	# nodes directly instead of duplicating the complete graph and all of its cue arrays.
	var nodes: Array = imported.manifest.nodes
	var marks := InlineMarks.new()
	var mismatch := {"ok": false, "error": "%s does not match %s" % [Importer.manifest_path(source, name), path]}
	for node: Dictionary in nodes:
		if node.type == "choice":
			for option_index in node.options.size():
				var option: Dictionary = node.options[option_index]
				if option.text_index >= strings.size():
					return mismatch
				option["text"] = strings[option.text_index]
				if translate:
					option.text = Campaigns.locales.resolve_story(language, name,
						"%s.%d" % [str(node.id).get_slice(":", 1), option_index + 1], option.text)
		if node.type != "line":
			continue
		if node.text_index >= strings.size() or node.speaker_index >= strings.size():
			return mismatch
		var text: String = strings[node.text_index]
		for more: int in node.get("add_indices", []):
			if more >= strings.size():
				return mismatch
			text += strings[more] # AddMessage: the line goes on in the same window
		if not node.voice.is_empty():
			text = text.trim_prefix("@v@v" + node.voice) if text.begins_with("@v@v" + node.voice) \
				else text.trim_prefix("@v" + node.voice)
		var line := _markup(text, marks)
		# A control code is @ and a letter; "@&$%$#!!!" in the English script is a bleeped swear word.
		if "@" in line.text and marks.unknown.search(line.text) != null:
			# The story stops at this line, as it does at an unknown command.
			push_warning("%s: unknown text markup at %s: %s" % [path, node.id, line.text])
			node.blocked.append("text markup")
		node.merge(line)
		node["speaker"] = strings[node.speaker_index]
		if translate:
			var ordinal := str(node.id).get_slice(":", 1)
			var translated := Campaigns.locales.resolve_story(language, name, ordinal, line.text)
			var layout := Campaigns.locales.resolve_story(language, name, ordinal + ".layout", "")
			apply_translated_line(node, line, translated, layout, marks)
			node.speaker = Campaigns.locales.resolve_speaker(language, name, ordinal, node.speaker)
	return {"ok": true, "name": name, "entry": imported.manifest.entry, "nodes": nodes}


## Layout relocates only native pauses and voice markers to translated
## glyph offsets. It cannot add commands, change voice times or alter
## pacing inherited from the original graph. Plain overlays still work.
static func apply_translated_line(node: Dictionary, original: Dictionary, translated: String,
		layout: String, marks: InlineMarks = null) -> bool:
	if translated != original.text:
		node.text = translated
		node["localized_wrap"] = true
		node.stops = []
		node.ruby = []
		node.voice_marks = []
	if layout.is_empty() or VOICE_MARK in layout:
		return false
	if marks == null:
		marks = InlineMarks.new()
	var unmarked := marks.time.sub(layout, "", true).replace("@n", "").replace("@p", "")
	if "@" in unmarked:
		return false
	var mapped := _markup(layout, marks)
	if marks.layout_space.sub(mapped.text.strip_edges(), " ", true) != marks.layout_space.sub(translated.strip_edges(), " ", true) \
			or mapped.stops.size() != original.stops.size() \
			or mapped.voice_marks.size() != original.voice_marks.size():
		return false
	for i in mapped.voice_marks.size():
		if mapped.voice_marks[i].ms != original.voice_marks[i].ms:
			return false
	node.text = mapped.text
	node.stops = mapped.stops
	node.voice_marks = mapped.voice_marks
	return true


## The font styles of system.dat (fields 840-1103: 24 rows of width, height, glyph spacing, line spacing,
## four unused fields and a colour). The engine copies them to 0x9acdc4 (FUN_00680180 gives the message window
## its row; row 2, 36x40, is the story's). Cached per game root; empty when the file cannot be read.
static func font_styles() -> Array:
	_style_lock.lock()
	if _styles_root != game_root:
		_styles = _read_font_styles(game_root)
		_styles_root = game_root
	var styles := _styles
	_style_lock.unlock()
	return styles


static func _read_font_styles(root: String) -> Array:
	var styles := []
	var table: Dictionary = load("res://config/button_table.gd").new().load_table(
		root.path_join("config/system.dat"))
	if table.get("ok", false) and not table.rows.is_empty():
		var fields: Array = table.rows[0]
		for start in range(840, mini(fields.size(), 1104) - 10, 11):
			styles.append(Vector2i(int(fields[start]), int(fields[start + 1])))
	styles.make_read_only()
	return styles


## Compiled once per scene read and never shared across prefetch workers.
class InlineMarks:
	var time := RegEx.create_from_string("@t([0-9]{4})")
	var expression := RegEx.create_from_string("@h([A-Z]+_[A-Z0-9][0-9]{3}[A-Z]{2}[0-9]?)?")
	var speed := RegEx.create_from_string("@m([0-9]{2})")
	var ruby := RegEx.create_from_string("@r([^@]+)@([^@]*)@")
	var size := RegEx.create_from_string("@s[0-9]{4}")
	var unknown := RegEx.create_from_string("@[A-Za-z]")
	var layout_space := RegEx.create_from_string("\\s+")


## The script's inline marks: @n new line, @p pause for a click, @k held line, @sWWHH glyph cell (36x40 is
## the story's), @s00NN the font style of row NN-1 (@s0001 the small muttering one, @s0003 the normal one:
## FUN_00686330), @rBASE@READING@ furigana. @t becomes a voice time; @h expressions are handled at import.
static func _markup(raw: String, marks: InlineMarks = null) -> Dictionary:
	if marks == null:
		marks = InlineMarks.new()
	# @tNNNN is a time of the line's voice in centiseconds (FUN_00686470, FUN_00686dd0): it stays in the text
	# as a placeholder until the glyph it stands before is known.
	var voice_times: Array[int] = []
	for found_time: RegExMatch in marks.time.search_all(raw):
		voice_times.append(found_time.get_string(1).to_int() * 10)
	raw = marks.time.sub(raw, VOICE_MARK, true)
	raw = marks.expression.sub(raw, "", true)
	# @mNN sets the typing speed of the line (0..32, two decimal digits: FUN_006842e0 maps m to 0x685930,
	# which stores it where the per-glyph delay `0x20 - speed` reads it, FUN_00683bb0). @a puts the line in
	# the engine's self-advancing state (0x10, FUN_00684d80), whose wait is the Auto mode's (FUN_005b3ee0).
	var text_speed := -1
	var found_speed := marks.speed.search(raw)
	if found_speed != null:
		text_speed = clampi(found_speed.get_string(1).to_int(), 0, 32)
		raw = raw.replace(found_speed.get_string(), "")
	var auto_advance := "@a" in raw
	raw = raw.replace("@a", "")
	var ruby: Array = [] # {from, count} in drawn glyphs, with the reading
	var annotation := marks.ruby
	var found := annotation.search(raw)
	while found != null:
		var before := raw.left(found.get_start())
		if not found.get_string(2).is_empty():
			ruby.append({"from": _glyphs_in(before), "count": _glyphs_in(found.get_string(1)), "text": found.get_string(2)})
		raw = before + found.get_string(1) + raw.substr(found.get_end())
		found = annotation.search(raw)
	# Every @s of the scripts opens the line; the only later ones are @s0003, back to the normal style at its end.
	var glyph_scale := Vector2.ONE
	if raw.begins_with("@s") and raw.substr(2, 4).is_valid_int():
		var cell := Vector2i(raw.substr(2, 2).to_int(), raw.substr(4, 2).to_int())
		if cell.x == 0:
			var styles := font_styles()
			cell = styles[cell.y - 1] if cell.y >= 1 and cell.y <= styles.size() else Vector2i(36, 40)
		glyph_scale = Vector2(cell.x / 36.0, cell.y / 40.0)
		raw = raw.substr(6)
	raw = marks.size.sub(raw, "", true)
	var text := ""
	var stops: Array[int] = [] # glyphs shown before each pause
	var parts := raw.replace("@k", "").split("@p")
	for index in parts.size():
		var part := parts[index]
		if index > 0:
			stops.append(_glyphs_in(text)) # the text goes on in the same line (recorded in English)
		text += part.replace("@n", "\n")
	var voice_marks: Array = [] # {glyph, ms}: the glyphs from `glyph` on wait for the voice to reach `ms`
	var mark_at := text.find(VOICE_MARK)
	while mark_at >= 0:
		voice_marks.append({"glyph": _glyphs_in(text.left(mark_at)), "ms": voice_times[voice_marks.size()]})
		mark_at = text.find(VOICE_MARK, mark_at + 1)
	text = text.replace(VOICE_MARK, "")
	return {"text": text, "stops": stops, "glyph_scale": glyph_scale, "ruby": ruby, "text_speed": text_speed,
			"auto_advance": auto_advance, "voice_marks": voice_marks}


## How many glyphs a piece of text draws: marks and spaces draw nothing.
static func _glyphs_in(piece: String) -> int:
	for mark in ["@n", "@p", "@k", "\n", " ", VOICE_MARK]:
		piece = piece.replace(mark, "")
	if piece.begins_with("@s"):
		piece = piece.substr(6)
	return piece.length()
