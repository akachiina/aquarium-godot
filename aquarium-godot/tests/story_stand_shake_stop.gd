extends SceneTree
## The native stand object has a single shake descriptor: the stop replaces it.
const Table := preload("res://story/story_stand_table.gd")
const Library := preload("res://story/story_library.gd")
var failures := 0


func _initialize() -> void:
	await process_frame
	for language: String in ["jp", "en"]:
		var graph := Library.read(language, "aqu_01_10")
		var show := {}
		var start := {}
		var stop := {}
		if graph.ok:
			for node: Dictionary in graph.nodes:
				var id: String = node.get("id", "")
				if id not in ["aqu_01_10:0048", "aqu_01_10:0049"]:
					continue
				for cue: Dictionary in node.get("cues", []) + node.get("after", []):
					if cue.get("place") != 104:
						continue
					if cue.c == "stand":
						show = cue
					elif cue.c == "stand_shake":
						if cue.total == 0 and cue.size == 3:
							start = cue
						elif cue.total == 30 and cue.size == 0:
							stop = cue
		_check(not show.is_empty() and not start.is_empty() and not stop.is_empty(),
			language + " has the authored Marine start and stop cues")
		if show.is_empty() or start.is_empty() or stop.is_empty():
			continue
		var stage := Table.new()
		stage.run(show, true, Vector2.ZERO)
		var rest: float = stage.picture()[104].y
		stage.run(start, false, Vector2.ZERO)
		stage.advance(24)
		_check(not is_equal_approx(stage.picture()[104].y, rest) and stage.endless(),
			language + " marker is visibly shaking before the stop")
		stage.run(stop, false, Vector2.ZERO)
		stage.advance(1)
		_check(is_equal_approx(stage.picture()[104].y, rest) and not stage.endless() and stage.moving(104),
			language + " the authored stop neutralizes the position without dropping the finite wait")
		stage.advance(29)
		_check(is_equal_approx(stage.picture()[104].y, rest) and not stage.moving(104)
			and not stage.state()[104].has("shake"),
			language + " settling cannot resurrect the old shake in a save or preview")
	print("Standing shake stop: %d failures" % failures)
	quit(int(failures > 0))


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)
