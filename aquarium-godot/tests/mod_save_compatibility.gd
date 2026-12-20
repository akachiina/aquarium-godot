extends SceneTree
## No installed game needed: the registered graph is the same one replayed by the runner.
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const OWNER := "org.aquarium.saveprobe"
const ENTRY := OWNER + "/demo/first"
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check(_register("Before"), "registered original")
	var runner := Runner.new("en")
	_check(runner.start(ENTRY).kind == "choice", "entered choice")
	_check(runner.choose(0).line.text == "Before", "took answer A")
	var saved := runner.snapshot(true)
	var legacy := saved.duplicate(true)
	# Golden values independently emitted by the 0.2 and 0.3 snapshots.
	legacy.campaign = {"id": OWNER + "/demo",
		"revision": "2996bd77d1f46a15986e35b7dd0a42ff7a2d66a299046f289394d136aa719cac"}
	_legacy_variants()
	_variant_conditions()
	_check(runner.restore(legacy), "exact legacy snapshot replays")
	_check(runner.snapshot(true).campaign.format == 2, "next snapshot upgrades metadata")
	_check(Runner.describe("en", saved).text == "Before", "initial card text")
	var saves := Saves.new("user://test-save-compatibility-" + str(OS.get_process_id()))
	_check(saves.write(1, saved, Runner.card_of(runner)), "write")

	Campaigns.remove_owner(OWNER)
	_check(not runner.restore(saved) and Runner.describe("en", saved).is_empty(), "missing owner blocks replay and cached card")
	_check(_register("After"), "registered copy update")
	_check(not runner.restore(legacy), "never infer compatibility from a legacy exact-content hash")
	_check(runner.restore(saved) and runner.lines.back().text == "After", "prose, speaker label and option renames remain compatible")
	_check(Runner.describe("en", saved).text == "After", "card text refreshed")
	var malformed := saved.duplicate(true)
	malformed.campaign.format = 2.0
	_check(not runner.restore(malformed), "malformed version rejected")
	malformed.campaign = saved.campaign.duplicate()
	malformed.campaign["unknown"] = true
	_check(not runner.restore(malformed), "unexpected metadata rejected")

	Campaigns.remove_owner(OWNER)
	_check(_register("After", 20), "registered cue update")
	_check(not runner.restore(saved) and runner.lines.back().text == "After", "stage cue change rejects without partial restore")
	_check(saves.peek(1).get("locked", false) and not saves.delete_slot(1), "incompatible slot stays protected")
	Campaigns.remove_owner(OWNER)
	_check(_register("After", 0, 0), "registered topology update")
	_check(not runner.restore(saved), "edge change incompatible")
	print("Campaign save compatibility: %d failures" % failures)
	quit(int(failures != 0))


func _legacy_variants() -> void:
	_check(Campaigns.register_branch(OWNER, "branch", "Old branch", "aqu_01_01",
		"aqu_01_01:0001", "Enter", "Continue", "Line"), "register old branch fixture")
	_check(Campaigns.register_variant(OWNER, "variant", "Old variant", [
		{"beat":"aqu_01_01:0001", "enter":"Enter", "continue":"Continue", "text":"Line"}]), "register old variant fixture")
	for entry in [
		["branch", "14020d07028131840ebdec19fbdeef656a111b373f31b3a93fddf0dde44a1b7e"],
		["variant", "9bdaa5a9eac462fb39a1e8b83855143539725d97ab41f242ea483010a93f43d2"]
	]:
		var id: String = OWNER + "/" + entry[0]
		var snapshot := {"scene": id + "/aqu_01_01", "history": [],
			"campaign": {"id":id, "revision":entry[1]}}
		_check(Campaigns.restore_error(snapshot).is_empty(), "exact old " + entry[0] + " metadata accepted")


func _variant_conditions() -> void:
	var variant := OWNER + "/conditional/aqu_01_01"
	var recipe := {"beat":"aqu_01_01:0007", "enter":"Try", "continue":"Skip", "text":"Line",
		"when":{"choice":"aqu_01_01:0002", "option":0}}
	_check(Campaigns.register_variant(OWNER, "conditional", "Condition", [recipe]), "register condition")
	var snapshot := {"scene": variant, "history": [], "campaign": Campaigns.save_requirement(variant)}
	Campaigns.remove_owner(OWNER)
	recipe.text = "Edited"
	recipe.enter = "Edited option"
	_check(Campaigns.register_variant(OWNER, "conditional", "Edited title", [recipe])
		and Campaigns.restore_error(snapshot).is_empty(), "variant copy keeps the replay revision")
	Campaigns.remove_owner(OWNER)
	recipe.when.option = 1
	_check(Campaigns.register_variant(OWNER, "conditional", "Edited title", [recipe])
		and not Campaigns.restore_error(snapshot).is_empty(), "variant condition change invalidates the revision")
	# The main test starts with the independent fixture in its original form.
	Campaigns.remove_owner(OWNER)
	_check(_register("Before"), "restored independent campaign fixture")

func _register(text: String, zoom := 0, target := 1) -> bool:
	var cues := [] if zoom == 0 else [{"type":"zoom", "percent":100 + zoom}]
	return Campaigns.register(OWNER, "demo", "A campaign", "first", {"first": [
		{"id":1, "type":"choice", "options":[{"text":"A " + text, "next":target}, {"text":"B " + text, "next":1}]},
		{"id":2, "type":"line", "text":text, "speaker":"Narrator " + text, "next":2, "presentation":cues},
		{"id":3, "type":"title"}
	]})

func _check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", label)
