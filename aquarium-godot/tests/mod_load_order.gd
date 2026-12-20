extends SceneTree
const Plan = preload("res://mods/mod_load_order.gd")
const Manifest = preload("res://mods/mod_manifest.gd")
var failures: Array[String] = []

func check(ok: bool, title: String) -> void:
	if not ok:
		failures.append(title)

func package(args := {}) -> Dictionary:
	var p := {"version": "1.0.0", "dependencies": {}}
	p.merge(args, true)
	return p

func _initialize() -> void:
	var catalog := {"mod.zz": package({"priority": 12, "dependencies": {"mod.aa": "1.0.0"}}),
		"mod.eval": package({"load_after": ["mod.absent", "mod.zz"]}), "mod.aa": package(),
		"mod.extra": package({"priority": 11}), "mod.beta": package({"load_before": ["mod.eval"]})}
	var p := Plan.resolve(catalog)
	var expected := ["mod.extra", "mod.aa", "mod.zz", "mod.beta", "mod.eval"]
	check(p.order == expected and p.issues.is_empty() and p.reasons["mod.zz"].position == 3, "dependency, priority, optional ordering and inspection")
	var rev := {}
	var ids := catalog.keys()
	ids.reverse()
	for id: String in ids:
		rev[id] = catalog[id]
	check(Plan.resolve(rev) == p, "discovery order does not change plan")
	catalog["mod.aa"].load_after = ["mod.zz"]
	catalog["mod.child"] = package({"dependencies": {"mod.zz": "1.0.0"}})
	p = Plan.resolve(catalog)
	check(p.order == ["mod.extra", "mod.beta", "mod.eval"] and p.issues.size() == 3, "cycle blocks actual participants/dependents, not optional neighbors")
	var m := {"format":1, "api":"0.6", "id":"mod.aa", "title":"Test", "entry":"entry.gd", "version":"1.0.0", "priority":12, "load_after":["mod.zz"]}
	check(Manifest.parse(JSON.stringify(m)).ok, "manifest supports numeric priority and optional edges")
	m.load_before = ["mod.zz"]
	check(not Manifest.parse(JSON.stringify(m)).ok, "contradictory direction")
	m.erase("load_before")
	m.priority = 1.25
	check(not Manifest.parse(JSON.stringify(m)).ok, "fractional priority invalid")
	m.api = "0.5"
	check(Manifest.parse(JSON.stringify(m)).priority == 0, "legacy extra metadata stays inert")
	print("mod_load_order: ", failures)
	quit(0 if failures.is_empty() else 1)
