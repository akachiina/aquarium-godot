extends SceneTree
## Voice prefixes and saved positions at a passage split differently in the PC scripts.
## Uses an isolated installed profile. A line in the same scene need not have the same ordinal.

const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const Importer := preload("res://installation/story_importer.gd")

var failures := 0


func check(ok: bool, description: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", description)


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	_check_voice()
	_check_positions()
	print("Story localization: %d failures" % failures)
	quit(int(failures != 0))


func _check_voice() -> void:
	for language: String in ["en", "jp"]:
		var scene := Library.scene(language, "aqu_02_01")
		check(scene.ok, "%s voice scene loads" % language)
		if not scene.ok:
			continue
		var lines: Array = scene.nodes.filter(func(node: Dictionary) -> bool: return node.get("id") == "aqu_02_01:0076")
		check(lines.size() == 1, "The voiced line exists")
		if lines.size() != 1:
			continue
		var line: Dictionary = lines[0]
		check(line.voice == "00546", "%s voice file matches the original" % language)
		check(FileAccess.file_exists("user://game/voice/%s.ogg" % line.voice.to_lower()), "The voice can play")
		if language == "en":
			check(line.text.begins_with("Of "), "English keeps the first letter of the dialogue")
	check(Importer._voice("@v20131B\"x") == "20131B", "Real lettered voice filenames keep their suffix")
	check(Importer._voice("@v100101b@p") == "100101b", "Lowercase voice suffix before markup")
	check(Importer._voice("@v@v100220!") == "100220", "Duplicated voice marker in the English episode")
	check(Importer._voice("plain text") == "", "Unvoiced text is untouched")


func _check_positions() -> void:
	# The English script gives the second half of the Japanese narration its own page.
	var runner := Runner.new("en")
	var step := runner.start("aqu_02_11")
	var checked := 0
	while step.kind == "line":
		var ordinal: int = int(step.line.id.get_slice(":", 1))
		if ordinal in [109, 110, 111, 112, 213]:
			checked += 1
			var snapshot := runner.snapshot(true)
			var target := Runner.new("jp")
			var expected := ordinal if ordinal <= 110 else ordinal - 1
			var got := target.restore(snapshot)
			check(got and target.lines.back().id == "aqu_02_11:%04d" % expected,
				"The EN beat %d opens at the matching Japanese line" % ordinal)
			if got:
				check(target.lines.back().voice == step.line.voice, "The same speaker's clip survives the switch")
				var back := Runner.new("en")
				check(back.restore(target.snapshot(true)) and back.lines.back().id ==
					("aqu_02_11:0110" if ordinal == 111 else step.line.id), "Returning to English keeps the shared passage")
			var legacy := snapshot.duplicate(true)
			legacy.erase("language")
			var same_language := Runner.new("en")
			check(same_language.restore(legacy) and same_language.lines.back().id == step.line.id,
				"Untagged v2 saves still open at their original ordinal")
		if ordinal == 213:
			break
		step = runner.advance()
	check(checked == 5, "Reached each side of the split and the end of the chapter")
