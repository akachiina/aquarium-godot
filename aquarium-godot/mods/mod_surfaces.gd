extends RefCounted
## Experimental semantic surfaces. Registration and resolution happen once per boot.
## Integrations mount a resolved plan only at the owning screen's lifecycle boundary.
const BUILTINS := {
	"title": {"kind": "view", "version": 1, "slots": ["title/overlay"], "actions": [
		"title.start", "title.continue", "title.extra", "title.config", "title.bonus", "title.mods", "title.exit"]},
	"title/overlay": {"kind": "slot", "version": 1, "parent": "title"},
	"story.hud": {"kind": "surface", "version": 1, "slots": ["story.hud/quick_actions"],
		"actions": ["story.quick_save", "story.quick_load"],
		"properties": {"shortcuts_scale": {"type": "number", "min": 0.8, "max": 1.5, "default": 1.0}}},
	"story/input": {"kind": "policy", "version": 1, "fields": ["panel_reveal", "hold_ms", "advance",
		"touch_targets", "panel_size"]},
	"story/accessibility": {"kind": "policy", "version": 1, "fields":
		["text_scale", "reading_palette", "reading_plate", "reduce_motion", "reduce_flashes"]},
	"window/frame": {"kind": "policy", "version": 1, "fields": ["theme", "color", "texture", "fit"]},
	"story.hud/quick_actions": {"kind": "slot", "version": 1, "parent": "story.hud"},
	"config/game_preview": {"kind": "view", "version": 1,
		"properties": {"opacity_scale": {"type": "number", "min": 0.0, "max": 1.0, "default": 1.0}}},
	"save_load/grid": {"kind": "view", "version": 1,
		"properties": {"entrance_speed_scale": {"type": "number", "min": 0.5, "max": 2.0, "default": 1.0}}},
	"story/choices": {"kind": "view", "version": 1,
		"properties": {"minimum_width": {"type": "number", "min": 0, "max": 1600, "default": 0}}},
	"story/dialogue_backdrop": {"kind": "view", "version": 1,
		"properties": {"opacity_scale": {"type": "number", "min": 0.0, "max": 1.0, "default": 1.0}}},
	"backlog/entries": {"kind": "view", "version": 1, "actions": ["backlog.replay", "backlog.jump"],
		"properties": {"row_padding": {"type": "number", "min": 8.0, "max": 96.0, "default": 28.0}}},
}

var _targets := BUILTINS.duplicate(true)
var _operations := {}
var _published := {}
var _selected := {}
var _properties := {}
var _slots := {}
var _statuses := {}
var _conflicts := {}
var _invalid_views := {}
var _sealed := false


func describe(target: String, owner: String, dependencies: Dictionary) -> Dictionary:
	var contract: Dictionary = _targets.get(target, {})
	var provider: String = contract.get("provider", "")
	if not provider.is_empty() and provider != owner and not dependencies.has(provider):
		return {}
	if contract.is_empty():
		return {}
	var result := contract.duplicate(true)
	result["stability"] = "experimental"
	return result


func target_ids(owner: String, dependencies: Dictionary) -> PackedStringArray:
	var ids := PackedStringArray()
	for target: String in _targets:
		if not describe(target, owner, dependencies).is_empty():
			ids.append(target)
	ids.sort()
	return ids


func publish_slot(owner: String, name: String, version: int) -> bool:
	var target := owner + "/" + name
	if _sealed or not name.is_valid_identifier() or name.length() > 64 or version < 1 or _targets.has(target) or int(_published.get(owner, 0)) >= 32:
		return false
	_published[owner] = int(_published.get(owner, 0)) + 1
	_targets[target] = {"kind": "slot", "version": version, "provider": owner}
	return true


func add(owner: String, dependencies: Dictionary, kind: String, target: String, id: String,
		version: int, payload: Variant, slots: PackedStringArray = []) -> bool:
	var contract := describe(target, owner, dependencies)
	var entries: Dictionary = _operations.get(owner, {})
	if _sealed or not id.is_valid_identifier() or id.length() > 64 or entries.has(id) \
			or entries.size() >= 64 or contract.get("version") != version:
		return false
	match kind:
		"extend":
			if contract.kind != "slot" or not _factory(payload):
				return false
		"replace":
			if contract.kind != "view" or not _factory(payload):
				return false
			for slot: String in slots:
				if slot not in contract.get("slots", []):
					return false
		"policy":
			if contract.kind != "policy" or not payload is Callable or not payload.is_valid():
				return false
		"patch":
			var fields: Dictionary = contract.get("properties", {})
			if not payload is Dictionary or payload.is_empty():
				return false
			for key: Variant in payload:
				if not fields.has(key) or typeof(payload[key]) not in [TYPE_INT, TYPE_FLOAT] \
						or not is_finite(float(payload[key])) or payload[key] < fields[key].min or payload[key] > fields[key].max:
					return false
			payload = payload.duplicate(true)
		_:
			return false
	entries[id] = {"owner": owner, "id": owner + "/" + id, "kind": kind,
		"target": target, "version": version, "payload": payload, "slots": slots.duplicate()}
	_operations[owner] = entries
	return true


func _factory(value: Variant) -> bool:
	return value is PackedScene or (value is Callable and value.is_valid())


