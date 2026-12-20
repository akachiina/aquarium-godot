extends RefCounted
## Compiler for an already ordered list of operations on one native story graph.
## A failed composition never mutates the input. Stock indices stay in place.
## Inserted beats are addressed as <operation-id>:<four-digit authored id>.

static func apply_scene(graph: Dictionary, operations: Array, composition_key: String, compile: Callable) -> Dictionary:
	if not graph.get("ok", false):
		return graph.duplicate(true)
	var scene := graph.duplicate(true)
	var chapter: String = scene.name.get_file()
	scene.name = composition_key + "/" + chapter
	var nodes: Array = scene.nodes
	for node: Dictionary in nodes:
		if node.type == "transfer":
			node.scene = composition_key + "/" + str(node.scene).get_file()
	var ids := _indices(nodes)
	if ids.has(null):
		return _fail("Duplicate original beat.")
	var touched := {}
	var tails := {}
	var base_choices := _original_options(nodes)
	var before_entry := {}
	var used := {}
	for raw: Variant in operations:
		if not raw is Dictionary or not raw.get("id") is String or not raw.get("owner") is String or not raw.get("kind") is String:
			return _fail("Invalid operation.")
		var op: Dictionary = raw
		var id: String = op.get("id", "")
		if id == "" or used.has(id):
			return _fail("Missing or duplicate operation: " + id)
		used[id] = true
		if op.kind == "replace_scene":
			if used.size() != 1:
				return _fail(id + ": scene replacement must precede other operations.")
			var replacement: Array = compile.call(op.owner, chapter, op.get("nodes", []), false)
			if replacement.is_empty():
				return _fail(id + ": invalid replacement scene.")
			nodes.clear()
			ids.clear()
			if not _append(nodes, replacement, id, -1, ids, touched, op.owner):
				return _fail(id + ": invalid replacement nodes.")
			scene.entry = 0
			base_choices = _original_options(nodes)
			for node: Dictionary in nodes:
				if node.type == "transfer":
					node.scene = composition_key + "/" + node.scene.get_file()
			continue
		var anchor: String = op.get("anchor", "")
		if not ids.has(anchor):
			return _fail(id + ": missing anchor " + anchor)
		var at: int = ids[anchor]
		var source: Dictionary = nodes[at]
		touched[at] = true
		match op.kind:
			"insert_before", "insert_after", "append_choice":
				var authored: Array = compile.call(op.owner, chapter, op.get("nodes", []), true)
				if authored.is_empty():
					return _fail(id + ": invalid operation body.")
				var base := nodes.size()
				var continuation := at
				if op.kind == "insert_before":
					if not before_entry.has(at):
						before_entry[at] = base
					for prior: Dictionary in nodes:
						_retarget(prior, at, base)
					if scene.entry == at:
						scene.entry = base
				elif op.kind == "append_choice":
					if source.type != "choice" or source.options.size() >= 8 or not op.get("caption") is String:
						return _fail(id + ": invalid choice insertion.")
					if not base_choices.has(at):
						base_choices[at] = source.options.map(func(o: Dictionary): return o.next)
					if not _idx(op.get("resume_option"), base_choices[at].size()):
						return _fail(id + ": invalid original option.")
					continuation = base_choices[at][op.resume_option]
					while before_entry.has(continuation):
						continuation = before_entry[continuation]
					source.options.append({"text":op.caption, "next":base, "mod_label": id + ":option"})
				else:
					if not source.has("next"):
						return _fail(id + ": insert_after needs a single successor.")
					if tails.has(at):
						var exits: Array = tails[at]
						if exits.is_empty():
							return _fail(id + ": previous insert_after does not return.")
						continuation = nodes[exits[0]].next
						for exit: int in exits:
							nodes[exit].next = base
					else:
						continuation = source.next
						source.next = base
					tails[at] = []
					for i in authored.size():
						if authored[i].type == "return":
							tails[at].append(base + i)
				if not _append(nodes, authored, id, continuation, ids, touched, op.owner):
					return _fail(id + ": invalid or duplicate authored beat.")
			"replace_choice":
				var options: Variant = op.get("options")
				if source.type != "choice" or not options is Array or options.size() < 2 or options.size() > 8:
					return _fail(id + ": invalid replacement choice.")
				var next_options := []
				for option: Variant in options:
					if not option is Dictionary or not option.get("text") is String or not ids.has(option.get("target")):
						return _fail(id + ": invalid replacement option target or text.")
					next_options.append({"text":option.text, "next":ids[option.target],
						"mod_label": "%s:option.%d" % [id, next_options.size() + 1]})
				source.options = next_options
			"remove_choice", "redirect":
				if not ids.has(op.get("target")):
					return _fail(id + ": missing destination.")
				var target: int = ids[op.target]
				if op.kind == "remove_choice" and source.type == "choice":
					source.erase("options")
					source.type = "pass"
					source["next"] = target
				elif op.kind == "redirect" and source.type == "choice" and _idx(op.get("option"), source.options.size()):
					source.options[op.option].next = target
				elif op.kind == "redirect" and source.type in ["line","pass"] and not op.has("option") and not op.has("edge"):
					source.next = target
				elif op.kind == "redirect" and source.type in ["branch","if_state"] and op.get("edge") in ["yes","no"] \
						and not op.has("option"):
					source[op.edge] = target
				else:
					return _fail(id + ": incompatible redirect or removal.")
			"condition":
				var replacing: bool = source.type in ["branch", "if_state"]
				if (not replacing and not source.type in ["line", "pass"]) \
						or not ids.has(op.get("yes")) or not ids.has(op.get("no")):
					return _fail(id + ": invalid conditional edge.")
				var gate := {"id":anchor if replacing else id + ":gate",
					"blocked":source.blocked if replacing else [], "cues":source.cues if replacing else [],
					"yes":ids[op.yes], "no":ids[op.no]}
				if not replacing and ids.has(gate.id):
					return _fail(id + ": duplicate gate.")
				if op.has("choice") and not op.has("key") and ids.has(op.choice):
					var prior: Dictionary = nodes[ids[op.choice]]
					if prior.type != "choice" or not _idx(op.get("option"), prior.options.size()):
						return _fail(id + ": invalid conditional choice.")
					gate.merge({"type":"branch", "choice_id":op.choice, "option":op.option})
				elif not op.has("choice") and op.get("key") is String and op.key.is_valid_ascii_identifier() and op.key.length() <= 64 and _scalar(op.get("value")):
					gate.merge({"type":"if_state", "key":op.owner + "/" + op.key, "value":op.value})
				else:
					return _fail(id + ": invalid condition.")
				if replacing:
					nodes[at] = gate
				else:
					source.next = nodes.size()
					ids[gate.id] = nodes.size()
					touched[nodes.size()] = true
					nodes.append(gate)
			_:
				return _fail(id + ": unknown operation.")
	var error := _validate(nodes, scene.entry, touched, ids)
	return scene if error.is_empty() else _fail(error)

