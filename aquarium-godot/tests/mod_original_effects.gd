extends SceneTree
## Exercise the actual cue pipeline against the user's licensed local catalog.
const Api := preload("res://mods/mod_api.gd")
const Stage := preload("res://story/story_stage.gd")
const Runner := preload("res://story/story_runner.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Source := preload("res://presentation/image_source.gd")
const Catalog := preload("res://mods/mod_effect_catalog.gd")
const OWNER := "org.example.effect"
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(2)
		return
	var installed := args[0]
	Source.layers = [installed]
	var api := Api.new(OWNER, installed)
	var rules := api.rule_ids()
	var marks := api.emotion_ids()
	_check(not rules.is_empty() and not marks.is_empty(), "original rule and emotion resources discovered without original pixels in a pack")
	if failures:
		quit(1)
		return
	var asset := ""
	for mark in marks:
		if "音符" in mark:
			asset = mark
			break
	_check(not asset.is_empty(), "music note sequence occurs in catalog")
	if failures:
		quit(1)
		return
	var compiled := {"first": [
		{"id": 10, "type": "line", "text": "First", "next": 1},
		{"id": 20, "type": "line", "text": "Present", "next": 2, "presentation": [
			{"type": "rule_crossfade", "asset": rules[0], "invert": true, "flip_y": true, "frames": 20, "wait": false},
			{"type": "emotion", "asset": asset, "layer": 4, "screen": true, "x": 172, "y": 115}]},
		{"id": 30, "type": "title"}]}
	_check(api.register_campaign("effects", "Effects", "first", compiled), "register compiled presentation")
	var runner := Runner.new("jp")
	runner.start(OWNER + "/effects/first")
	var step: Dictionary = runner.advance()
	var stage := Stage.new()
	stage.play(step.get("cues", []))
	stage.advance(5.0)
	var transition: Variant = stage.transition
	var layer: Dictionary = stage.picture().layers.get(4, {})
	_check(transition is Dictionary and transition.invert and transition.flip_y and transition.elapsed > 0.0
		and layer.get("kind") == "spm" and layer.get("alpha") == 1.0 and layer.get("screen", false),
		"native transition and animation properties execute on an intermediate frame")
	var visuals := Visuals.new()
	# Rule construction itself needs only the system files; a missing
	# visual table is expected with a deliberately partial licensed install.
	visuals.setup(installed)
	if transition is Dictionary:
		var texture := visuals.rule(transition.mask)
		_check(texture != null and texture.get_width() > 1, "native rule texture decoded from installed FIL")
	stage.complete()
	var saved := runner.snapshot(true)
	var reopened := Runner.new("en")
	_check(reopened.restore(saved) and reopened.picture().layers.get(4, {}).get("name") == layer.get("name"),
		"restore reconstructs the native animated layer, without replaying the transition")
	_check(Catalog.rule_number(installed, "original:system/rule../x.fil") == 0
		and Catalog.emotion(installed, asset.get_slice("#", 0) + "#999999").is_empty(), "invalid stock effect IDs do not silently register")
	print("Mod original effects: %d failures" % failures)
	quit(int(failures != 0))

func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
