extends SceneTree
## RotateSwingObject uses signed turn units and a table of integer sine values.
const Stage := preload("res://story/story_stage.gd")
const Commands := preload("res://installation/story_commands.gd")
const Library := preload("res://story/story_library.gd")
var _fails := 0


func _initialize() -> void:
	await process_frame
	_swing(Commands.cue(0x18B, [500, 100, -10, 10, 0]),
		[[1, -190], [15, -1820], [30, 0], [45, 1820], [60, 0]], "symmetric")
	_swing(Commands.cue(0x18B, [500, 150, 15, 35, 0]),
		[[1, 2732], [15, 3587], [45, 6369]], "positive")
	_swing(Commands.cue(0x18B, [500, 120, -20, -5, 0]),
		[[1, -915], [18, -2275], [36, -3640]], "negative")
	for language: String in ["jp", "en"]:
		var graph := Library.read(language, "aqu_03_06")
		_check(graph.ok, language + " matched script is installed")
		if not graph.ok:
			continue
		var cue := {}
		for beat: Dictionary in graph.nodes:
			if beat.get("id", "") != "aqu_03_06:0003":
				continue
			for native: Dictionary in beat.get("cues", []) + beat.get("after", []):
				if native.c == "sway" and native.from_deg == -10 and native.to_deg == 10:
					cue = native.duplicate()
					cue.id = 500
		_check(not cue.is_empty(), language + " note uses the symmetric native call")
		if not cue.is_empty():
			_swing(cue, [[1, -190], [15, -1820], [45, 1820]], language + " authored note")
	var legacy := Stage.new()
	legacy.play([{"c": "icon", "id": 500, "name": "synthetic.spm", "page": 0, "x": 0, "y": 0}])
	var old := legacy.state()
	old.layers[500]["sway"] = {"frames": 60, "from_deg": -10, "to_deg": 10, "start": 15.0}
	legacy.restore(old)
	legacy.advance(15.0)
	_check(_angle(legacy) == -1820, "previous renderer states rebuild the native start phase")
	print("Story swing: %d failures" % _fails)
	quit(int(_fails > 0))


func _swing(cue: Dictionary, samples: Array, label: String) -> void:
	var stage := Stage.new()
	stage.play([{"c": "icon", "id": 500, "name": "synthetic.spm", "page": 0, "x": 0, "y": 0}, cue])
	_check(_angle(stage) == 0, label + " preserves its initial angle until the first tick")
	var elapsed := 0
	for sample: Array in samples:
		stage.advance(float(sample[0] - elapsed))
		_check(_angle(stage) == sample[1], "%s tick %d: expected %d got %d" %
			[label, sample[0], sample[1], _angle(stage)])
		elapsed = sample[0]


func _angle(stage: Stage) -> int:
	return roundi(float(stage.picture().layers[500].angle) * 65536.0 / 360.0)


func _check(ok: bool, reason: String) -> void:
	if not ok:
		_fails += 1
		push_error(reason)
