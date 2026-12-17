extends SceneTree
## AddMessage (0x82): the added text joins the held line it continues, in the same window. Needs the
## installed profile (XDG_DATA_HOME).

const Library := preload("res://story/story_library.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _initialize() -> void:
	var found := 0
	for language: String in ["jp", "en"]:
		var loaded := Library.scene(language, "aqu_01_03")
		_check(loaded.ok, "aqu_01_03 loads (%s)" % language)
		if not loaded.ok:
			continue
		for node: Dictionary in loaded.nodes:
			if node.type == "line" and node.has("add_indices"):
				found += 1
				_check(not node.text.contains("@"), "no mark left in %s: %s" % [node.id, node.text])
				if language == "jp" and node.text.contains("まあ、美味しい"):
					_check(node.text.contains("もぐもぐ") and node.text.find("もぐもぐ") < node.text.find("まあ、美味しい"),
						"the first text comes before the added one")
					_check(node.blocked.is_empty(), "the continued line is not blocked: %s" % [node.blocked])
	_check(found > 0, "some line is continued")
	print("story_addmessage: ", "OK" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed > 0 else 0)
