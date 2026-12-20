extends SceneTree
const Library := preload("res://story/story_library.gd")
const Dialogue := preload("res://story/dialogue_view.gd")
const Locales := preload("res://mods/mod_locale.gd")
var failures := 0

func _initialize() -> void:
	var original := Library._markup("@s3636あ@p@t0023い")
	var line := original.duplicate(true)
	line["voice"] = "voice_original"
	line["character"] = 4
	line["cues"] = [{"c":"wait","frames":2}]
	check(Library.apply_translated_line(line, original, "Um começo tranquilo.", "Um começo@p@n@t0023tranquilo."),
		"allow explicit layout of the same prose")
	check(line.text == "Um começo\ntranquilo." and line.stops == [8]
		and line.voice_marks == [{"glyph":8,"ms":230}], "native time and pause keep their translated glyph position")
	check(line.voice == "voice_original" and line.character == 4 and line.cues == [{"c":"wait","frames":2}]
		and line.glyph_scale == original.glyph_scale, "voice, pose, cues and inherited properties are not translated")
	check(not Library.apply_translated_line(line, original, "Um começo tranquilo.", "Um começo@p@n@t0024tranquilo.")
		and line.text == "Um começo tranquilo." and line.voice_marks.is_empty(), "altered time is not installed")
	check(not Library.apply_translated_line(line, original, "Um começo tranquilo.", "Um começo@a@p@n@t0023tranquilo."),
		"unsupported directives cannot change story behavior")
	check(not Library.apply_translated_line(line, original, "Um começo diferente.", "Um começo@p@n@t0023tranquilo."),
		"layout cannot silently replace translated prose")
	var locale := Locales.new()
	check(locale.register("org.example.locale", "qaa-layout", "Test", {}, {"part:0010.speaker":"Carla",
		"part:0020.speaker":"Invalid\nname"}), "register optional speaker aliases")
	check(locale.resolve_speaker("qaa-layout", "part", "0010", "Ｃ") == "Carla"
		and locale.resolve_speaker("qaa-layout", "part", "0020", "Ｃ") == "Ｃ"
		and locale.resolve_speaker("qaa-layout", "part", "0010", "") == "", "names change only existing display speakers")
	var wrapped := Dialogue.wrap_lines("Um começo tranquilo.", 1.0, 200, true)
	check(wrapped.size() == 2 and wrapped[0].strip_edges() == "Um começo"
		and wrapped[1].strip_edges() == "tranquilo.", "localized words wrap without splitting or losing visible glyphs")
	print("Mod story layout: %d failures" % failures)
	quit(1 if failures else 0)

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
