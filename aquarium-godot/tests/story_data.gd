extends SceneTree
## Needs an installed profile. Run with an isolated XDG_DATA_HOME: it writes user://story and user://story-test*.

const Importer := preload("res://installation/story_importer.gd")
const GraphData := preload("res://story/story_graph_data.gd")
const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Reader := preload("res://story/nexas_script_reader.gd")
const Stage := preload("res://story/story_stage.gd")
const Commands := preload("res://installation/story_commands.gd")
const Evaluator := preload("res://installation/story_evaluator.gd")
const ROOT := "user://game"

# SHA-256 of "id|text_index|speaker_index|voice" lines, computed independently of the importer.
# These pin the canonical IDs: a change here breaks existing saves.
const GOLDEN := {
	"en": "b25a6c742d394f0cd970f1f67445dac7ad3e1e97a62ed96acbef3e2b96561312",
	"jp": "cd3b216d3635e63b90b3638ddcc97a8d73f4c6c156f7a3f3ca728540c4a45e38",
}

# One settled state per line, identical across both scripts. Keep the authored SE loop
# levels and the Q8.8 ScaleSwingObject multipliers in this fingerprint.
const STATES := "3042a22ea76a199bb21c5d68c2f301e5477a47e3e2200313c25af11a9e491048"

var _failures := 0
var _completed := 0


func _initialize() -> void:
	var en := _check_manifest("en")
	var jp := _check_manifest("jp")
	# A script error aborts a helper without failing it, so an empty result must count as a failure.
	check(not en.is_empty() and not jp.is_empty(), "The importer produced no manifest")
	if not en.is_empty() and not jp.is_empty():
		_check_alignment(en, jp)
		_check_stage(en)
		_check_demo_fixtures()
		_check_control_flow_is_rejected()
		_check_cache()
		_check_prepared()
		_check_adapter()
		_check_saves()
		_check_no_silent_skips(jp)
		_check_functions_are_not_mapped(en, jp)
	check(_completed == 11, "A check stopped before its end (%d of 11 finished)" % _completed)
	if _failures == 0:
		print("Story data checks passed")
	quit(0 if _failures == 0 else 1)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _check_manifest(language: String) -> Dictionary:
	var built: Dictionary = Importer.build_scene(ROOT, language, "aqu_01_01")
	check(built.get("ok", false), "Import %s failed: %s" % [language, built.get("error", "")])
	if not built.get("ok", false):
		return {}
	var manifest := _flatten(built.manifest)
	var rows := PackedStringArray()
	for beat: Dictionary in manifest.beats:
		rows.append("%s|%d|%d|%s" % [beat.id, beat.text_index, beat.speaker_index, beat.voice])
	check(rows.size() == 234, "%s must have 234 messages, saw %d" % [language, rows.size()])
	check("\n".join(rows).sha256_text() == GOLDEN[language], "Canonical beat IDs changed for " + language)
	var blocked: Array = []
	for beat: Dictionary in manifest.beats:
		blocked.append_array(beat.blocked.filter(func(name: String) -> bool: return not name in blocked))
	check(blocked.is_empty(), "Every line of the opening must be playable: %s" % [blocked])
	check(manifest.beats[3].alias == "emilie_apology", "Legacy aliases must follow beat order")
	return manifest


## The opening, which has a single path, as a list of its lines with everything on the way to each.
static func _flatten(manifest: Dictionary) -> Dictionary:
	var beats: Array = []
	var cues: Array = []
	var gaps: Array = []
	var blocked: Array = []
	var index: int = manifest.entry
	while index >= 0:
		var node: Dictionary = manifest.nodes[index]
		cues += node.cues
		gaps += node.gaps
		blocked += node.blocked
		if node.type == "line":
			var beat := node.duplicate()
			beat.merge({"cues": cues, "gaps": gaps, "blocked": blocked}, true)
			beats.append(beat)
			cues = []
			gaps = []
			blocked = []
		index = node.get("next", -1)
	return manifest.merged({"beats": beats, "outro": cues}, true)


