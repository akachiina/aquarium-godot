extends RefCounted
## Pure resolution of registered operations. Does not touch a graph or
## arbitrate story quality. Different order and different authority are
## separate concepts: added content can be ordered, destructive writes
## can only be removed by a validated resolution.
const Manifest := preload("res://mods/mod_manifest.gd")
const KINDS := ["insert_before", "insert_after", "append_choice", "replace_choice", "remove_choice",
	"redirect", "condition", "replace_scene"]
const MAX_OPERATIONS := 256


static func local_id(id: String) -> bool:
	return not id.is_empty() and id.length() <= 64 and id == id.to_lower() and id.is_valid_ascii_identifier()


static func operation_id(id: String) -> bool:
	return id.get_slice_count("/") == 2 and Manifest.valid_id(id.get_slice("/", 0)) and local_id(id.get_slice("/", 1))


static func normalize_operation(owner: String, id: String, spec: Dictionary, providers: Dictionary) -> Dictionary:
	if not local_id(id):
		return {}
	# Only data is accepted here. Registration never binds a mod callback to
	# a graph worker. The graph compiler validates the kind-specific operands.
	var budget: Array[int] = [10000]
	if not _plain_data(spec, 0, budget) or spec.get("kind") not in KINDS:
		return {}
	if not spec.get("options", []) is Array or not spec.get("nodes", []) is Array:
		return {}
	var chapter: Variant = spec.get("chapter")
	var anchor: Variant = spec.get("anchor", "")
	var name: Variant = spec.get("title", id)
	var campaign: Variant = spec.get("campaign", "")
	if not campaign is String or (spec.has("campaign") and not operation_id(campaign)):
		return {}
	if not campaign.is_empty() and campaign.get_slice("/", 0) != owner and not providers.has(campaign.get_slice("/", 0)):
		return {}
	if not chapter is String or not local_id(chapter) or not anchor is String \
			or (spec.kind != "replace_scene" and not _beat(anchor)) or not name is String \
			or name.strip_edges().is_empty() or name.length() > 120:
		return {}
	var needs: Variant = spec.get("requires", [])
	if not needs is Array or needs.size() > 32:
		return {}
	var full := owner + "/" + id
	var required: Array[String] = []
	for dependency: Variant in needs:
		if not dependency is String or not operation_id(dependency) or dependency == full or required.has(dependency):
			return {}
		var provider: String = dependency.get_slice("/", 0)
		if provider != owner and not providers.has(provider):
			return {}
		required.append(dependency)
	required.sort()
	var references := [anchor, spec.get("target", ""), spec.get("yes", ""), spec.get("no", ""), spec.get("choice", "")]
	for option: Variant in spec.get("options", []):
		if option is Dictionary:
			references.append(option.get("target", ""))
	for reference: Variant in references:
		if reference is String and "/" in reference:
			var target: String = reference.get_slice(":", 0)
			var own_chapter: bool = not campaign.is_empty() and target == campaign + "/" + chapter
			if not own_chapter and not target in required:
				return {}
	var operation := spec.duplicate(true)
	operation.merge({"owner": owner, "id": full, "title": name, "anchor": anchor, "requires": required}, true)
	# Resolve short and namespaced spellings before conflict detection or
	# hashing. An alias must never bypass destructive-write arbitration.
	if not campaign.is_empty():
		for field in ["anchor", "target", "yes", "no", "choice"]:
			var beat: Variant = operation.get(field)
			if beat is String and beat.begins_with(chapter + ":"):
				operation[field] = campaign + "/" + beat
		for option: Variant in operation.get("options", []):
			if option is Dictionary and option.get("target") is String and option.target.begins_with(chapter + ":"):
				option.target = campaign + "/" + option.target
	return operation


static func normalize_resolution(owner: String, id: String, contenders: Array, decision: String,
		providers: Dictionary) -> Dictionary:
	if not local_id(id) or contenders.size() < 2 or contenders.size() > 16:
		return {}
	var selected: Array[String] = []
	for contender: Variant in contenders:
		if not contender is String or not operation_id(contender) or selected.has(contender) \
				or not providers.has(contender.get_slice("/", 0)):
			return {}
		selected.append(contender)
	if decision != "vanilla" and not selected.has(decision):
		return {}
	selected.sort()
	return {"id": owner + "/" + id, "owner": owner, "candidates": selected, "decision": decision}


