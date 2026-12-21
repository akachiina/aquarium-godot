extends RefCounted
## Converts an original script into a native scene graph, once. Playback only reads the result.

const Reader := preload("res://story/nexas_script_reader.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const Commands := preload("res://installation/story_commands.gd")
const MovieInfo := preload("res://installation/movie_info.gd")
const Evaluator := preload("res://installation/story_evaluator.gd")
const Context := preload("res://installation/story_import_context.gd")
const StandCatalog := preload("res://installation/stand_catalog.gd")
const WAIT_MESSAGE := 0x84
const GraphData := preload("res://story/story_graph_data.gd")
const SCENE := "aqu_01_01"
const MENU_CALLS := [0x74, 0x75] # add an option, show the menu
const DIRECTORY := "user://story"
const STAMP := DIRECTORY + "/prepared" # the version of the data every scene was converted to
const LANGUAGES := ["en", "jp"]

# Beat IDs used by saves made with the earlier hand-written table, in beat order. Frozen.
const LEGACY_ALIASES := [
	"sea_of_fire", "resigned_to_fate", "treize_trapped", "emilie_apology",
	"emilie_retribution", "emilie_cliff", "emilie_regret", "treize_no_regrets",
	"treize_love", "emilie_master", "treize_emilie", "emilie_pain", "treize_jump",
	"emilie_fear", "emilie_follow", "treize_promise", "emilie_yes", "into_the_abyss",
	"theo_reads", "theo_disagrees", "theo_closes_book", "borrowed_novel",
	"theo_on_fiction", "theo_on_afterlife", "theo_yawns", "theo_drowsy",
	"theo_gets_up", "theo_hopes_to_sleep", "theo_remembers_nightmare",
	"theo_nightly_nightmare", "theo_sleeps_lightly", "theo_wishes_for_a_dream",
	"beach_arrival", "beach_waves", "beach_summertime", "child_theo_no_play",
	"child_theo_book", "child_theo_father", "child_theo_words",
	"child_theo_expectations", "girl_asks_about_book",
]

static func manifest_path(language: String, scene := SCENE) -> String:
	var prefix := ""
	if OS.get_environment("AQUARIUM_AUDIT_PROVENANCE") == "1":
		# A decoder-less headless run omits full video cues. Never let it poison
		# the graph of a later graphical or decoder-enabled audit.
		prefix = "audit-vlc-" if ClassDB.class_exists("VLCMediaPlayer") else "audit-no-vlc-"
	return DIRECTORY.path_join("%s%s_%s.json" % [prefix, scene, "en" if language == "en" else "jp"])


## Returns {ok, manifest} from a valid cached manifest, generating it again when needed.
static func ensure(root: String, language: String, scene := SCENE) -> Dictionary:
	var script := Localized.script(root, language, scene)
	if not FileAccess.file_exists(script):
		return {"ok": false, "error": "Missing original script: " + script}
	var path := manifest_path(language, scene)
	var data := GraphData.new()
	if FileAccess.file_exists(path) and data.parse(FileAccess.get_file_as_string(path)).is_empty() \
			and data.manifest.sha256 == FileAccess.get_sha256(script):
		return {"ok": true, "manifest": data.manifest}
	var built := build_scene(root, language, scene)
	if not built.ok:
		return built
	var validation := GraphData.validate(built.manifest)
	if not validation.is_empty():
		return {"ok": false, "error": "%s: %s" % [path, validation]}
	var written := _write(built.manifest, path)
	if not written.is_empty():
		return {"ok": false, "error": written}
	# Read it back so a fresh and a cached manifest have the same types.
	var problem := data.parse(FileAccess.get_file_as_string(path))
	if not problem.is_empty():
		return {"ok": false, "error": "%s: %s" % [path, problem]}
	var lines: Array = data.manifest.nodes.filter(func(node: Dictionary) -> bool: return node.type == "line")
	print("Story import (%s, %s): %d lines, %d nodes with commands not implemented" % [scene, data.manifest.language,
		lines.size(), data.manifest.nodes.filter(func(node: Dictionary) -> bool: return not node.blocked.is_empty()).size()])
	return {"ok": true, "manifest": data.manifest, "built": true}


## Retires every converted graph and the pass stamp. A graph also depends on movie headers, tables, voices
## and sounds from other packs, which its script hash does not cover, so the installer calls this before it
## extracts any pack again. The folder is renamed first: an interruption cannot leave old graphs that look
## current, and the next pass rebuilds them all from the new files. Never called at startup.
static func discard_prepared(directory := DIRECTORY) -> bool:
	var retired := directory + ".retired"
	if not _remove_folder(retired):
		return false
	if DirAccess.dir_exists_absolute(directory) and DirAccess.rename_absolute(directory, retired) != OK:
		return false
	return _remove_folder(retired)


static func _remove_folder(path: String) -> bool:
	if not DirAccess.dir_exists_absolute(path):
		return true
	for file: String in DirAccess.get_files_at(path):
		if DirAccess.remove_absolute(path.path_join(file)) != OK:
			return false
	for folder: String in DirAccess.get_directories_at(path):
		if not _remove_folder(path.path_join(folder)):
			return false
	return DirAccess.remove_absolute(path) == OK


## The story scripts of an installation, without the developer's command demonstrations.
static func scenes(root: String) -> Array:
	var names: Array = []
	for file: String in DirAccess.get_files_at(root.path_join("script")):
		if file.to_lower() == "__global.bin": # NeXAS global variable definitions, not a scene
			continue
		if file.ends_with(".bin") and not file.ends_with("_en.bin") and not file.begins_with("script"):
			names.append(file.get_basename())
	return names


## Whether every scene has been gone through for this version of the data.
static func prepared() -> bool:
	return FileAccess.file_exists(STAMP) and FileAccess.get_file_as_string(STAMP) == str(GraphData.VERSION)


## Converts every scene not converted yet, in both languages, so that play never has to. It may run on
## a worker thread. `progress` is (done, total). A script that cannot be converted is listed in
## `skipped` ({scene, language, error}) and does not stop the others. `stop` is asked before each
## script: when it says true the pass ends there, not marked as done.
static func ensure_all(root: String, progress := Callable(), only: Array = [], stop := Callable()) -> Dictionary:
	var names := only if not only.is_empty() else scenes(root)
	if names.is_empty():
		return {"ok": false, "converted": 0, "skipped": [], "error": "No story scripts in " + root}
	var converted := 0
	var skipped: Array = []
	var done := 0
	for scene: String in names:
		for language: String in LANGUAGES:
			if stop.is_valid() and stop.call():
				return {"ok": false, "converted": converted, "skipped": skipped, "error": "Stopped"}
			var result := ensure(root, language, scene)
			if not result.ok:
				skipped.append({"scene": scene, "language": language, "error": result.error})
			elif result.get("built", false):
				converted += 1
			done += 1
			if progress.is_valid():
				progress.call(done, names.size() * LANGUAGES.size())
	if only.is_empty():
		var stamp := FileAccess.open(STAMP, FileAccess.WRITE)
		if stamp == null:
			return {"ok": false, "converted": converted, "skipped": skipped, "error": "Cannot write " + STAMP}
		stamp.store_string(str(GraphData.VERSION))
	return {"ok": true, "converted": converted, "skipped": skipped}


## The manifest of one scene as a graph. `scene` has no language suffix.
static func build_scene(root: String, language: String, scene: String) -> Dictionary:
	var path := Localized.script(root, language, scene)
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "Missing original script: " + path}
	var parsed := Reader.new().parse(FileAccess.get_file_as_bytes(path))
	if not parsed.get("ok", false):
		return {"ok": false, "error": "%s: %s" % [path, parsed.get("error", "invalid script")]}
	var graph := scene_graph(parsed, scene, context_for(root), root.path_join("voice"))
	if not graph.ok:
		return {"ok": false, "error": "%s: %s" % [path, graph.error]}
	return {"ok": true, "manifest": {
		"version": GraphData.VERSION, "scene": scene, "language": "en" if language == "en" else "jp",
		"source": path.get_file(), "sha256": FileAccess.get_sha256(path),
		"entry": graph.entry, "nodes": graph.nodes,
	}}


