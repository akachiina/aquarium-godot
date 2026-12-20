extends SceneTree
## The voiced beat before the sky shot must not be folded into its unvoiced transition.

const Runner := preload("res://story/story_runner.gd")
const Library := preload("res://story/story_library.gd")


func _initialize() -> void:
	var okay := true
	for language: String in ["jp", "en"]:
		var result := _check(language)
		print("Marine sky sequence (%s): %s" % [language, "OK" if result else "FAIL"])
		okay = okay and result
	quit(0 if okay else 1)


func _check(language: String) -> bool:
	var runner := Runner.new(language, Library.scene)
	var step := runner.start("mar_01_01")
	for _i: int in 160:
		if step.kind != "line":
			return false
		var line: Dictionary = runner.lines.back()
		if line.id == "mar_01_01:0083":
			if line.voice != "20389":
				return false
			step = runner.advance()
			if step.kind != "line":
				return false
			line = runner.lines.back()
			return line.id == "mar_01_01:0084" and line.voice.is_empty() \
				and step.cues.any(func(c: Dictionary) -> bool: return c.c == "background" and c.row == 710) \
				and step.cues.any(func(c: Dictionary) -> bool: return c.c == "crossfade")
		step = runner.advance()
	return false
