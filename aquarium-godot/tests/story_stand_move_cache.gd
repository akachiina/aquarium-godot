extends SceneTree
## Regression: cache validation used to reject a movement that the importer
## emits and the stage already knows how to execute.
const GraphData := preload("res://story/story_graph_data.gd")
const Commands := preload("res://installation/story_commands.gd")
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const Importer := preload("res://installation/story_importer.gd")
const SCENE := "synthetic_stand_move"
var failures := 0


func _initialize() -> void:
	var source := 107
	var destination := 108
	var from_camera := {"camera": "x", "offset": 400}
	var target := {"stand": source, "axis": "x", "offset": 120, "target": true}
	var live := {"stand": source, "axis": "x", "offset": 20}
	var delta := {"stand": source, "axis": "x", "offset": 20, "minus_target": true}
	var relative := {"stand": source, "axis": "x", "offset": 20, "minus": "x"}
	for value: Variant in [15, from_camera, target, live, delta, relative, 99999]:
		var cue: Variant = Commands.cue(0x125, [destination, 0, value, 99999, 0, 1])
		_check(cue is Dictionary, "Importer accepts the supported coordinate: %s" % [value])
		if cue is Dictionary:
			var reader := GraphData.new()
			_check(reader.parse(JSON.stringify(_manifest(cue))).is_empty(), "Cache round trip: %s" % [value])
	var invalid: Array = [
		{"stand": source, "axis": "x"},
		{"stand": source, "axis": "y", "offset": 20},
		{"stand": source, "axis": "x", "offset": 2.7},
		{"stand": "107", "axis": "x", "offset": 20},
		{"stand": source, "axis": "x", "offset": 20, "minus": "z"},
		{"stand": source, "axis": "x", "offset": 20, "target": "yes"},
		{"camera": "y", "offset": 0},
	]
	for value: Variant in invalid:
		_check(Commands.cue(0x125, [destination, 0, value, 99999, 0, 1]) == null, "Reject unsupported source: %s" % [value])
		var broken := _manifest({"c": "stand_move", "place": destination, "frames": 0, "ease": 0,
			"queued": false, "wait": false, "x": value, "y": null})
		_check("malformed stand_move cue: x" in GraphData.new().parse(JSON.stringify(broken)),
			"Reject malformed cache: %s" % [value])
	var movement: Dictionary = Commands.cue(0x125, [destination, 0, target, 99999, 0, 1])
	var compiled := _manifest(movement)
	var data := GraphData.new()
	if data.parse(JSON.stringify(compiled)).is_empty():
		var read: Dictionary = data.manifest
		read["ok"] = true
		read["name"] = SCENE
		for language: String in ["jp", "en"]:
			var load_scene := func(_language: String, _scene: String) -> Dictionary: return read
			var runner := Runner.new(language, load_scene)
			_check(runner.start(SCENE).kind == "line", language + ": play before the move")
			var next := runner.advance()
			_check(next.kind == "line" and runner.lines.back().id == SCENE + ":0001",
				language + ": advance across the previously rejected move")
			var save := {"version": 2, "language": language, "scene": SCENE, "beat": SCENE + ":0001",
				"text_complete": true, "entry": {}, "choices": [], "flags": {}, "history": []}
			for full: bool in [true, false]:
				var loaded := Runner.new(language, load_scene)
				var restored := loaded.restore(save, full)
				_check(restored, language + ": restore a prior-format save after the move")
				if restored:
					var stage := Stage.new()
					stage.restore(loaded.picture())
					var stand: Dictionary = stage.picture().stands.get(destination, {})
					_check(stand.get("x") == 520.0 and stand.get("y") == 50.0, language + ": preserve the relative move and kept axis")
	else:
		_check(false, "The chapter cache must be readable before playback and restore")
	var args := OS.get_cmdline_user_args()
	if args.size() == 1:
		var scenes := Importer.scenes(args[0])
		_check(not scenes.is_empty(), "Installed script audit requires original assets")
		var result := Importer.ensure_all(args[0])
		_check(result.ok and result.skipped.is_empty(), "Installed cache audit: %s" % [result])
		print("Installed audit: %d scene/language pairs" % (scenes.size() * 2))
	print("Stand move cache: %d failures" % failures)
	quit(int(failures != 0))


func _manifest(move: Dictionary) -> Dictionary:
	var show := func(place: int) -> Dictionary:
		return {"c": "stand", "place": place, "row": 1, "character": 0, "file": "fixture.spm", "page": 0,
			"from": 0, "frames": 0, "ease": 0, "wait": false}
	var line := func(index: int, next: int, cues: Array) -> Dictionary:
		return {"type": "line", "id": "%s:%04d" % [SCENE, index], "next": next, "cues": cues,
			"voice": "", "after": [], "text": "Fixture", "text_index": index, "character": 0,
			"speaker_index": -1, "gaps": [], "blocked": []}
	return {"version": GraphData.VERSION, "scene": SCENE, "sha256": "fixture", "entry": 0,
		"nodes": [line.call(0, 1, [show.call(107), show.call(108), Commands.cue(0x125, [107, 0, 400, 0, 0, 0]),
			Commands.cue(0x125, [108, 0, 0, 50, 0, 0])]),
			line.call(1, 2, [move]), {"type": "end", "cues": [], "gaps": [], "blocked": []}]}


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + message)