func seal(order: Array[String], revisions: Dictionary, choices: ConfigFile) -> void:
	if _sealed:
		return
	_sealed = true
	var groups := {}
	for owner: String in order:
		var entries: Dictionary = _operations.get(owner, {})
		var keys := entries.keys()
		keys.sort()
		for key: String in keys:
			var op: Dictionary = entries[key]
			if op.kind == "extend":
				_slots.get_or_add(op.target, []).append(op)
				continue
			if op.kind in ["replace", "policy"]:
				groups.get_or_add(op.target, []).append(op)
				continue
			for field: String in op.payload:
				var candidate := op.duplicate()
				candidate["field"] = field
				candidate["value"] = float(op.payload[field])
				groups.get_or_add(op.target + ":" + field, []).append(candidate)

	var group_keys := groups.keys()
	group_keys.sort()
	for key: String in group_keys:
		var options: Array = groups[key]
		var winner: Dictionary = options[0]
		if options.size() > 1 and not _same_patch(options):
			# Match the actual proposal set, not discovery order. For executable
			# replacements a new package invalidates prior consent to its factory.
			var ids := PackedStringArray()
			var claims := PackedStringArray()
			for op: Dictionary in options:
				ids.append(op.id)
				claims.append(JSON.stringify([op.id, op.version, op.get("value", null),
					revisions.get(op.owner, "") if op.kind in ["replace", "policy"] else ""]))
			claims.sort()
			var fingerprint := JSON.stringify([key, claims]).sha256_text()
			var decision := str(choices.get_value("surface_resolutions", fingerprint, ""))
			_conflicts[fingerprint] = {"id": fingerprint, "target": key, "options": ids, "decision": decision}
			winner = {}
			for op: Dictionary in options:
				if op.id == decision:
					winner = op
				_note(op, "selected" if op.id == decision else ("conflict" if decision.is_empty() else "shadowed"),
					key, fingerprint)
		else:
			for op: Dictionary in options:
				_note(op, "selected", key)
		if winner.is_empty():
			continue
		if winner.kind in ["replace", "policy"]:
			_selected[key] = winner
		else:
			_properties.get_or_add(winner.target, {})[winner.field] = winner.value

	for slot: String in _slots:
		var root: String = _targets[slot].get("parent", "")
		var replacement: Dictionary = _selected.get(root, {})
		for op: Dictionary in _slots[slot]:
			_note(op, "unavailable" if not replacement.is_empty() and slot not in replacement.slots else "registered", slot)
	_operations.clear()


func _same_patch(options: Array) -> bool:
	return options[0].kind == "patch" and options.all(func(op: Dictionary) -> bool:
		return op.value == options[0].value)


func _note(op: Dictionary, state: String, target: String, conflict := "") -> void:
	var rows: Dictionary = _statuses.get_or_add(op.owner, {})
	rows[op.id + ":" + target] = {"id": op.id, "target": target, "state": state, "conflict": conflict}


func diagnostics(owner: String) -> Array:
	return _statuses.get(owner, {}).values().duplicate(true)


func conflict(id: String) -> Dictionary:
	return _conflicts.get(id, {}).duplicate(true)


func property_value(target: String, key: String) -> Variant:
	return _properties.get(target, {}).get(key, _targets[target].properties[key].default)


func policy_reader(target: String) -> Callable:
	var picked: Dictionary = _selected.get(target, {})
	return picked.payload if picked.get("kind") == "policy" else Callable()


func has_slot_content(target: String) -> bool:
	return _sealed and _slots.has(target)


func has_replacement(target: String) -> bool:
	return _sealed and _selected.get(target, {}).get("kind") == "replace" and not _invalid_views.has(target)


func context_for(target: String, extra := {}) -> Dictionary:
	var contract: Dictionary = _targets[target]
	var props := {}
	for key: String in contract.get("properties", {}):
		props[key] = property_value(target, key)
	var result := {"target": target, "version": contract.version, "properties": props}
	result.merge(extra.duplicate(true))
	return result


func make_replacement(target: String, context: Dictionary) -> Control:
	if not has_replacement(target):
		return null
	var operation: Dictionary = _selected[target]
	var view := _make(operation.payload, context)
	if view == null:
		_invalid_views[target] = true
	_note(operation, "mounted" if view != null else "invalid_factory", target,
		str(_statuses[operation.owner][operation.id + ":" + target].conflict))
	return view


## A visual replacement can observe state but cannot consume the host's input.
func make_passive_replacement(target: String, extra := {}) -> Control:
	if not has_replacement(target):
		return null
	var view := make_replacement(target, context_for(target, extra))
	if view != null:
		view.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		view.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	return view


func mount_child(host: String, target: String, parent: Control, extra := {}) -> int:
	var operation: Dictionary = _selected.get(host, {})
	if operation.is_empty() or target not in operation.slots:
		return 0
	return mount(target, parent, extra)


func mount(target: String, parent: Control, extra := {}) -> int:
	if not _sealed or not is_instance_valid(parent) or parent.is_queued_for_deletion():
		return 0
	var operations: Array = _slots.get(target, [])
	if operations.is_empty():
		return 0
	var metadata := StringName("_aquarium_slot_" + target.sha256_text())
	if parent.has_meta(metadata):
		return 0 # one mount per slot and host, including failed factories
	parent.set_meta(metadata, true)
	var count := 0
	for operation: Dictionary in operations:
		var node := _make(operation.payload, context_for(target, extra))
		_note(operation, "mounted" if node != null else "invalid_factory", target)
		if node != null:
			parent.add_child(node)
			count += 1
	return count


func _make(factory: Variant, context: Dictionary) -> Control:
	var made: Variant = factory.instantiate() if factory is PackedScene else (factory.call(context) if factory.is_valid() else null)
	if not made is Object or not is_instance_valid(made):
		return null
	if not made is Control or made.get_parent() != null or made.is_inside_tree() or made.is_queued_for_deletion():
		if made is Node and made.get_parent() == null and not made.is_inside_tree() and not made.is_queued_for_deletion():
			made.free()
		return null
	if factory is PackedScene and made.has_method("configure_mod_surface"):
		made.call("configure_mod_surface", context)
	if not is_instance_valid(made) or made.is_queued_for_deletion() or made.get_parent() != null:
		return null
	return made
