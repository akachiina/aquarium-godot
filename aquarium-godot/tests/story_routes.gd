extends SceneTree
## Enumerates all choices in the installed PC story, including the append.
## Use a disposable profile: StoryLibrary may regenerate its scene cache.

const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const ENDINGS := {"aqu_03_13": 9, "hub_01_01": 3, "mar_01_01": 1, "append": 1}


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/script/aqu_01_01.bin"):
		printerr("story_routes: install the original game in an isolated profile first")
		quit(1)
		return
	var jp := _walk("jp")
	var en := _walk("en")
	quit(0 if jp and en else 1)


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
		var step := runner.start(route[0])
		var branch := 0
		var lines := 0
		var closed := false
		for _index in 16000:
			entered[runner.scene_name()] = true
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
					break
				_:
					break
		if not closed:
			errors += 1
			printerr("%s: route %s did not finish: %s" % [language, route, step.get("reason", step.kind)])
	print("%s: %s; %d scenes visited, %d graphs loaded; %d unfinished paths"
		% [language, endings, entered.size(), cache.size(), errors])
	return errors == 0 and endings == ENDINGS and pending.is_empty()