## An untouched engine that knows the installed game's standing sprites.
static func context_for(root: String) -> RefCounted:
	var context := Context.new()
	Commands.movies = MovieInfo.scan(root)
	Commands.sound_root = root
	var catalog: Dictionary = StandCatalog.load_catalog(root)
	if catalog.ok:
		context.catalog = catalog
	else:
		push_warning("Standing sprites unavailable: " + catalog.reason)
	return context


## {ok, entry, nodes}: the evaluator's blocks, cut at every line, with their calls turned into cues.
## `context` is the engine state the script starts from; the default is an untouched engine.
static func scene_graph(script: Dictionary, scene: String, context: RefCounted = null,
		voice_directory := "user://game/voice") -> Dictionary:
	if context == null:
		context = Context.new()
	var catalog: Dictionary = context.catalog
	var audit := OS.get_environment("AQUARIUM_AUDIT_PROVENANCE") == "1"
	var graph := Evaluator.run(script, context, audit)
	if not graph.ok:
		return graph
	_join(graph.blocks)
	var ordinals := _ordinals(script)
	var nodes: Array = []
	var heads := {} # block -> {plane, first: node or -1, forward: block when it has no node}
	var links: Array = [] # [node or option, block] to resolve once every block is placed
	var pending: Array = [[0, {"screen": 0, "captures": {}}]]
	var ids := {}
	while not pending.is_empty():
		var next_block: Array = pending.pop_front()
		var block: int = next_block[0]
		var plane: Dictionary = next_block[1]
		if heads.has(block):
			if heads[block].plane != str(plane):
				return {"ok": false, "error": "Paths reach block %d with different pictures selected" % block}
			continue
		heads[block] = {"plane": str(plane), "first": -1, "forward": -1}
		var made := _block_nodes(graph.blocks[block], plane, scene, ordinals, catalog, voice_directory, audit)
		if not made.ok:
			return made
		var first := nodes.size()
		for node: Dictionary in made.nodes:
			if node.has("id"):
				if ids.has(node.id):
					return {"ok": false, "error": "Two paths run the same line " + node.id}
				ids[node.id] = true
			if node.has("next"):
				node.next = nodes.size() + 1
			nodes.append(node)
		if not made.nodes.is_empty():
			heads[block].first = first
		var exits: Array = made.exits
		if exits.is_empty():
			continue
		if made.nodes.is_empty():
			heads[block].forward = exits[0]
		elif made.nodes.back().type == "choice":
			for option in exits.size():
				links.append([made.nodes.back().options[option], exits[option]])
		else:
			links.append([made.nodes.back(), exits[0]])
		for target: int in exits:
			pending.append([target, plane.duplicate(true)])
	for link: Array in links:
		link[0]["next"] = _first_node(heads, link[1])
		if link[0].next < 0:
			return {"ok": false, "error": "The story goes in a circle without showing anything"}
	var entry := _first_node(heads, 0)
	if entry < 0:
		return {"ok": false, "error": "The scene has nothing to show"}
	return {"ok": true, "entry": entry, "nodes": nodes}