static func _plain_data(value: Variant, depth: int, budget: Array[int]) -> bool:
	budget[0] -= 1
	if depth > 10 or budget[0] < 0:
		return false
	if value is Array:
		for item: Variant in value:
			if not _plain_data(item, depth + 1, budget):
				return false
		return true
	if value is Dictionary:
		for key: Variant in value:
			if not key is String or key.length() > 128 or not _plain_data(value[key], depth + 1, budget):
				return false
		return true
	return value == null or value is bool or value is int or (value is float and is_finite(value)) \
		or (value is String and value.length() <= 8192)


static func _beat(value: String) -> bool:
	if value.length() > 180 or value.get_slice_count(":") != 2:
		return false
	var suffix := value.get_slice(":", 1)
	return not value.get_slice(":", 0).is_empty() and (suffix.is_valid_int() or suffix.is_valid_ascii_identifier())


static func signature(operation: Dictionary) -> String:
	var copy := operation.duplicate(true)
	copy.erase("title")
	copy.erase("caption")
	# Strip only documented display fields, not e.g. a custom state value.
	for option: Variant in copy.get("options", []):
		if option is Dictionary:
			option.erase("text")
	for node: Variant in copy.get("nodes", []):
		if node is Dictionary:
			if node.get("type") == "line":
				node.erase("text")
				node.erase("speaker")
			if node.get("type") == "choice":
				for option: Variant in node.get("options", []):
					if option is Dictionary:
						option.erase("text")
	return _canonical(copy).sha256_text()


static func _canonical(value: Variant) -> String:
	if value is Dictionary:
		var keys: Array = value.keys()
		keys.sort_custom(func(a: Variant, b: Variant): return var_to_str(a) < var_to_str(b))
		var fields := PackedStringArray()
		for key: Variant in keys:
			fields.append(var_to_str(key) + ":" + _canonical(value[key]))
		return "{" + ",".join(fields) + "}"
	if value is Array:
		var fields := PackedStringArray()
		for child: Variant in value:
			fields.append(_canonical(child))
		return "[" + ",".join(fields) + "]"
	# var_to_str preserves the int/float type distinction used by replay.
	return var_to_str(value)


