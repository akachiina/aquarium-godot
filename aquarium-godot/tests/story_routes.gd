extends SceneTree
## Enumerates all choices in the installed PC story, including the append.
## Use a disposable profile: StoryLibrary may regenerate its scene cache.

const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const Trace := preload("res://diagnostics/fidelity_trace.gd")
const ENDINGS := {"aqu_03_13": 9, "hub_01_01": 3, "mar_01_01": 1, "append": 1}


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/script/aqu_01_01.bin"):
		printerr("story_routes: install the original game in an isolated profile first")
		quit(1)
		return
	var isolated := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--audit-output="):
			if not Trace.start(arg.trim_prefix("--audit-output="), 1500000):
				printerr("story_routes: could not open audit output")
				quit(2)
				return
		elif arg.begins_with("--audit-isolated="):
			isolated = arg.trim_prefix("--audit-isolated=")
	var jp := _walk("jp") if isolated.is_empty() else _isolated("jp", isolated)
	var en := _walk("en") if isolated.is_empty() else _isolated("en", isolated)
	Trace.stop()
	quit(0 if jp and en and not Trace.truncated else 1)


func _walk(language: String) -> bool:
	var cache := {}
	var loader := func(lang: String, scene: String) -> Dictionary:
		if not cache.has(scene):
			cache[scene] = Library.read(lang, scene)
		return cache[scene]
	var pending := [[Library.FIRST_SCENE, []], [Library.EXTRA_SCENE, []]]
	var endings := {}
	var entered := {}
	var errors := 0
	var attempted := 0
	while not pending.is_empty() and attempted < 128:
		attempted += 1
		var route: Array = pending.pop_front()
		var runner := Runner.new(language, loader)
		if Trace.enabled:
			Trace.context("%s/route/%s/%s" % [language, route[0], JSON.stringify(route[1])])
		var step := runner.start(route[0])
		var branch := 0
		var lines := 0
		var closed := false
		var finished := false
		for _index in 16000:
			entered[runner.scene_name()] = true
			if Trace.enabled:
				_trace_step(step, runner.scene_name(), _index)
			match step.kind:
				"line":
					lines += 1
					step = runner.advance()
				"choice":
					if branch == route[1].size():
						for index in step.choice.options.size():
							pending.append([route[0], route[1] + [index]])
						closed = true
						break
					step = runner.choose(route[1][branch])
					branch += 1
				"stop":
					if bool(step.get("title", false)) and lines > 0 and branch == route[1].size():
						var scene := runner.scene_name()
						endings[scene] = int(endings.get(scene, 0)) + 1
						closed = true
						finished = true
					break
				_:
					break
		if Trace.enabled:
			if finished:
				Trace.complete_context(["model_reached"])
			elif closed:
				Trace.record("route_prefix", runner.scene_name())
			else:
				Trace.record("route_incomplete", runner.scene_name())
		if not closed:
			errors += 1
			printerr("%s: route %s did not finish: %s" % [language, route, step.get("reason", step.kind)])
	print("%s: %s; %d scenes visited, %d graphs loaded; %d unfinished paths"
		% [language, endings, entered.size(), cache.size(), errors])
	return errors == 0 and endings == ENDINGS and pending.is_empty()


## A model traversal advances every cue to settlement; it cannot prove
## availability of textures, the duration of motion or actual mixed sound.
func _trace_step(step: Dictionary, scene: String, visit: int) -> void:
	var line: Dictionary = step.get("line", {})
	var choice: Dictionary = step.get("choice", {})
	var id := str(line.get("id", choice.get("id", scene)))
	Trace.record("model_step", id, {"kind": step.kind, "visit": visit})
	for cue: Dictionary in step.get("cues", []):
		Trace.cue("model_reached", cue, "%s:%d" % [id, visit])
	for cue: Dictionary in line.get("after", []):
		Trace.cue("model_reached", cue, "%s:%d:after" % [id, visit])


## A probe of a scene that was not reached by normal campaign traversal.
## Does not make that scene reachable in the game or prove all its branches.
func _isolated(language: String, scene: String) -> bool:
	var runner := Runner.new(language)
	var step := runner.start(scene)
	Trace.context("%s/isolated/%s" % [language, scene])
	var lines := 0
	var departed := false
	for visit in 16000:
		if runner.scene_name() != scene:
			departed = true
			break
		if Trace.enabled:
			_trace_step(step, scene, visit)
		if step.kind == "line":
			lines += 1
			step = runner.advance()
		else:
			departed = step.kind == "stop" and bool(step.get("title", false))
			break
	print("%s isolated %s: %d lines, normal exit=%s" % [language, scene, lines, departed])
	if departed and lines > 0:
		Trace.complete_context(["model_reached"], ["isolated_entry"])
		return true
	return false
