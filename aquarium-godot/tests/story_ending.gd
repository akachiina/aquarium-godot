extends SceneTree
## The way out of the story: the last script plays the ED video (its credits) full screen with sound, records the
## clear flag and the trophy, and goes back to the title; the shorter routes end at the title too.

const Library := preload("res://story/story_library.gd")
var _failures := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _last(language: String, script: String) -> Dictionary:
	var graph: Dictionary = Library.scene(language, script)
	check(graph.get("ok", false), "%s loads" % script)
	for node: Dictionary in graph.get("nodes", []):
		if node.get("type") == "title":
			return node
	return {}


func _initialize() -> void:
	for language in ["en", "jp"]:
		var node := _last(language, "aqu_03_13")
		var cues: Array = node.get("cues", [])
		var movie := cues.filter(func(cue: Dictionary) -> bool: return cue.c == "movie")
		check(movie.size() == 1 and movie[0].name == "ed.mp4" and movie[0].full and movie[0].volume == 100
			and movie[0].wait and movie[0].w == 1920, "%s: ED plays full screen, with sound, and is waited on" % language)
		check(FileAccess.file_exists("user://game/movie/ed.mp4"), "The ED file is installed under its lowercase name")
		var flag := -1
		var trophy := -1
		var end := -1
		for index in cues.size():
			var cue: Dictionary = cues[index]
			if cue.c == "progress" and cue.kind == "system" and cue.index == 13:
				flag = index
			elif cue.c == "progress" and cue.kind == "trophy" and cue.index == 10:
				trophy = index
			elif cue.c == "end":
				end = index
		check(cues.find(movie[0]) < flag and flag < trophy and trophy < end, "%s: the clear flag and trophy 10 follow the video, then the end" % language)
	for script in ["hub_01_01", "mar_01_01"]:
		check(_last("en", script).get("type") == "title", "%s ends at the title" % script)
	if _failures == 0:
		print("Story ending checks passed")
	quit(1 if _failures else 0)