static func _append(nodes: Array, body: Array, id: String, continuation: int, ids: Dictionary, touched: Dictionary, owner: String) -> bool:
	var base := nodes.size()
	var names := {}
	for n: Dictionary in body:
		var suffix: String = n.id.get_slice(":", 1)
		if not suffix.is_valid_int() or names.has(n.id) or ids.has(id + ":" + suffix):
			return false
		names[n.id] = id + ":" + suffix
	for raw: Dictionary in body:
		var n := raw.duplicate(true)
		n.id = names[raw.id]
		match n.type:
			"set_state", "if_state":
				n.key = owner + "/" + n.key
		if n.type == "return":
			if continuation < 0:
				return false
			n.type = "pass"
			n["next"] = continuation
		else:
			for field: String in ["next","yes","no"]:
				if n.has(field):
					n[field] += base
			for option: Dictionary in n.get("options", []):
				option.next += base
			if n.type == "branch":
				if not names.has(n.choice_id):
					return false
				n.choice_id = names[n.choice_id]
		ids[n.id] = nodes.size()
		touched[nodes.size()] = true
		nodes.append(n)
	return true

static func _original_options(nodes: Array) -> Dictionary:
	var choices := {}
	for i in nodes.size():
		if nodes[i].type == "choice":
			choices[i] = nodes[i].options.map(func(o: Dictionary): return o.next)
	return choices