static func resolve(input: Array, integrations: Array, preferences: Dictionary, disabled: Dictionary) -> Dictionary:
	var result := {"ok": false, "conflicts": [], "operations": [], "error": "", "revision": ""}
	if input.size() > MAX_OPERATIONS:
		result.error = "Too many active story operations."
		return result
	var by_id := {}
	var active := {}
	for operation: Dictionary in input:
		if by_id.has(operation.id):
			result.error = "Duplicate story operation: " + operation.id
			return result
		by_id[operation.id] = operation
		if disabled.get(operation.id) != signature(operation):
			active[operation.id] = operation
	var neighbors := {}
	var ids := active.keys()
	ids.sort()
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Dictionary = active[ids[i]]
			var b: Dictionary = active[ids[j]]
			if _overlap(a, b):
				neighbors.get_or_add(a.id, []).append(b.id)
				neighbors.get_or_add(b.id, []).append(a.id)
	var seen := {}
	var rejected := {}
	for id: String in ids:
		if not neighbors.has(id) or seen.has(id):
			continue
		var group: Array[String] = []
		var queue: Array[String] = [id]
		while not queue.is_empty():
			var current: String = queue.pop_back()
			if seen.has(current):
				continue
			seen[current] = true
			group.append(current)
			for other: String in neighbors[current]:
				queue.append(other)
		group.sort()
		var key := _canonical(group).sha256_text()
		var stamps: Array = group.map(func(member: String): return signature(active[member]))
		var fingerprint := _canonical(stamps).sha256_text()
		var candidates: Array = group.map(func(member: String):
			var item: Dictionary = active[member]
			return {"id": member, "title": item.title, "owner": item.owner})
		var offers: Array = integrations.filter(func(patch: Dictionary): return patch.candidates == group)
		offers.sort_custom(func(a: Dictionary, b: Dictionary): return a.id < b.id)
		var decision := ""
		var source := ""
		var preference := ""
		var profile: Variant = preferences.get(key, {})
		if profile is Dictionary and profile.get("fingerprint") == fingerprint:
			var voted: Variant = profile.get("decision")
			if voted == "vanilla" or voted in group:
				decision = voted
				source = "user"
				preference = voted
			elif voted is String and voted.begins_with("patch:"):
				for patch: Dictionary in offers:
					if patch.id == voted.trim_prefix("patch:") and patch.decision == profile.get("patch_decision"):
						decision = patch.decision
						source = patch.id
						preference = voted
						break
		var stale := preferences.has(key) and preference.is_empty()
		if decision.is_empty() and not stale:
			var proposals := {}
			for patch: Dictionary in offers:
				if not proposals.has(patch.decision):
					proposals[patch.decision] = patch.id
			if proposals.size() == 1:
				decision = proposals.keys()[0]
				source = proposals[decision]
		var reason := "Review this saved decision: the operations or compatibility patch changed." if stale \
			else "Incompatible story operations at the same point."
		if decision.is_empty():
			result.error = "Resolve the story conflicts before playing this composition."
		elif decision == "vanilla":
			for reject: String in group:
				rejected[reject] = true
		else:
			# Keep additions that conflict only with a suppressed proposal,
			# not with the selected operation. Never pick a winner for an
			# independent conflict left behind by that choice.
			for reject: String in neighbors[decision]:
				rejected[reject] = true
			for remaining: String in group:
				if rejected.has(remaining):
					continue
				for other: String in neighbors[remaining]:
					if not rejected.has(other):
						result.error = "The selected operation leaves another conflict. Disable a competing operation or choose a different resolution."
						break
		result.conflicts.append({"id": key, "fingerprint": fingerprint, "reason": reason, "candidates": candidates,
			"decision": decision, "source": source, "preference": preference, "stale": stale, "compatibility": offers})
	if not result.error.is_empty():
		return result
	# Dependencies are checked after conflict decisions. A user choice or
	# compatibility patch must not silently strand an operation it requires.
	for op: Dictionary in input:
		if not active.has(op.id) or rejected.has(op.id):
			continue
		for need: String in op.requires:
			if not active.has(need) or rejected.has(need):
				result.error = "%s requires %s." % [op.id, need]
				return result
	var remaining: Array = input.filter(func(op: Dictionary): return active.has(op.id) and not rejected.has(op.id))
	var placed := {}
	while placed.size() < remaining.size():
		var size := placed.size()
		for op: Dictionary in remaining:
			if not placed.has(op.id) and op.requires.all(func(need: String): return placed.has(need)):
				result.operations.append(op)
				placed[op.id] = true
				# Reconsider earlier entries before the next ready operation.
				break
		if placed.size() == size:
			result.error = "Story operation dependencies contain a cycle."
			result.operations.clear()
			return result
	result.ok = true
	result.revision = _revision(result.operations)
	return result


static func _overlap(a: Dictionary, b: Dictionary) -> bool:
	if a.chapter != b.chapter:
		return false
	if a.kind == "replace_scene" or b.kind == "replace_scene":
		var replacement := a if a.kind == "replace_scene" else b
		var other := b if a.kind == "replace_scene" else a
		return not (other.anchor.begins_with(replacement.id + ":") and replacement.id in other.requires)
	if a.anchor != b.anchor:
		return false
	var additions := ["insert_before", "insert_after", "append_choice"]
	if a.kind in additions and b.kind in additions:
		return false
	if a.kind in ["replace_choice", "remove_choice"] or b.kind in ["replace_choice", "remove_choice"]:
		return true
	if a.kind == "insert_before" or b.kind == "insert_before":
		return false
	if a.kind == "redirect" and b.kind == "redirect" \
			and a.get("option", a.get("edge", "")) != b.get("option", b.get("edge", "")):
		return false
	return true


static func digest(value: Variant) -> String:
	return _canonical(value).sha256_text()


static func _revision(operations: Array) -> String:
	# The compiler separately fingerprints effectively ordered edges/options.
	# Here only the effective operation set and its semantic inputs matter.
	var identities := {}
	for operation: Dictionary in operations:
		identities[operation.id] = signature(operation)
	return digest(identities)