## Every command is shown, has no effect for a stated reason, or is a named gap. A choice never vanishes.
func _check_no_silent_skips(japanese: Dictionary) -> void:
	for target: int in Commands.NO_EFFECT.keys() + Commands.GAPS.keys():
		var reason: String = Commands.NO_EFFECT.get(target, Commands.GAPS.get(target, ""))
		check(not reason.is_empty(), "No reason given for " + Commands.label(target))
	for target in [0x74, 0x75, 0x120]:
		check(not Commands.NO_EFFECT.has(target) or target == 0x120, Commands.label(target) + " must not be dropped")
	var script: Dictionary = Reader.new().parse(FileAccess.get_file_as_bytes(ROOT.path_join("script/aqu_01_02.bin")))
	var choices := 0
	var stopped := 0
	for call: Dictionary in Evaluator.linear_calls(script):
		if call.native in [0x74, 0x75]:
			choices += 1
			if Commands.cue(call.native, call.args) == null:
				stopped += 1
	check(choices > 0 and stopped == choices, "The first choice must stop the story: %d of %d" % [stopped, choices])
	var menu: Array = [{"native": 0x74, "args": [0, "日本語", 0]}, {"native": 0x74, "args": [1, "English", 0]}]
	var other: Array = [{"native": 0x74, "args": [0, "はい", 0]}, {"native": 0x74, "args": [1, "いいえ", 0]}]
	check(Importer.is_language_menu(menu) and not Importer.is_language_menu(other),
		"Only the language menu is answered by CONFIG")
	var noted: Array = []
	for beat: Dictionary in japanese.beats:
		noted.append_array(beat.gaps)
	check("0x29" in noted and "0x99" in noted, "Missing behaviour is named on the line it belongs to: %s" % [noted])
	_completed += 1


func _check_functions_are_not_mapped(english: Dictionary, japanese: Dictionary) -> void:
	for target: int in Commands.NO_EFFECT.keys() + Commands.GAPS.keys():
		check(target < 0x8000, "Script functions are evaluated, never listed: " + Commands.label(target))
	var source := FileAccess.get_file_as_string("res://installation/story_commands.gd")
	check(not "FUNCTION" in source, "No cue may be keyed by a script function number")
	for manifest: Dictionary in [english, japanese]:
		var rows := PackedStringArray()
		var data := GraphData.new()
		check(data.parse(JSON.stringify(manifest)).is_empty(), "The manifest must read back")
		for state: Dictionary in _states(data.manifest):
			# The opening has no standing sprite: an empty table is left out of the recorded states.
			if state.stands.is_empty():
				state.erase("stands")
			rows.append(JSON.stringify(_whole_numbers(JSON.parse_string(JSON.stringify(state))), "", true))
		var text := "\n".join(rows)
		if text.sha256_text() != STATES: # leave the states where they can be compared
			FileAccess.open("user://states_now_%s.txt" % manifest.language, FileAccess.WRITE).store_string(text)
		check(text.sha256_text() == STATES, "The %s opening looks different line by line" % manifest.language)
	_completed += 1


## Writes 3.0 as 3, so that a camera set by a pan reads the same as one set outright.
static func _whole_numbers(value: Variant) -> Variant:
	if value is float and value == floorf(value):
		return int(value)
	if value is Dictionary:
		var result := {}
		for key: Variant in value:
			result[str(key)] = _whole_numbers(value[key])
		return result
	if value is Array:
		return value.map(_whole_numbers)
	return value


func _check_alignment(en: Dictionary, jp: Dictionary) -> void:
	# The scripts differ in a few durations; what is left on screen at each line must not.
	var english := _states(en)
	var japanese := _states(jp)
	for index in en.beats.size():
		var a: Dictionary = en.beats[index]
		var b: Dictionary = jp.beats[index]
		if a.id != b.id or a.voice != b.voice or english[index] != japanese[index]:
			check(false, "EN and JP diverge at %s: %s / %s" % [a.id, english[index], japanese[index]])
			return