static func _indices(nodes: Array) -> Dictionary:
	var result := {}
	for i in nodes.size():
		var id: Variant = nodes[i].get("id")
		if id == null or id == "":
			continue
		if result.has(id):
			result[null] = true
		result[id] = i
	return result

static func _retarget(node: Dictionary, from: int, to: int) -> void:
	for key: String in ["next","yes","no"]:
		if node.get(key) == from:
			node[key] = to
	for option: Dictionary in node.get("options", []):
		if option.next == from:
			option.next = to

static func _idx(value: Variant, count: int) -> bool:
	return value is int and value >= 0 and value < count

static func _scalar(value: Variant) -> bool:
	return value is int or value is bool or (value is String and value.length() <= 256)

static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "error":reason}

static func _can_reach(adjacency: Array, start: int, end: int) -> bool:
	var pending := [start]
	var seen := {start:true}
	while not pending.is_empty():
		var current: int = pending.pop_back()
		if current == end:
			return true
		for next: int in adjacency[current]:
			if not seen.has(next):
				pending.append(next)
				seen[next] = true
	return false

static func _validate(nodes: Array, entry: int, touched: Dictionary, ids: Dictionary) -> String:
	if not _idx(entry, nodes.size()):
		return "Invalid graph entry."
	var adjacency := []
	for n: Dictionary in nodes:
		var links := []
		for field: String in ["next","yes","no"]:
			if n.has(field):
				links.append(n[field])
		for option: Dictionary in n.get("options", []):
			links.append(option.next)
		for edge: Variant in links:
			if not _idx(edge, nodes.size()):
				return "Invalid destination at " + str(n.get("id", "?"))
		if n.type == "branch" and ids.has(n.choice_id):
			var prior: Dictionary = nodes[ids[n.choice_id]]
			if prior.type != "choice" or not _idx(n.option, prior.options.size()):
				return "Referenced choice no longer exists: " + str(n.choice_id)
		adjacency.append(links)
	# Two iterative passes find strongly connected components; a back-edge
	# alone can miss a changed node reached via a different arm of a cycle.
	var reverse := []
	for i in nodes.size():
		reverse.append([])
	for i in nodes.size():
		for target: int in adjacency[i]:
			reverse[target].append(i)
	var visited := {entry:true}
	var finish := []
	var frames := [[entry, 0]]
	while not frames.is_empty():
		var top: Array = frames.back()
		var current: int = top[0]
		if top[1] == adjacency[current].size():
			finish.append(current)
			frames.pop_back()
			continue
		var target: int = adjacency[current][top[1]]
		top[1] += 1
		if not visited.has(target):
			visited[target] = true
			frames.append([target,0])
	var marked := {}
	while not finish.is_empty():
		var start: int = finish.pop_back()
		if marked.has(start):
			continue
		var pending := [start]
		marked[start] = true
		var size := 0
		var modified := false
		while not pending.is_empty():
			var current: int = pending.pop_back()
			size += 1
			modified = modified or touched.has(current)
			for prior: int in reverse[current]:
				if visited.has(prior) and not marked.has(prior):
					marked[prior] = true
					pending.append(prior)
		if modified and (size > 1 or start in adjacency[start]):
			return "Composition contains a cycle at " + str(nodes[start].get("id", "?"))
	for index: int in touched:
		if not visited.has(index):
			return "Unreachable modified beat: " + str(nodes[index].get("id", "?"))
		var node: Dictionary = nodes[index]
		if node.type == "branch" and ids.has(node.choice_id):
			var selected: int = nodes[ids[node.choice_id]].options[node.option].next
			if not _can_reach(adjacency, selected, index):
				return "The tested choice option cannot reach its condition: " + str(node.choice_id)
	return ""
