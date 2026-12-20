extends SceneTree
## Exercises publication/restore as one transaction, independent of disk
## package fixtures (the detached SDK suite covers actual mount/reinstall).
const Resolver := preload("res://mods/mod_story_composition.gd")
const Api := preload("res://mods/mod_api.gd")
const Runtime := preload("res://mods/mod_runtime.gd")
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
const AUTHOR := "org.example.voyage"
const EXPANDER := "org.example.detour"
const OTHER := "org.example.solo"
const ID := AUTHOR + "/main"
const ENTRY := ID + "/deck"
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	Campaigns.clear()
	var base := Api.new(AUTHOR, "")
	var expansion := Api.new(EXPANDER, "", {AUTHOR: {}})
	var independent := Api.new(OTHER, "")
	_check(base.register_campaign("main", "Voyage", "deck", {"deck": [
		{"type":"choice","id":1,"options":[{"text":"Left","next":1},{"text":"Right","next":2}]},
		{"type":"line","id":2,"text":"L","next":3},
		{"type":"line","id":3,"text":"R","next":3},
		{"type":"transfer","id":4,"chapter":"port"}
	], "port":[{"type":"line","id":1,"text":"Port","next":1},{"type":"title","id":2}]}), "register base across chapters")
	_check(independent.register_campaign("other", "Unrelated", "one", {"one":[{"type":"line","id":1,"text":"Other","next":1},
		{"type":"title","id":2}]}), "register independent unaffected campaign")
	var operation := {"kind":"append_choice","campaign":ID,"chapter":"deck","anchor":"deck:0001",
		"caption":"Visit bridge","resume_option":1,"nodes":[
		{"type":"set_state","id":10,"key":"seen","value":true,"next":1},
		{"type":"line","id":20,"text":"Bridge","next":2},{"type":"return","id":30}]}
	_check(not independent.register_story_operation("illegal", operation), "unrelated owner cannot patch without declared dependency")
	_check(expansion.story_campaign_ids(AUTHOR) == PackedStringArray([ID])
		and expansion.story_campaign_info(ID).chapters == PackedStringArray(["deck", "port"])
		and expansion.story_anchor_ids(ID, "deck").has(ENTRY + ":0001")
		and independent.story_anchor_ids(ID, "deck").is_empty(), "public, dependency-scoped anchor discovery")
	_check(expansion.register_story_operation("detour", operation), "register valid author-scoped extension")
	var original := Runner.new("en", _read)
	original.start(ENTRY)
	original.choose(0)
	var old := original.snapshot(true)
	var runtime := Runtime.new("user://mod-scope-test-%d" % OS.get_process_id())
	runtime._entries = {AUTHOR:{"api":base}, EXPANDER:{"api":expansion}, OTHER:{"api":independent}}
	runtime._load_order = [AUTHOR, EXPANDER, OTHER]
	runtime._configure_story_source(Callable())
	var row := _row(runtime, ID)
	_check(row.ok and row.active and row.entry == ENTRY and row.expanded_id == Campaigns.expanded_campaign_id(ID),
		"original and expanded campaign launch addresses differ")
	if failures:
		quit(1)
		return
	var runner := Runner.new("jp", _read)
	var state := runner.start(row.expanded_entry)
	_check(state.kind == "choice" and state.choice.options.size() == 3, "appended branch appears only on expanded launch")
	_check(runner.choose(2).line.text == "Bridge" and runner.advance().line.text == "R"
		and runner.advance().line.text == "Port", "new path rejoins stock and transfers within the expanded graph")
	var saved := runner.snapshot(true)
	_check(saved.flags.get(EXPANDER + "/seen") == true and saved.scene == row.expanded_id + "/port",
		"owned flags and stable expanded path survive the transfer")
	_check(Runner.new("en", _read).restore(old), "base save remains valid with expansion active")
	_check(Runner.new("jp", _read).restore(saved), "expanded save replays through authored and provider chapters")
	var missing_chapter := saved.duplicate(true)
	missing_chapter.scene = row.expanded_id + "/not_a_chapter"
	_check(not Campaigns.restore_error(missing_chapter).is_empty(), "missing composed chapter is protected before replay")
	missing_chapter = saved.duplicate(true)
	missing_chapter.history[0].scene = row.expanded_id + "/not_a_chapter"
	_check(not Campaigns.restore_error(missing_chapter).is_empty(), "missing composed history chapter is protected before replay")
	runtime._can_store = false
	_check(not runtime.set_story_operation_enabled(EXPANDER + "/detour", false)
		and Runner.new("jp", _read).restore(saved), "a failed preference write never exposes an unavailable composition")
	runtime._can_store = true
	_check(runtime.set_story_operation_enabled(EXPANDER + "/detour", false)
		and not Runner.new("jp", _read).restore(saved) and Runner.new("en", _read).restore(old),
		"disabling extension protects its save but does not lock base")
	_check(runtime.set_story_operation_enabled(EXPANDER + "/detour", true)
		and Runner.new("jp", _read).restore(saved), "restoring the same extension restores the save")
	_check(not _row(runtime, OTHER + "/other").active, "expansion does not modify another author's independent campaign")
	_check_legacy_native()
	print("Mod campaign scope identity: %d failures" % failures)
	quit(int(failures != 0))


func _check_legacy_native() -> void:
	var recipe := Resolver.normalize_operation("org.example.stamp", "probe", {"kind":"append_choice",
		"chapter":"aqu_01_01","anchor":"aqu_01_01:c00","caption":"Third","resume_option":0,
		"nodes":[{"id":10,"type":"line","text":"Synthetic body","next":1},{"id":20,"type":"return"}]}, {})
	var plan := Resolver.resolve([recipe], [], {}, {})
	var stock := func(_language: String, chapter: String) -> Dictionary:
		return {"ok":true,"name":chapter,"entry":0,"nodes":[
			{"id":"aqu_01_01:c00","type":"choice","options":[{"text":"A","next":1},{"text":"B","next":1}],"blocked":[],"cues":[]},
			{"type":"title","blocked":[],"cues":[]}]}
	_check(Campaigns.install_composition(plan.operations, plan.revision, stock, "").is_empty()
		and Campaigns.save_requirement(Campaigns.COMPOSITION_ENTRY).revision ==
			"de9fa717049a7bcf394f5e7bba6bb245d8e5b9b9de8a6e9748966abcd27684f7",
		"native composition keeps the same recorded revision as 0.6")
	Campaigns.clear_composition_scope("")


func _read(language: String, name: String) -> Dictionary:
	return Campaigns.composed_scene(language, name, Callable()) if Campaigns.is_composition(name) else Campaigns.scene(name, language)


func _row(runtime, id: String) -> Dictionary:
	for row: Dictionary in runtime.story_campaigns():
		if row.id == id:
			return row
	return {"ok":false,"active":false}


func _check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ", message)
