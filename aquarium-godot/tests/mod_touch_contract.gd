extends SceneTree
## Checks the touch policy like any other conflicting surface; no installed assets.
const Surfaces := preload("res://mods/mod_surfaces.gd")
const Runtime := preload("res://mods/mod_runtime.gd")
const Api := preload("res://mods/mod_api.gd")
const OWNER_A := "test.touch.a"
const OWNER_B := "test.touch.b"

var _failures := 0


func _initialize() -> void:
	var rt := Runtime.new()
	var a := Api.new(OWNER_A, "user://no-game")
	var b := Api.new(OWNER_B, "user://no-game")
	a._surfaces = weakref(rt.surfaces)
	b._surfaces = weakref(rt.surfaces)
	_check(a.describe("story/input").get("kind") == "policy", "Input contract is discoverable")
	_check(a.register_config_page("Preferences", func() -> Control: return Control.new()),
		"An external package can register a page")
	_check(not a.register_config_page("Duplicate", func() -> Control: return Control.new()),
		"Only one CONFIG page per provider")
	var live := {"advance": "dialogue_only", "panel_reveal": "hold", "hold_ms": 20}
	_check(a.register_story_touch_policy("touch", func() -> Dictionary: return live),
		"A dynamic policy can be registered")
	rt.surfaces.seal([OWNER_A], {OWNER_A: "current"}, ConfigFile.new())
	_check(rt.story_touch_policy() == {"panel_reveal": "hold", "hold_ms": 250, "advance": "dialogue_only"},
		"Only supported fields cross the public boundary")
	live.hold_ms = 650
	live.touch_targets = "roomy"
	live.panel_layout = "auto"
	live.hand = "left"
	live.panel_size = "large"
	_check(rt.story_touch_policy() == {"panel_reveal": "hold", "hold_ms": 650, "advance": "dialogue_only",
		"touch_targets": "roomy", "panel_size": "large"},
		"Selection does not freeze the mod's preferences")
	live.hand = "invalid"
	_check(not rt.story_touch_policy().has("hand") and not rt.story_touch_policy().has("panel_layout"),
		"Retired visual layout preferences are ignored")
	_check(not rt.surfaces.has_replacement("story/input"), "A policy is not a replacement scene")

	rt.surfaces = Surfaces.new()
	a._surfaces = weakref(rt.surfaces)
	b._surfaces = weakref(rt.surfaces)
	_check(a.register_story_touch_policy("a", func() -> Dictionary: return {"advance": "dialogue_only"}) 			and b.register_story_touch_policy("b", func() -> Dictionary: return {"panel_reveal": "hold", "hand": "right", "panel_layout": "compact"}),
		"Two mods can claim the same policy")
	rt.surfaces.seal([OWNER_A, OWNER_B], {OWNER_A: "current", OWNER_B: "current"}, ConfigFile.new())
	_check(rt.story_touch_policy().is_empty(), "Unresolved conflict falls back to native input")
	var reports := rt.surfaces.diagnostics(OWNER_A)
	var conflict: String = reports[0].conflict if not reports.is_empty() else ""
	_check(not conflict.is_empty() and rt.surfaces.conflict(conflict).options.size() == 2,
		"Both claims use the surface conflict UI")
	print("Touch mod contract: %d failures" % _failures)
	quit(int(_failures > 0))


func _check(ok: bool, reason: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", reason)