## State after finishing every cue up to each line.
func _states(manifest: Dictionary) -> Array:
	var stage := Stage.new()
	var states: Array = []
	for beat: Dictionary in manifest.beats:
		stage.play(beat.cues)
		stage.complete()
		stage.play(beat.after)
		stage.complete()
		states.append(stage.state())
	return states


func _check_stage(manifest: Dictionary) -> void:
	var visuals: GDScript = load("res://story/story_visuals.gd")
	check(not visuals.get_script_constant_map().has("CALIBRATION"), "No hand-measured camera framing may remain")
	var beats: Array = manifest.beats
	var states := _states(manifest)
	var first: Dictionary = states[0]
	check(not first.window and first.background.row == 797, "Beat 0 is centered narration over black: %s" % first)
	check(first.loops == {1: "fire02#"}, "Beat 0 must loop the fire: %s" % [first.loops])
	var cliff: Dictionary = states[2].background
	check(states[2].window and cliff.row == 402 and cliff.x == 300 and cliff.y == -180 and cliff.zoom == 90,
		"The cliff pan must end 600 to the right of -300: %s" % cliff)
	var jump: Dictionary = states[12].background
	check(jump.row == 85 and jump.y == -1285, "The jump pan climbs 885 from -400: %s" % jump)
	check(states[31].fade == 1.0 and states[31].loops == {}, "Beat 31 is over black with the clock stopped: %s" % [states[31]])
	check(states[32].fade == 0.0 and states[32].loops == {2: "sea01#"}, "The beach fades in: %s" % [states[32]])
	check(states[41].layers.has(10) and states[41].layers[10].row == 13 and is_equal_approx(states[41].layers[10].scale_x, 1.1),
		"The girl appears as a CG layer at 110%%: %s" % [states[41].layers])
	check(states[43].layers.has(13) and states[43].layers[13].name == "feelicon_怒り.spm", "Anger icon: %s" % [states[43].layers])
	check(states[231].background.gray and not states[230].background.gray, "The parting turns black and white at 231")
	check(states[9].background.row == 403 and beats[9].after.any(func(item: Dictionary) -> bool: return item.c == "background" and item.row == 403) and beats[10].cues.all(func(item: Dictionary) -> bool: return item.c in ["expression", "progress"]),
		"A held line (@k) runs the next change while it stays on screen: %s" % [beats[9]])
	var reveal: Array = beats[2].cues.filter(func(cue: Dictionary) -> bool: return cue.c == "crossfade")
	var after_reveal: int = beats[2].cues.find(reveal[0]) + 1 if reveal.size() == 1 else 0
	check(reveal.size() == 1 and reveal[0].frames == 60 and after_reveal < beats[2].cues.size()
		and beats[2].cues[after_reveal] == {"c": "wait", "frames": 60},
		"fn127 dissolves the old screen and waits for it: %s" % [beats[2].cues])
	var pan: Array = beats[2].cues.filter(func(cue: Dictionary) -> bool: return cue.c == "pan" and cue.frames > 0)
	check(pan.size() == 1 and pan[0].frames == 3000 and not pan[0].wait, "Pan arguments: %s" % [pan])
	_check_camera()
	_check_timeline(beats, states)
	_check_icons(beats, states)