static func _first_node(heads: Dictionary, block: int) -> int:
	var seen := {}
	while heads[block].first < 0 and not seen.has(block):
		seen[block] = true
		block = heads[block].forward
		if block < 0:
			return -1
	return heads[block].first


## Remove the startup choice already handled by the title. Merge blocks with a single
## predecessor so picture-only nodes remain at branch joins.
static func _join(blocks: Array) -> void:
	for block: Dictionary in blocks:
		if block.exit.kind == "choice" and is_language_menu(block.calls):
			block.calls = block.calls.filter(func(call: Dictionary) -> bool: return not call.native in MENU_CALLS)
			block.exit = {"kind": "next", "to": block.exit.to[0]}
	var entries := {0: 1}
	var seen := {0: true}
	var pending: Array = [0]
	while not pending.is_empty():
		var exit: Dictionary = blocks[pending.pop_back()].exit
		var targets: Array = [exit.to] if exit.kind == "next" else exit.to if exit.kind == "choice" else []
		for target: int in targets:
			entries[target] = entries.get(target, 0) + 1
			if not seen.has(target):
				seen[target] = true
				pending.append(target)
	for index: int in seen:
		var block: Dictionary = blocks[index]
		while block.exit.kind == "next" and entries[block.exit.to] == 1:
			var target: Dictionary = blocks[block.exit.to]
			block.calls = block.calls + target.calls
			block.exit = target.exit


