extends SceneTree
const Registry := preload("res://mods/mod_campaigns.gd")
const Api := preload("res://mods/mod_api.gd")
const Runner := preload("res://story/story_runner.gd")
const OWNER := "org.example.variant"
const FIRST := OWNER + "/demo/aqu_01_01"
const SECOND := OWNER + "/demo/aqu_01_02"
var failures := 0
var _original := {}

func _initialize() -> void:
	_original["aqu_01_01"] = {"name": "aqu_01_01", "ok": true, "entry": 0, "nodes": [
		{"type": "choice", "id": "aqu_01_01:0001", "blocked": [], "cues": [],
			"options": [{"text": "Left", "next": 1}, {"text": "Right", "next": 1}]},
		_line("aqu_01_01:0002", "First original anchor", 2),
		{"type": "transfer", "scene": "aqu_01_02", "id": "aqu_01_01:0003", "blocked": [], "cues": []}
	]}
	_original["aqu_01_02"] = {"name": "aqu_01_02", "ok": true, "entry": 0, "nodes": [
		_line("aqu_01_02:0002", "Second original anchor", 1),
		{"type": "title", "id": "aqu_01_02:0003", "blocked": [], "cues": []}
	]}
	var original := _original.duplicate(true)
	var api := Api.new(OWNER, "")
	var first := {"beat": "aqu_01_01:0002", "enter": "Enter A", "continue": "Skip A", "text": "Synthetic scene A",
		"when": {"choice": "aqu_01_01:0001", "option": 0}}
	var second := {"beat": "aqu_01_02:0002", "enter": "Enter B", "continue": "Skip B", "nodes": [
		{"id": 10, "type": "line", "text": "Synthetic scene B", "next": 1},
		{"id": 20, "type": "choice", "options": [{"text": "More", "next": 2}, {"text": "Return", "next": 3}]},
		{"id": 30, "type": "line", "text": "Second B line", "speaker": "Probe", "next": 3},
		{"id": 40, "type": "return"}
	],
		"when": {"choice": "aqu_01_01:0001", "option": 1}}
	_check(api.register_story_variant("demo", "Two anchored inserts", [second, first]), "register multi-chapter variant")
	if failures == 0:
		_check(Registry.verify_variant(FIRST, _stock).ok, "verify anchors and choice before play")
	for route in [0, 1]:
		var runner := Runner.new("jp", _variant)
		_check(runner.start(FIRST).kind == "choice", "reach original first choice")
		_check(runner.choose(route).get("line", {}).get("text", "") == "First original anchor", "retain original anchored line")
		var next := runner.advance()
		if route == 0:
			_check(next.kind == "choice" and next.get("choice", {}).get("options", [{}])[0].get("text", "") == "Enter A", "first condition opens only A")
			_check(runner.choose(0).get("line", {}).get("text", "") == "Synthetic scene A", "can play synthetic A")
			_check(runner.advance().get("line", {}).get("text", "") == "Second original anchor", "rejoins second original chapter")
			_check(runner.advance().get("title", false), "false condition skips injection B")
		else:
			_check(next.get("line", {}).get("text", "") == "Second original anchor" and runner.scene_name() == SECOND,
				"false path skips A and takes original transfer")
			_check(runner.advance().kind == "choice", "earlier chapter choice activates B")
			_check(runner.choose(0).get("line", {}).get("text", "") == "Synthetic scene B", "can play synthetic B")
			var saved := runner.snapshot(true)
			var loaded := Runner.new("jp", _variant)
			_check(loaded.restore(saved) and loaded.lines.back().text == "Synthetic scene B", "reload B with multi-chapter choices")
			_check(runner.advance().kind == "choice", "insertion can run its own choices")
			_check(runner.choose(0).get("line", {}).get("text", "") == "Second B line", "inserted graph follows its own edge")
			_check(runner.advance().get("title", false), "B rejoins original ending")
	_check(_original == original, "variant cannot mutate stock source")
	var requirement := Registry.requirement(FIRST)
	Registry.remove_owner(OWNER)
	_check(api.register_story_variant("demo", "Two anchored inserts", [first, second]) and Registry.requirement(FIRST) == requirement,
		"recipe order does not change save identity")
	var invalid := first.duplicate(true)
	invalid.when.option = 7
	_check(api.register_story_variant("bad", "Bad anchor", [invalid]) 		and not Registry.verify_variant(OWNER + "/bad/aqu_01_01", _stock).ok, "bad condition fails preflight, not halfway through play")
	var extra := {"beat": "aqu_01_01:0001", "option": "New route", "resume_option": 1, "nodes": [
		{"id": 20, "type": "line", "text": "Authored third option", "next": 1},
		{"id": 29, "type": "return"}
	]}
	var choice_scene := OWNER + "/extra/aqu_01_01"
	_check(api.register_story_variant("extra", "Extra option", [extra])
		and Registry.verify_variant(choice_scene, _stock).ok, "append one option to an existing stock choice")
	for language in ["jp", "en"]:
		var custom := Runner.new(language, _variant)
		var stock_choice: Dictionary = custom.start(choice_scene)
		var options: Array = stock_choice.get("choice", {}).get("options", [])
		_check(options.size() == 3 and options.map(func(o): return o.text) == ["Left", "Right", "New route"],
			"stock order and indices stay intact: " + language)
		_check(custom.peek(2).get("line", {}).get("text") == "Authored third option"
			and custom.choice.options.size() == 3, "lookahead can inspect the third option without committing")
		_check(custom.choose(2).get("line", {}).get("text") == "Authored third option", "play the newly appended option")
		var recorded := custom.snapshot(true)
		var loaded := Runner.new(language, _variant)
		_check(loaded.restore(recorded) and loaded.lines.back().text == "Authored third option"
			and loaded.advance().get("line", {}).get("text") == "First original anchor", "restore and return via the specified stock edge")
	_check(_original == original, "appended option did not change stock graph")
	var wrong := extra.duplicate(true)
	wrong.resume_option = 7
	_check(api.register_story_variant("missing_edge", "Missing stock edge", [wrong])
		and not Registry.verify_variant(OWNER + "/missing_edge/aqu_01_01", _stock).ok, "missing stock successor fails closed")
	var ending := extra.duplicate(true)
	ending.nodes[1].type = "title"
	var ending_scene := OWNER + "/ending/aqu_01_01"
	_check(api.register_story_variant("ending", "New ending", [ending]) and Registry.verify_variant(ending_scene, _stock).ok,
		"an added route can explicitly end rather than take an original successor")
	var ending_runner := Runner.new("en", _variant)
	ending_runner.start(ending_scene)
	ending_runner.choose(2)
	_check(ending_runner.advance().get("title", false), "authored branch reaches its own ending")
	print("Mod story variants: %d failures" % failures)
	quit(int(failures != 0))

func _stock(chapter: String) -> Dictionary:
	return _original.get(chapter, {"ok": false, "error": "missing synthetic chapter"})

func _variant(_language: String, chapter: String) -> Dictionary:
	return Registry.branch_scene(chapter, _stock)

func _line(id: String, text: String, index: int) -> Dictionary:
	return {"id": id, "type": "line", "text": text, "blocked": [], "cues": [], "after": [], "next": index}

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
