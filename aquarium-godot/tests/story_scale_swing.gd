extends SceneTree
## ScaleSwingObject applies two native Q8.8 multipliers to the underlying scales.
const Stage := preload("res://story/story_stage.gd")
const Commands := preload("res://installation/story_commands.gd")
const Library := preload("res://story/story_library.gd")
const EXPECTED := [[0, 275, 288], [1, 272, 286], [12, 245, 269], [15, 243, 268],
	[30, 275, 288], [45, 307, 307], [60, 275, 288]]
var failures := 0


func _initialize() -> void:
	await process_frame
	var cue: Dictionary = Commands.cue(0x188, [13, 100, 95, 105, 120, 120, 0])
	_pulse(cue, "native call")
	for language: String in ["jp", "en"]:
		var graph := Library.read(language, "aqu_01_01")
		var found := false
		if graph.ok:
			for node: Dictionary in graph.nodes:
				if node.get("id") != "aqu_01_01:0043":
					continue
				for action: Dictionary in node.get("cues", []) + node.get("after", []):
					if action.get("c") == "pulse" and action.get("id") == 13:
						_pulse(action, language + " authored anger mark")
						found = true
		_check(found, language + " uses the cue at the authored beat")
	var stage := _icon()
	stage.play([Commands.cue(0x187, [13, 0, 120, 90, 0, 0]), cue])
	stage.advance(15)
	_check(_scale(stage) == Vector2i(291, 240), "pulse multiplies a non-unity base")
	stage.play([Commands.cue(0x188, [13, 0, 95, 105, 120, 120, 0])])
	_check(not stage.picture().layers[13].has("pulse"), "zero period disables pulse")
	var state := _icon().state()
	var layer: Dictionary = state.layers[13]
	layer.scale_x = 0.95
	layer.scale_y = 1.05
	layer.pulse = {"frames": 60, "from_x": 0.95, "from_y": 1.05, "x": 1.2, "y": 1.2}
	stage.restore(state)
	stage.advance(15)
	_check(_scale(stage) == Vector2i(243, 268), "legacy state does not multiply by its stale minimum")
	print("Story scale swing: %d failures" % failures)
	quit(int(failures > 0))


func _icon() -> Stage:
	var stage := Stage.new()
	stage.play([{"c": "icon", "id": 13, "name": "synthetic.spm", "page": 0, "x": 0, "y": 0}])
	return stage


func _pulse(cue: Dictionary, label: String) -> void:
	var stage := _icon()
	stage.play([cue])
	var previous := 0
	for sample: Array in EXPECTED:
		stage.advance(float(sample[0] - previous))
		var actual := _scale(stage)
		_check(actual == Vector2i(sample[1], sample[2]), "%s tick %d: %s" % [label, sample[0], actual])
		previous = sample[0]


func _scale(stage: Stage) -> Vector2i:
	var shape: Dictionary = stage.picture().layers[13]
	return Vector2i(Vector2(shape.scale_x, shape.scale_y) * 256.0 + Vector2(0.5, 0.5))


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)