## Position of each line and menu among their kind in the main stream: what names them in saves.
static func _ordinals(script: Dictionary) -> Dictionary:
	var counts := {Commands.MESSAGE: 0, MENU_CALLS[1]: 0}
	var ordinals := {}
	for at in script.opcodes.size():
		var native: int = int(script.opcodes[at].arg) & 0xFFFF
		if script.opcodes[at].cmd == Evaluator.OP_CALL and counts.has(native):
			ordinals[at] = counts[native]
			counts[native] += 1
	return ordinals


## {ok, nodes, exits}: one block's nodes, whose "next" inside the block is filled by the caller.
static func _block_nodes(block: Dictionary, plane: Dictionary, scene: String, ordinals: Dictionary,
		catalog: Dictionary, voice_directory: String, audit := false) -> Dictionary:
	var calls: Array = block.calls
	var exit: Dictionary = block.exit
	var nodes: Array = []
	var work := {"cues": [], "gaps": [], "blocked": []}
	var held := false
	var options: Array = []
	var menu := -1
	for call: Dictionary in calls:
		var origin := {}
		if audit:
			origin = _audit_origin(scene, call)
		if call.native == Commands.MESSAGE:
			var indices: Array = call.string_indices
			if not call.has("at") or indices.size() != 4 or indices[3] < 0 or indices[2] < 0:
				return {"ok": false, "error": "A line without constant text"}
			# A held line (@k) stays on screen while what follows it already runs.
			if held:
				nodes.back().after += work.cues
				work.cues = []
			var text := str(call.args[3])
			held = "@k" in text
			for mark: String in Commands.TEXT_GAPS:
				if mark in text and not mark in work.gaps:
					work.gaps.append(mark)
			var line := {"type": "line", "id": "%s:%04d" % [scene, ordinals[call.at]],
				"text_index": indices[3], "speaker_index": indices[2], "voice": _voice(text, voice_directory),
				"character": call.args[0] if call.args[0] is int else -1, # row of fontcolor.dat
				"after": [], "next": -1}
			line.merge(work)
			if not catalog.is_empty():
				# The second argument is the speaker's stand.dat row, taken as the line starts (FUN_005b5a00).
				var said: Variant = call.args[1]
				if said is int and said >= 0 and said < catalog.rows.size():
					line.cues.append(_audit_cue(_expression(0, said, catalog), origin))
					line["portrait"] = catalog.rows[said].get("portrait", "")
					line["portrait_character"] = catalog.rows[said].character
				var changes := expressions(text, catalog)
				if not changes.ok:
					line.blocked.append("@h")
				line.after = changes.cues
				for change: Dictionary in line.after:
					_audit_cue(change, origin)
			if scene == SCENE and ordinals[call.at] < LEGACY_ALIASES.size():
				line["alias"] = LEGACY_ALIASES[ordinals[call.at]]
			nodes.append(line)
			work = {"cues": [], "gaps": [], "blocked": []}
			continue
		# 0x82 adds text to the message already up (the same window and speaker; FUN_0064a6b0 sets wait mode 4
		# as 0x7F does). Only a held line (@k) can be continued: the cues between the two texts run under the
		# first one, and the added text joins it in the library. Their timing at the seam is not measured.
		if call.native == Commands.ADD_MESSAGE and held and not nodes.is_empty() and nodes.back().type == "line" \
				and call.string_indices.size() == 1 and call.string_indices[0] >= 0:
			var first: Dictionary = nodes.back()
			first.after += work.cues
			work.cues = []
			first["add_indices"] = first.get("add_indices", []) + [call.string_indices[0]]
			var more := str(call.args[0])
			held = "@k" in more
			for mark: String in Commands.TEXT_GAPS:
				if mark in more and not mark in first.gaps:
					first.gaps.append(mark)
			if not catalog.is_empty():
				var extra := expressions(more, catalog)
				if extra.ok:
					first.after += extra.cues
					for change: Dictionary in extra.cues:
						_audit_cue(change, origin)
				else:
					first.blocked.append("@h")
			continue
		# 0x84 waits while the message is up (FUN_00628550, mode 4): in a held line, for the click.
		# What follows belongs to the next line.
		if call.native == WAIT_MESSAGE and held:
			nodes.back().after += work.cues
			work.cues = []
			held = false
			continue
		if call.native in MENU_CALLS:
			if call.native == MENU_CALLS[0]:
				# 0x74(key, text, flag): the menu returns the chosen key.
				if call.args.size() != 3 or call.args[0] != options.size() or call.args[2] != 0 \
						or call.string_indices[1] < 0:
					return {"ok": false, "error": "A menu option of an unknown shape: %s" % [call.args]}
				options.append({"text_index": call.string_indices[1], "next": -1})
				continue
			if call.args != [0, 0, 1, 0] or not call.has("at"):
				return {"ok": false, "error": "A menu of an unknown shape: %s" % [call.args]}
			menu = ordinals[call.at]
			continue
		# The engine's own unlocks: SetVisual (FUN_0065d0b0) sets the CG flag of the row it is given, and the BGM handlers
		# (FUN_00640aa0, FUN_00640c50, FUN_00640ea0) the flag of the track, before anything is drawn or played.
		var unlocked := Commands.implicit_unlock(call.native, call.args)
		if not unlocked.is_empty():
			work.cues.append(_audit_cue(unlocked, origin))
		var cue: Variant = _translate(call, plane, catalog)
		if call.native == Commands.AUTOSAVE: # AutoSave(0): taken when the event's first message is up
			cue = {"c": "autosave", "pref": int(call.get("pref", 0))}
		elif call.native == Commands.CANCEL_NEXT_JUMP:
			cue = {"c": "cancel_jump", "pref": int(call.get("pref", 0))}
		var name := Commands.label(call.native)
		if cue == null:
			if not name in work.blocked:
				work.blocked.append(name)
		elif cue.is_empty():
			if (Commands.GAPS.has(call.native) or call.native == Commands.PLAY_MOVIE) and not name in work.gaps:
				work.gaps.append(name)
		else:
			work.cues.append(_audit_cue(cue, origin))
	var terminal := {}
	var exits: Array = []
	match str(exit.kind):
		"next":
			exits = [exit.to]
			if not (work.cues.is_empty() and work.gaps.is_empty() and work.blocked.is_empty()):
				terminal = {"type": "pass", "next": -1}
		"choice":
			if menu < 0 or options.size() != exit.to.size():
				return {"ok": false, "error": "A menu whose options are not all known"}
			exits = exit.to
			terminal = {"type": "choice", "id": "%s:c%02d" % [scene, menu], "options": options}
		"transfer":
			terminal = {"type": "transfer", "scene": str(exit.scene).trim_suffix("_en")}
		"title":
			terminal = {"type": "title"}
		"gap":
			terminal = {"type": "gap", "reason": str(exit.reason)}
		_:
			terminal = {"type": "end"}
	if not terminal.is_empty():
		terminal.merge(work)
		nodes.append(terminal)
	return {"ok": true, "nodes": nodes, "exits": exits}


