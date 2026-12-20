extends RefCounted
## Explicit edges are mandatory when both packages participate. Priority only
## orders simultaneously ready packages; it never resolves a destructive edit.
const Manifest = preload("res://mods/mod_manifest.gd")

static func resolve(accepted: Dictionary, blocked := {}) -> Dictionary:
	var ids := accepted.keys()
	ids.sort()
	var issues := blocked.duplicate()
	var edges := {}
	var reasons := {}
	var order: Array[String] = []
	for id: String in ids:
		edges[id] = []
		var mod: Dictionary = accepted[id]
		var needs: Array = mod.get("dependencies", {}).keys()
		needs.sort()
		reasons[id] = {"requires": needs, "load_before": mod.get("load_before", []),
			"load_after": mod.get("load_after", []), "priority": mod.get("priority", 0), "position": 0}
	for id: String in ids:
		for dep: String in reasons[id].requires:
			if not accepted.has(dep) or not Manifest.satisfies(accepted[dep].version,
					accepted[id].dependencies[dep], accepted[id].get("ceilings", {}).get(dep, "")):
				if not issues.has(id):
					issues[id] = "Missing or incompatible dependency: " + dep
			else:
				_edge(edges, dep, id)
		for dep: String in reasons[id].load_after:
			_edge(edges, dep, id)
		for dep: String in reasons[id].load_before:
			_edge(edges, id, dep)
	_propagate(ids, reasons, issues)
	# Only mark actual cycle members, not packages that merely prefer to run later.
	var cycles := {}
	for id: String in ids:
		if issues.has(id):
			continue
		var seen := {}
		var pending: Array = edges[id].duplicate()
		while not pending.is_empty():
			var next: String = pending.pop_back()
			if next == id:
				cycles[id] = "Dependency or ordering cycle involving " + id
				break
			if seen.has(next) or issues.has(next):
				continue
			seen[next] = true
			pending.append_array(edges[next])
	issues.merge(cycles)
	_propagate(ids, reasons, issues)
	var indegrees := {}
	for id: String in ids:
		if not issues.has(id):
			indegrees[id] = 0
	for id: String in indegrees:
		for target: String in edges[id]:
			if indegrees.has(target):
				indegrees[target] += 1
	while not indegrees.is_empty():
		var best := ""
		for id: String in indegrees:
			if indegrees[id] == 0 and (best == "" or reasons[id].priority > reasons[best].priority or
					(reasons[id].priority == reasons[best].priority and id < best)):
				best = id
		assert(best != "")
		order.append(best)
		reasons[best].position = order.size()
		indegrees.erase(best)
		for target: String in edges[best]:
			if indegrees.has(target):
				indegrees[target] -= 1
	return {"order": order, "issues": issues, "reasons": reasons}

static func _edge(edges: Dictionary, source: String, target: String) -> void:
	if edges.has(source) and edges.has(target) and not target in edges[source]:
		edges[source].append(target)

static func _propagate(ids: Array, reasons: Dictionary, issues: Dictionary) -> void:
	var changed := true
	while changed:
		changed = false
		for id: String in ids:
			if issues.has(id):
				continue
			for dep: String in reasons[id].requires:
				if issues.has(dep):
					issues[id] = "Could not activate dependency: " + dep
					changed = true
					break