## Timing and shape measured on the original: the anger mark pulses, the "!" runs its queued chain.
func _check_icons(beats: Array, states: Array) -> void:
	var stage := Stage.new()
	stage.restore(states[42])
	stage.play(beats[43].cues)
	stage.finish_blocking()
	check(stage.picture().layers[13].alpha < 0.1 and stage.pulsing(), "The anger mark fades in and keeps pulsing")
	# ScaleSwingObject (0x188) samples a sine, with Q8.8 endpoint multipliers.
	var sizes: Array[int] = []
	for frame in 121:
		sizes.append(roundi(stage.picture().layers[13].scale_x * 256.0))
		stage.advance(1.0)
	var samples := [sizes[0], sizes[1], sizes[12], sizes[15], sizes[30], sizes[45], sizes[60]]
	check(samples == [275, 272, 245, 243, 275, 307, 275],
		"Anger pulse follows the native scale and phase: %s" % [samples])
	check(sizes.min() == 243 and sizes.max() == 307
		and sizes.slice(0, 61) == sizes.slice(60, 121), "Anger pulse repeats every 60 ticks")
	stage.restore(states[74])
	stage.play(beats[75].cues)
	stage.finish_blocking()
	stage.play(beats[75].after)
	var shown: Array = [] # [alpha, x] on every frame until the "!" has faded out; it is removed at the click
	while stage.picture().layers.has(10) and shown.size() < 400 \
			and not (shown.size() > 60 and stage.picture().layers[10].alpha == 0.0):
		var icon: Dictionary = stage.picture().layers[10]
		shown.append([icon.alpha, icon.x])
		stage.advance(1.0)
	check(shown.size() >= 105 and shown.size() <= 112, "The exclamation lasts about 108 frames, saw %d" % shown.size())
	if shown.size() > 100:
		check(shown[0][0] == 0.0 and shown[0][1] == 684 and shown[30][0] == 1.0 and shown[30][1] == 734
			and shown.back()[0] < 0.1, "It fades in, slides right, holds and fades out: %s" % [[shown[0], shown[30], shown.back()]])
	_completed += 1


## Positions read from the original: BG rows move at 80% of the script's values, CG rows at 100%.
func _check_camera() -> void:
	var visuals: RefCounted = load("res://story/story_visuals.gd").new()
	check(visuals.setup("user://game"), "visual.dat must load")
	check(visuals.crop(726, Vector2(300, 0), Vector2.ONE).position == Vector2(833, 333),
		"Study room camera: %s" % visuals.crop(726, Vector2(300, 0), Vector2.ONE))
	check(visuals.crop(321, Vector2(600, 250), Vector2.ONE).position == Vector2(741, 543),
		"CG camera: %s" % visuals.crop(321, Vector2(600, 250), Vector2.ONE))
	var cliff: Rect2 = visuals.crop(402, Vector2(-300, -180), Vector2.ONE * 0.9)
	check(cliff.position.distance_to(Vector2(40, 2046)) < 6.0, "Zoomed cliff camera: %s" % cliff)
	# The engine keeps a background's zoom in 256ths, rounded down: 105 % is 268/256.
	check(visuals.zoom_factor(105.0) == 268.0 / 256.0 and visuals.zoom_factor(100.0) == 1.0, "Background zoom steps")
	_completed += 1


## However a beat's timeline is finished, the picture and sound must end up the same.
func _check_timeline(beats: Array, states: Array) -> void:
	var clicked := Stage.new()
	var ticked := Stage.new()
	var heard: Array = []
	ticked.sound_requested.connect(func(name: String, _volume: int) -> void: heard.append(name))
	for index in beats.size():
		clicked.play(beats[index].cues)
		clicked.finish_blocking()
		clicked.play(beats[index].after)
		clicked.finish_blocking()
		check(not clicked.busy(), "The text must be released at %s" % beats[index].id)
		for part: Array in [beats[index].cues, beats[index].after]:
			ticked.play(part)
			var guard := 0
			while ticked.animating() and guard < 20000:
				ticked.advance(0.97)
				guard += 1
		if clicked.settled_state() != states[index]:
			check(false, "A click at %s must lead to the skipped state:\n%s\n%s" % [beats[index].id, clicked.settled_state(), states[index]])
			return
		if ticked.state() != states[index]:
			check(false, "Playing %s through must reach the skipped state:\n%s\n%s" % [beats[index].id, ticked.state(), states[index]])
			return
	check("book_close1" in heard and "nuno06" in heard, "Timed sounds must be requested: %s" % [heard.size()])
	var waiting := Stage.new()
	waiting.play(beats[0].cues)
	check(waiting.busy(), "The opening waits before its first line")
	waiting.advance(100000.0)
	check(not waiting.busy(), "The wait ends by itself")
	_completed += 1