## START and EXTRA present this menu before entering the localized graph.
static func _audit_origin(scene: String, call: Dictionary) -> Dictionary:
	if call.has("audit_function"):
		return {"scene": scene, "at": call.audit_pc, "native": call.native,
			"occurrence": "%s#fn%d@%d" % [scene, call.audit_function, call.audit_pc]}
	if call.has("at"):
		return {"scene": scene, "at": call.at, "native": call.native,
			"occurrence": "%s@%d" % [scene, call.at]}
	return {}


static func _audit_cue(cue: Dictionary, origin: Dictionary) -> Dictionary:
	if not origin.is_empty():
		cue["audit_origin"] = origin
	return cue


static func is_language_menu(calls: Array) -> bool:
	var options: Array = []
	for call: Dictionary in calls:
		if call.native == MENU_CALLS[0]:
			options.append_array(call.args.filter(func(value: Variant) -> bool: return value is String))
	return options == Localized.OPENING_LABELS


## A command's cue, given the plane the script has selected: {} for no cue, null when it must stop.
static func _translate(call: Dictionary, plane: Dictionary, catalog: Dictionary) -> Variant:
	var native: int = call.native
	var args: Array = call.args
	if native == Commands.SELECT_SCREEN:
		if args.size() == 1 and args[0] is int and args[0] >= 0:
			plane.screen = args[0]
		return {}
	if native == 0x17D and args.size() == 9 and args[1] == Commands.CAPTURE_ROW and args[4] == Commands.CAPTURE_FLAGS:
		plane.captures[args[0]] = true
		return {}
	if native == 0x198 and args.size() == 6 and plane.captures.has(args[0]):
		# Fading the copy of the screen away is a crossfade from what was shown.
		if args[1] is int and args[1] > 0 and args[3] == 0:
			return {"c": "crossfade", "frames": Commands.frames(args[1]), "wait": args[5] != 0}
		return {}
	if native == 0x181 and args.size() > 0:
		if args[0] == -1:
			plane.captures.clear()
		else:
			plane.captures.erase(args[0])
	if plane.screen != 0:
		# Emptying an off-screen plane shows nothing; drawing on one is not supported.
		if (native == 0x98 and args.size() > 0 and args[0] == -1) \
				or (native == 0x9B and args.size() == 6 and args[1] == 100 and args[2] == 100) \
				or (native == 0x100 and args == [0, 0, 0, 0]):
			return {}
	var cue: Variant = Commands.cue(native, args, catalog)
	if cue is Dictionary and cue.get("c", "") == "plane_move" and plane.screen == 0:
		return {} if cue.x == 0 and cue.y == 0 else null # moving the viewer's own plane is not known
	if plane.screen != 0 and cue is Dictionary and cue.get("c", "") in Commands.PICTURE_CUES + ["object", "remove", "plane_move"]:
		if not cue.c in Commands.PLANE_CUES:
			return null
		cue["plane"] = plane.screen
	return cue


