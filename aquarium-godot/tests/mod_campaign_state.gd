extends SceneTree
## An independent campaign whose two choices write different per-run state.
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const OWNER := "org.example.localstate"
const FIRST := OWNER + "/demo/a"
var failures := 0

func _initialize() -> void:
	if not Campaigns.register(OWNER, "demo", "State", "a", _graph()):
		printerr("FAIL: register stateful campaign")
		quit(1)
		return
	for lang: String in ["jp", "en"]:
		_play(lang)
	for bad in [null, 0.5, [], {"x":0}, "x".repeat(257)]:
		var data := _graph()
		data.a[2].value = bad
		check(not Campaigns.register(OWNER, "invalid", "Bad input", "a", data), "invalid state value rejected")
	print("Mod custom campaign state and saves: %d failures" % failures)
	quit(int(failures != 0))

func _play(lang: String) -> void:
	var runner := Runner.new(lang)
	check(runner.start(FIRST).kind == "choice", "starts at a choice")
	var initial := runner.snapshot(true)
	var hypothetical := runner.upcoming(4)
	check(hypothetical.any(func(item: Dictionary): return item.node.get("text") == "Win")
		and hypothetical.any(func(item: Dictionary): return item.node.get("text") == "Lose"), "both possible paths prefetch independently")
	check(runner.peek(0).line.text == "Win" and runner.peek(1).line.text == "Lose"
		and runner.snapshot(true) == initial, "peek does not mutate state")
	check(runner.choose(0).line.text == "Win", "assigned value survives chapter transfer")
	var snapshot := runner.snapshot(true)
	check(snapshot.flags == {"item":"token", "score":12, "seen":true}, "actual state committed")
	var store := Saves.new("user://mod-authored-%d-%s" % [int(Time.get_unix_time_from_system() * 1000000), lang])
	check(store.write(1, snapshot), "persist through normal slot")
	var restored := Runner.new(lang)
	check(restored.restore(store.peek(1).snapshot) and restored.snapshot(true) == snapshot, "restore by deterministic replay")
	var forged := snapshot.duplicate(true)
	forged.flags["score"] = 13
	check(not restored.restore(forged) and restored.snapshot(true) == snapshot, "no partial restore of inconsistent state")
	forged.flags["score"] = 12.0
	check(not restored.restore(forged), "integer state is not coerced from float")
	check(restored.jump_menu(0, 0) and restored.snapshot(true).flags.is_empty(), "rewind restores the earlier choice's state")
	check(restored.choose(1).line.text == "Lose" and restored.snapshot(true).flags == {"item":"stone", "score":12, "seen":true},
		"answer replacement produces new independent state, not stale state")
	check(runner.snapshot(true) == snapshot, "separate live run is unaffected")

func _graph() -> Dictionary:
	return {"a":[
		{"id":1,"type":"choice","options":[{"text":"A","next":1},{"text":"B","next":2}]},
		{"id":2,"type":"set_state","key":"item","value":"token","next":3},
		{"id":3,"type":"set_state","key":"item","value":"stone","next":3},
		{"id":4,"type":"set_state","key":"score","value":12,"next":4},
		{"id":5,"type":"set_state","key":"seen","value":true,"next":5},
		{"id":6,"type":"transfer","chapter":"b"}],
		"b":[{"id":1,"type":"if_state","key":"never_set","value":false,"yes":3,"no":1},
		{"id":2,"type":"if_state","key":"item","value":"token","yes":2,"no":3},
		{"id":3,"type":"line","text":"Win","next":4},{"id":4,"type":"line","text":"Lose","next":4},
		{"id":5,"type":"title"}]}

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