func _script(name: String) -> Dictionary:
	return Reader.new().parse(FileAccess.get_file_as_bytes(ROOT.path_join("script/%s.bin" % name)))


func _function(script: Dictionary, id: int) -> Array:
	for function: Dictionary in script.functions:
		if function.id == id:
			return function.opcodes.filter(func(op: Dictionary) -> bool: return not op.cmd in [29, 44])
	return []


## The developer demo scripts caption each command; they are the fixtures for what a command does.
func _check_demo_fixtures() -> void:
	var demo := _script("script命令説明")
	var story := _script("aqu_01_01")
	for id in [83, 126]:
		check(not _function(story, id).is_empty() and _function(story, id) == _function(demo, id),
			"Function %d must be the same library code in the demo and the story" % id)
	var captioned := {}
	var pending: Array = []
	for call: Dictionary in Evaluator.linear_calls(demo):
		if call.native == 0x7F:
			captioned[str(call.args[3])] = pending
			pending = []
		else:
			pending.append(call)
	var expected := [["SEを再生。", 0x218, 0, "Knock01"], ["ループSEを再生。", 0x21A, 1, "Dash05#"],
		["ループSEを停止。", 0x21B, 0, 0], ["背景を拡大して表示します。", 0x8053, 3, 150],
		["背景をスクロールさせて表示します。@n立ちグラは位置が補正され、表示されます。", 0x8053, 1, 300]]
	for row: Array in expected:
		var found: Array = captioned.get(row[0], []).filter(
			func(call: Dictionary) -> bool: return call.native == row[1])
		check(not found.is_empty() and found[-1].args[row[2]] == row[3],
			"Demo '%s' must use 0x%X with argument %d = %s" % [row[0], row[1], row[2], row[3]])
	_completed += 1


func _check_control_flow_is_rejected() -> void:
	var script := _script("aqu_01_01_en")
	var opcodes: Array = script.opcodes.duplicate()
	opcodes.insert(opcodes.size() / 2, {"cmd": 65, "arg": 0})
	script["opcodes"] = opcodes
	var result: Dictionary = Importer.scene_graph(script, "aqu_01_01")
	check(not result.get("ok", true) or result.nodes.any(func(node: Dictionary) -> bool: return node.type == "gap"),
		"A flow the importer cannot follow must be rejected or end in a named gap")
	_completed += 1


## Every scene is converted before play, so that reaching one never converts it.
func _check_prepared() -> void:
	var scenes := Importer.scenes(ROOT)
	check("__global" not in scenes and "aqu_01_01" in scenes, "The global variable table is not a story scene")
	if FileAccess.file_exists(ROOT.path_join("script/__global.bin")):
		check(not Importer.build_scene(ROOT, "jp", "__global").ok, "The scene reader still rejects non-script data")
	var fixture := "user://story-test-discovery-%d" % OS.get_process_id()
	var directory := fixture.path_join("script")
	DirAccess.make_dir_recursive_absolute(directory)
	var malformed := directory.path_join("broken_example.bin")
	var file := FileAccess.open(malformed, FileAccess.WRITE)
	file.store_string("not a scene")
	file.close()
	check("broken_example" in Importer.scenes(fixture) and not Importer.build_scene(fixture, "jp", "broken_example").ok,
		"An unfamiliar malformed scene is still discovered and reported, not silently skipped")
	DirAccess.remove_absolute(malformed)
	DirAccess.remove_absolute(directory)
	DirAccess.remove_absolute(fixture)
	var steps: Array = []
	var first: Dictionary = Importer.ensure_all(ROOT, func(done: int, total: int) -> void: steps.append([done, total]))
	check(first.ok and not steps.is_empty() and steps.back()[0] == steps.back()[1] and steps.back()[1] > 80,
		"Both languages of every scene are gone through: %s" % [steps.back() if not steps.is_empty() else []])
	check(Importer.prepared(), "And that is remembered")
	DirAccess.remove_absolute(Importer.manifest_path("jp", "aqu_01_02"))
	var again: Dictionary = Importer.ensure_all(ROOT)
	check(again.converted == 1, "Only what is missing is converted: %d" % again.converted)
	check(Importer.ensure_all(ROOT).converted == 0, "A second pass converts nothing")
	var some: Dictionary = Importer.ensure_all(ROOT, Callable(), ["no_such_scene", "aqu_01_01"])
	check(some.ok and some.skipped.size() == 2 and some.skipped[0].scene == "no_such_scene"
		and not str(some.skipped[0].error).is_empty(), "A script that cannot be converted is named, and the rest go on: %s" % [some])
	var stamp := FileAccess.open(Importer.STAMP, FileAccess.WRITE)
	stamp.store_string("0")
	stamp.close()
	check(not Importer.prepared(), "A new version of the data asks for another pass")
	Importer.ensure_all(ROOT)
	# Quitting must not wait for the whole set: it stops between scripts, and is not marked as done.
	DirAccess.remove_absolute(Importer.STAMP)
	var gone: Array = []
	var stopped: Dictionary = Importer.ensure_all(ROOT, func(done: int, _total: int) -> void: gone.append(done), [],
		func() -> bool: return gone.size() >= 3)
	check(not stopped.ok and gone.size() == 3 and not Importer.prepared(), "It can be stopped: %d" % gone.size())
	Importer.ensure_all(ROOT)
	_completed += 1


