extends SceneTree
## Runner-level conditional graph checks without original assets.
const Runner := preload("res://story/story_runner.gd")

var _failures := 0


func _initialize() -> void:
	call_deferred("_test")


func _test() -> void:
	var runner := Runner.new("en", _scene)
	_check(runner.start("first").kind == "choice", "ready on the choice")
	_check(runner.peek(0).line.id == "second:2", "peek sees a true answer across chapters")
	_check(runner.peek(1).line.id == "first:3", "peek sees a false answer in the same chapter")
	_check(runner.snapshot(true).beat == "first:1", "peek does not mutate the runner")
	var lines := runner.upcoming(4)
	_check(lines.map(func(item: Dictionary): return item.node.id) == ["second:2", "first:3"],
		"lookahead keeps hypothetical answers separate and follows both reachable sides")
	_check(runner.choose(0).line.id == "second:2", "commit uses the provided answer")
	var saved := runner.snapshot(true)
	var restored := Runner.new("en", _scene)
	_check(restored.restore(saved), "restore replays the conditional transfer and prior answer")
	_check(restored.snapshot(true) == saved, "restored snapshot round trips")
	_check(restored.jump_menu(0, 0), "backlog reopens the original choice")
	_check(restored.choose(1).line.id == "first:3", "backlog jump forgets superseded choice")
	var missing := Runner.new("en", _scene)
	_check(missing.start("second").line.id == "second:3", "an unanswered condition takes its false edge")
	print("Campaign conditions: %d failures" % _failures)
	quit(int(_failures != 0))


func _scene(_language: String, name: String) -> Dictionary:
	var condition := {"id": name + ":100", "type": "branch", "choice_id": "first:1",
		"option": 0, "yes": 2, "no": 3, "cues": [], "blocked": []}
	var nodes := [condition, _end(), _line("second:2"), _line("second:3")]
	var entry := 0
	if name == "first":
		nodes = [{"id": "first:1", "type": "choice", "cues": [], "blocked": [],
			"options": [{"text": "Proceed", "next": 1}, {"text": "Stay", "next": 1}]},
			condition, {"type": "transfer", "scene": "second", "cues": [], "blocked": []},
			_line("first:3"), _end()]
	else:
		nodes.push_back(_end())
	return {"ok": true, "name": name, "nodes": nodes, "entry": entry}


func _line(id: String) -> Dictionary:
	return {"id": id, "type": "line", "text": id, "next": 4, "cues": [], "after": [], "blocked": []}


func _end() -> Dictionary:
	return {"type": "title", "cues": [], "blocked": []}


func _check(condition: bool, detail: String) -> void:
	if not condition:
		_failures += 1
		printerr("FAIL: ", detail)