## The expression changes written into a line: {ok, cues}. @hNAME gives every sprite of that row's
## character the row, at the time of the @tNNNN before it (centiseconds of the line's voice).
static func expressions(text: String, catalog: Dictionary) -> Dictionary:
	var cues: Array = []
	var at := 0
	for mark: RegExMatch in RegEx.create_from_string("@t([0-9]{4})|@h([A-Z]+_[A-Z0-9][0-9]{3}[A-Z]{2}[0-9]?)?").search_all(text):
		if not mark.get_string(1).is_empty():
			at = mark.get_string(1).to_int()
			continue
		var name := mark.get_string(2)
		if name.is_empty():
			continue
		var row: int = StandCatalog.row_named(catalog, name)
		if row < 0:
			return {"ok": false, "cues": []}
		cues.append(_expression(at, row, catalog))
	return {"ok": true, "cues": cues}


static func _expression(at: int, row: int, catalog: Dictionary) -> Dictionary:
	var found: Dictionary = catalog.rows[row]
	return {"c": "expression", "at": at, "row": row, "character": found.character, "file": found.file,
		"page": found.page, "portrait": found.get("portrait", "")}


static func _voice(text: String, voice_directory := "user://game/voice") -> String:
	if not text.begins_with("@v"):
		return ""
	# The English append has one line written "@v@v100220" (the Japanese one is "@v100220"): read as the one voice.
	var start := 4 if text.begins_with("@v@v") else 2
	var end := start
	while end < text.length() and text[end] >= "0" and text[end] <= "9":
		end += 1
	# A letter can be a voice variant or the first letter of the dialogue, with no separator.
	if end > start and end < text.length() and text[end].to_upper() >= "A" and text[end].to_upper() <= "Z" \
			and text[end] < "\u0080":
		var variant := text.substr(start, end - start + 1).to_lower() + ".ogg"
		if FileAccess.file_exists(voice_directory.path_join(variant)):
			end += 1
	return text.substr(start, end - start)


static func _write(manifest: Dictionary, path: String) -> String:
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return "Cannot create " + path.get_base_dir()
	# Per thread as well: the story may convert a scene while the whole set is being gone through.
	var temporary := "%s.%d.%d.partial" % [path, OS.get_process_id(), OS.get_thread_caller_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return "Cannot write " + path
	var written := file.store_string(JSON.stringify(manifest))
	file.close()
	if not written or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return "Cannot write " + path
	return ""