func _check_cache() -> void:
	var path: String = Importer.manifest_path("en")
	DirAccess.remove_absolute(path)
	check(Importer.ensure(ROOT, "en").get("ok", false) and FileAccess.file_exists(path),
		"A missing manifest must be generated")
	var good := FileAccess.get_file_as_string(path)
	var stale_hash: Dictionary = JSON.parse_string(good)
	stale_hash["sha256"] = "0".repeat(64)
	var stale_version: Dictionary = JSON.parse_string(good)
	stale_version["version"] = 0
	var broken_beat: Dictionary = JSON.parse_string(good)
	broken_beat.nodes[0].erase("cues")
	for bad: String in ["{not json", JSON.stringify(stale_hash), JSON.stringify(stale_version),
			JSON.stringify(broken_beat)]:
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(bad)
		file.close()
		var result: Dictionary = Importer.ensure(ROOT, "en")
		check(result.get("ok", false) and FileAccess.get_file_as_string(path) == good,
			"An invalid or stale manifest must be regenerated: " + bad.left(60))
	var missing: Dictionary = Importer.ensure("user://missing", "en")
	check(not missing.get("ok", true) and "user://missing/script" in str(missing.get("error", "")),
		"A missing script must be diagnosable: %s" % missing)
	var data := GraphData.new()
	check(data.parse(good).is_empty(), "A fresh manifest must validate")
	check(not data.parse(JSON.stringify(broken_beat)).is_empty(), "A node without cues must be rejected")
	_completed += 1


func _check_adapter() -> void:
	Library.invalidate_cache()
	var lines := _opening_lines("en")
	check(lines.size() == 234, "The whole opening is returned, saw %d" % lines.size())
	if lines.size() != 234:
		return
	check(str(lines[0].text).begins_with("—Everything") and lines[3].speaker == "Emilie" \
		and lines[3].voice == "10000" and str(lines[3].text).begins_with("\""), "EN text must come from the script")
	check(lines[0].id == "aqu_01_01:0000", "Lines carry canonical IDs")
	var japanese := _opening_lines("jp")
	check(japanese.size() == 234 and japanese[39].stops == [15] and lines[39].stops.size() == 1,
		"@p pauses inside the line: %s / %s" % [japanese[39].stops, lines[39].stops])
	check(japanese[214].text == "「わかんないの！？」" and japanese[214].glyph_scale.is_equal_approx(Vector2(50.0 / 36.0, 50.0 / 40.0)),
		"@s enlarges the line: %s %s" % [japanese[214].text, japanese[214].get("glyph_scale")])
	check(lines[2].character == 4 and lines[3].character == 4 and lines[18].character == 0 and lines[61].character == 1
		and lines[0].character == 5, "Name colours follow the script's character index: %s" % [lines[3].get("character")])
	var screen: GDScript = load("res://story/story_screen.gd")
	check(screen.indent_of("「きいた」") == "「" and screen.indent_of("地の文") == "" and screen.indent_of("\"Hi\"") == "",
		"Quoted Japanese dialogue hangs its continuation lines")
	check(japanese.all(func(line: Dictionary) -> bool: return not "@" in line.text)
		and lines.all(func(line: Dictionary) -> bool: return not "@" in line.text), "No markup may reach the screen")
	check(japanese.size() == 234 and str(japanese[0].text).begins_with("──辺り"), "JP text must come from the script")
	var save := {"version": 1, "scene": Runner.OLD_SCENE, "beat": "emilie_apology", "text_complete": true}
	check(Runner.describe("", save).get("id") == "aqu_01_01:0003", "Legacy aliases must resolve")
	save["beat"] = "aqu_01_01:0003"
	check(Runner.describe("jp", save).get("id") == "aqu_01_01:0003", "Canonical IDs must resolve")
	save["beat"] = "aqu_01_01:0999"
	check(Runner.describe("", save).is_empty(), "An unknown beat must not resolve")
	_completed += 1


## The opening's lines as the runner hands them out.
func _opening_lines(language: String) -> Array[Dictionary]:
	var runner := Runner.new(language)
	var step := runner.start()
	while step.kind == "line" and runner.scene_name() == "aqu_01_01":
		step = runner.advance(false)
		if step.kind != "line" or not str(step.line.id).begins_with("aqu_01_01:"):
			break
		runner.advance()
	return runner.lines


func _check_saves() -> void:
	var directory := "user://story-test-saves-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(directory)
	var entry := func(beat: String) -> Dictionary:
		return {"saved_at": 1.0, "snapshot": {"version": 1, "scene": Runner.OLD_SCENE, "beat": beat,
			"text_complete": true}}
	var catalog := {1: entry.call("emilie_apology"), 2: entry.call("aqu_01_01:0999")}
	var file := FileAccess.open(directory.path_join("slots.dat"), FileAccess.WRITE)
	file.store_var(catalog, false)
	file.close()
	Library.invalidate_cache()
	var saves := Saves.new(directory)
	check(saves.peek(1).has("snapshot"), "A legacy save must load")
	check(saves.peek(2).get("locked", false) and not saves.peek(2).has("snapshot"),
		"An unresolved save must be protected, not shown as empty")
	var fresh: Dictionary = entry.call("aqu_01_01:0004").snapshot
	check(not saves.write(2, fresh), "An unresolved save must not be overwritten")
	saves.toggle_lock(2)
	check(not saves.delete_slot(2) and not saves.move_slot(1, 2), "An unresolved save must not be destroyed")
	check(saves.write(3, fresh), "Other slots stay writable")
	check(_stored(directory).get(2) == catalog[2], "Rewriting the catalog must keep the unresolved entry")
	# Without any story data nothing resolves, and nothing may be lost.
	Library.game_root = "user://missing"
	Library.invalidate_cache()
	var blind := Saves.new(directory)
	check(not blind.write(1, fresh) and blind.peek(1).get("locked", false), "Without data, saves stay protected")
	blind.toggle_lock(5)
	check(_stored(directory).get(1) == catalog[1] and _stored(directory).get(2) == catalog[2],
		"Saves must survive a session without story data")
	Library.game_root = ROOT
	Library.invalidate_cache()
	check(blind.peek(1).has("snapshot"), "Saves reappear once the data is back")
	_completed += 1


func _stored(directory: String) -> Dictionary:
	var file := FileAccess.open(directory.path_join("slots.dat"), FileAccess.READ)
	return file.get_var(false) if file != null else {}
