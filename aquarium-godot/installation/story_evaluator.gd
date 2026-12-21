extends RefCounted
## Runs a script at import time to learn what it does. Playback never loads this.
## Opcodes follow the original interpreter (FUN_007b9070). The result is a graph of blocks:
## {calls: [{native, args, string_indices, function, at}], exit: {kind, ...}}; `at` only outside functions.
## A branch on a value that only exists while playing ends its path as a gap; no side is assumed.

# Structural natives: the script's flow goes through these, not through its own jumps.
const OPTION := 0x74 # adds an option to the next menu
const CHOICE := 0x75 # shows the menu and returns the chosen index
const GOTO := 0x59 # to a label of this script
const TRANSFER := 0x57 # to another script
const CAMERA_X := 0x11C
const CAMERA_Y := 0x11D
const SYSTEM := 0x40000000 # variable addresses that outlive the script
const SYSTEM_STORE := -1 # pseudo native: a write to such a variable
const STEP_LIMIT := 200000

const OP_LABEL := 27
const OP_END := 28
const OP_CALL := 7
const OP_RETURN := 64
const COMPOUND := {48: 9, 49: 10, 50: 11, 51: 12, 52: 13, 53: 17, 54: 18, 55: 19}


## Answers the engine queries the importer can prove. This one answers none.
class NoAnswers:
	func query(_native: int, _args: Array) -> Variant:
		return null

	func apply(_native: int, _args: Array) -> void:
		pass

	func fork() -> RefCounted:
		return self

	func signature() -> String:
		return ""


static func run(script: Dictionary, host: RefCounted = null, audit := false) -> Dictionary:
	var graph := {"script": script, "blocks": [], "labels": {}, "label_blocks": {}, "audit": audit}
	for index in script.opcodes.size():
		if script.opcodes[index].cmd == OP_LABEL:
			graph.labels[int(script.opcodes[index].arg)] = index + 1
	if script.opcodes.is_empty():
		return {"ok": false, "error": "The script has no instructions", "blocks": []}
	var first := 0
	if script.opcodes[0].cmd == OP_LABEL:
		first = _label_block(graph, int(script.opcodes[0].arg), host if host != null else NoAnswers.new())
	else:
		first = _path(graph, 0, _frame(script.opcodes, script.constant_strings), host if host != null else NoAnswers.new())
	assert(first == 0)
	return {"ok": true, "blocks": graph.blocks}


## The main stream read straight through, jumps ignored: its calls with their constant arguments.
static func linear_calls(script: Dictionary) -> Array:
	var frame := _frame(script.opcodes, script.constant_strings)
	var calls: Array = []
	for op: Dictionary in script.opcodes:
		if op.cmd == OP_CALL:
			var call := _take_call(frame, int(op.arg))
			calls.append(call)
			frame.r[0] = null
			if call.native == CAMERA_X or call.native == CAMERA_Y:
				frame.r[0] = {"camera": "x" if call.native == CAMERA_X else "y", "offset": 0}
		elif not int(op.cmd) in [OP_END, OP_RETURN, 65, 66, 67]:
			_step(frame, int(op.cmd), int(op.arg), calls)
	return calls


## One function call with its arguments: {ok, value, calls, reason}.
static func call_function(script: Dictionary, id: int, args: Array, host: RefCounted = null) -> Dictionary:
	var calls: Array = []
	var budget := [STEP_LIMIT]
	var result := _function(script, id, args, calls, host if host != null else NoAnswers.new(), budget)
	return {"ok": not result.has("reason"), "value": result.get("value"), "calls": calls,
		"reason": result.get("reason", "")}


static func _frame(ops: Array, strings: Array, local: Variant = null) -> Dictionary:
	return {"ops": ops, "strings": strings, "local": local, "r": [0, 0], "stack": [], "params": [], "indices": [],
		"vars": {}} # the script's own variables, once the script itself has written them (a macro's loop counter)


static func _label_block(graph: Dictionary, label: int, host: RefCounted) -> int:
	if graph.label_blocks.has(label):
		var known: Array = graph.label_blocks[label]
		if known[1] == host.signature():
			return known[0]
		return _gap_block(graph, "paths meet at label %d with different state" % label)
	if not graph.labels.has(label):
		return _gap_block(graph, "no label %d" % label)
	graph.label_blocks[label] = [graph.blocks.size(), host.signature()]
	return _path(graph, graph.labels[label], _frame(graph.script.opcodes, graph.script.constant_strings), host)


static func _gap_block(graph: Dictionary, reason: String) -> int:
	graph.blocks.append({"calls": [], "exit": {"kind": "gap", "reason": reason}})
	return graph.blocks.size() - 1


## Follows the main stream from `pc` until it leaves the block; returns the block's index.
static func _path(graph: Dictionary, pc: int, frame: Dictionary, host: RefCounted) -> int:
	var block := {"calls": [], "exit": {}}
	var index: int = graph.blocks.size()
	graph.blocks.append(block)
	var pending := {"kind": "end"}
	var budget := [STEP_LIMIT]
	var ops: Array = frame.ops
	while pc < ops.size():
		budget[0] -= 1
		if budget[0] < 0:
			pending = {"kind": "gap", "reason": "step limit"}
			break
		var command := int(ops[pc].cmd)
		var argument := int(ops[pc].arg)
		if command == OP_END:
			break
		if command == OP_CALL:
			var call := _take_call(frame, argument)
			call["at"] = pc # position in the main stream, which names lines and menus
			var target: int = call.native
			if target == GOTO:
				if call.args.size() > 0 and call.args[0] is int:
					pending = {"kind": "next", "label": call.args[0]}
				else:
					pending = {"kind": "gap", "reason": "goto without a constant label"}
				frame.r[0] = null
			elif target & 0x8000:
				# Each call from the story has its own budget: a long scene calls many that search
				# every place, and a function that never returns still runs out.
				var result := _function(graph.script, target & 0x7FFF, call.args, block.calls, host, [STEP_LIMIT], graph.audit)
				if result.has("reason"):
					pending = {"kind": "gap", "reason": result.reason}
					break
				frame.r[0] = result.value
			elif target == CHOICE:
				_record(block.calls, call, host)
				pending = _choice(graph, block, pc, frame, host)
				break
			else:
				if target == TRANSFER:
					if call.args.size() > 0 and call.args[0] is String:
						# Title.bin is not a story script: loading it is the way back to the title screen.
						pending = {"kind": "title"} if str(call.args[0]).to_lower() == "title.bin" \
							else {"kind": "transfer", "scene": str(call.args[0]).trim_suffix(".bin").to_lower()}
					else:
						pending = {"kind": "gap", "reason": "transfer without a constant script"}
				frame.r[0] = _record(block.calls, call, host)
			pc += 1
			continue
		var step := _step(frame, command, argument, block.calls)
		if step.has("reason"):
			pending = {"kind": "gap", "reason": step.reason}
			break
		pc = step.get("jump", pc) + 1
	if pending.kind == "next":
		pending = {"kind": "next", "to": _label_block(graph, pending.label, host)}
	block.exit = pending
	return index


## One path per option: each continues after the menu with its index as the menu's result.
static func _choice(graph: Dictionary, block: Dictionary, pc: int, frame: Dictionary, host: RefCounted) -> Dictionary:
	var options := 0
	for call: Dictionary in block.calls:
		if call.native == OPTION:
			options += 1
	if options == 0:
		return {"kind": "gap", "reason": "a menu with no option in its block"}
	var paths: Array = []
	for option in options:
		var branch := frame.duplicate()
		for key in ["r", "stack", "params", "indices"]:
			branch[key] = frame[key].duplicate(true)
		branch.r[0] = option
		paths.append(_path(graph, pc + 1, branch, host.fork()))
	return {"kind": "choice", "to": paths}


static func _function(script: Dictionary, id: int, args: Array, calls: Array, host: RefCounted,
		budget: Array, audit := false) -> Dictionary:
	var body: Dictionary = {}
	for function: Dictionary in script.functions:
		if function.id == id:
			body = function
	if body.is_empty():
		return {"reason": "no function %d" % id}
	var local := {}
	for position in args.size():
		local[position] = args[position]
	var frame := _frame(body.opcodes, body.constant_strings, local)
	var pc := 0
	while pc < frame.ops.size():
		budget[0] -= 1
		if budget[0] < 0:
			return {"reason": "step limit in function %d" % id}
		var command := int(frame.ops[pc].cmd)
		var argument := int(frame.ops[pc].arg)
		if command == OP_RETURN:
			break
		if command == OP_CALL:
			var call := _take_call(frame, argument)
			if call.native & 0x8000:
				var result := _function(script, call.native & 0x7FFF, call.args, calls, host, budget, audit)
				if result.has("reason"):
					return result
				frame.r[0] = result.value
			elif call.native in [OPTION, CHOICE, GOTO]:
				return {"reason": "flow command 0x%X inside function %d" % [call.native, id]}
			else:
				call["function"] = true
				if audit:
					call["audit_function"] = id
					call["audit_pc"] = pc
				call.string_indices = call.string_indices.map(func(_index: int) -> int: return -1)
				frame.r[0] = _record(calls, call, host)
			pc += 1
			continue
		var step := _step(frame, command, argument, calls)
		if step.has("reason"):
			return step
		pc = step.get("jump", pc) + 1
	return {"value": frame.r[0]}


static func _take_call(frame: Dictionary, argument: int) -> Dictionary:
	var first := maxi(frame.params.size() - (argument >> 16), 0)
	var call := {"native": argument & 0xFFFF, "args": frame.params.slice(first),
		"string_indices": frame.indices.slice(first), "function": false}
	frame.params.resize(first)
	frame.indices.resize(first)
	return call


## Records a native call and returns what it hands back.
static func _record(calls: Array, call: Dictionary, host: RefCounted) -> Variant:
	var answer: Variant = host.query(call.native, call.args)
	host.apply(call.native, call.args)
	if call.native in [0x23, 0x93] and host.has_method("take_pref"):
		call["pref"] = host.take_pref()
	calls.append(call)
	if answer != null:
		return answer
	if call.native == CAMERA_X or call.native == CAMERA_Y:
		return {"camera": "x" if call.native == CAMERA_X else "y", "offset": 0}
	return {"unknown": "native 0x%X" % call.native}


## Every instruction but calls, returns and block ends: {}, {jump: target} or {reason}.
static func _step(frame: Dictionary, command: int, argument: int, calls: Array) -> Dictionary:
	var r: Array = frame.r
	match command:
		0:
			r[0] = argument
		4:
			frame.stack.append(r[argument])
		5:
			var value: Variant = r[0]
			var index := -1
			# A string argument below zero names a function's string variable.
			if argument != 0 and value is int and value < 0 and frame.local != null and frame.local.get(value) is String:
				value = frame.local[value]
			elif argument != 0 and value is int and value >= 0 and value < frame.strings.size():
				index = value
				value = frame.strings[index]
			elif value is Dictionary and value.has("unknown"):
				value = null
			frame.params.append(value)
			frame.indices.append(index)
		6:
			if frame.stack.is_empty():
				return {"reason": "empty stack"}
			r[argument] = frame.stack.pop_back()
		8:
			var address: Variant = r[argument]
			if not address is int:
				r[argument] = {"unknown": _source(address)}
			elif address >= 0 and address & SYSTEM:
				r[argument] = {"unknown": "system variable %d" % (address ^ SYSTEM)}
			elif frame.local == null:
				r[argument] = frame.vars[address] if frame.vars.has(address) else {"unknown": "script variable %d" % address}
			else:
				r[argument] = frame.local.get(address, 0)
		9, 10, 11, 12, 13, 15, 16, 17, 18, 19, 21, 22, 23, 24, 25, 26, 45, 46:
			r[0] = _compute(command, r[1], r[0])
		20:
			if r[0] is int:
				r[0] = ~r[0]
		43:
			if r[0] is int:
				r[0] = int(r[0] == 0)
		14, 34, 35, 48, 49, 50, 51, 52, 53, 54, 55:
			var address: Variant = r[0] if argument == -1 else argument
			var value: Variant = r[1] if argument == -1 else r[0]
			if not address is int:
				return {"reason": "store through " + _source(address)}
			if address >= 0 and address & SYSTEM:
				calls.append({"native": SYSTEM_STORE, "args": [address ^ SYSTEM, value if value is int else null],
					"string_indices": [-1, -1], "function": frame.local != null})
			elif frame.local == null:
				# A variable the script writes from numbers it knows stays known; anything else stops the story here.
				var known: Variant = null
				if command == 14:
					known = value
				elif frame.vars.has(address):
					known = frame.vars[address]
					if command == 34 or command == 35:
						known = _compute(9 if command == 34 else 10, known, 1) if known is int else null
					else:
						known = _compute(COMPOUND[command], known, value) if known is int and value is int else null
				if not known is int:
					return {"reason": "the script writes its own variable %d" % address}
				frame.vars[address] = known
			elif command == 14:
				# A string variable (below zero) keeps the text, not its number in this function's table.
				if address < 0 and value is int and value >= 0 and value < frame.strings.size():
					value = frame.strings[value]
				frame.local[address] = value
			elif command == 34 or command == 35:
				frame.local[address] = _compute(9 if command == 34 else 10, frame.local.get(address, 0), 1)
			else:
				frame.local[address] = _compute(COMPOUND[command], frame.local.get(address, 0), value)
		65, 66, 67:
			if command != 65 and not r[0] is int:
				return {"reason": "branch on " + _source(r[0])}
			if command == 65 or (command == 66) == (r[0] == 0):
				return {"jump": argument}
		27, 29, 44, 71, 72, 73: # markers, and argument ranges the call routine only checks
			pass
		_:
			return {"reason": "unknown opcode %d" % command}
	return {}


static func _source(value: Variant) -> String:
	if value is Dictionary:
		return str(value.get("unknown", "camera position"))
	return "a value that is not a number"


## Which run-time number a value stands for ("" when it is not one).
static func _symbol(value: Variant) -> String:
	if value is Dictionary and value.has("offset"):
		if value.has("camera"):
			return "camera " + str(value.camera)
		if value.has("stand"):
			return "stand %d %s %s" % [value.stand, value.axis, "target" if value.get("target", false) else ("delta" if value.get("minus_target", false) else "live")]
	return ""


static func _compute(command: int, left: Variant, right: Variant) -> Variant:
	# A symbol is a number the engine only knows at run time: the camera position or a standing sprite's
	# live offset, each plus a constant. Adding or subtracting constants keeps it; two of the same cancel.
	var from_symbol: bool = _symbol(left) != ""
	var to_symbol: bool = _symbol(right) != ""
	if (command == 9 or command == 10) and from_symbol and right is int:
		var moved: Dictionary = left.duplicate()
		moved.offset = left.offset + (right if command == 9 else -right)
		return moved
	# The motion query can read a live position before it lands. The original
	# emotion macros cancel the matching destination and offset queries.
	if command == 10 and from_symbol and to_symbol and left.has("stand") \
			and not left.get("target", false) and right.get("target", false) \
			and left.stand == right.stand and left.axis == right.axis and not left.has("minus_target"):
		var shifted: Dictionary = left.duplicate()
		shifted.offset -= right.offset
		shifted.minus_target = true
		return shifted
	if command == 9 and from_symbol and to_symbol:
		for pair: Array in [[left, right], [right, left]]:
			if pair[0].get("minus_target", false) and pair[1].get("target", false) \
					and pair[0].stand == pair[1].stand and pair[0].axis == pair[1].axis:
				var landed: Dictionary = pair[0].duplicate()
				landed.erase("minus_target")
				landed.offset += pair[1].offset
				return landed

	# A sprite's live position minus a camera-relative number (the sprite's own target, as the script
	# sees it), then plus one again: the camera drops out. `minus` remembers the axis in between.
	if command == 10 and from_symbol and to_symbol and left.has("stand") and not left.has("minus") \
			and right.has("camera"):
		var shifted: Dictionary = left.duplicate()
		shifted.offset = left.offset - right.offset
		shifted.minus = right.camera
		return shifted
	if command == 9 and from_symbol and to_symbol:
		for pair: Array in [[left, right], [right, left]]:
			if pair[0].has("stand") and pair[0].get("minus") != null and pair[1].has("camera") \
					and pair[1].camera == pair[0].minus:
				var landed: Dictionary = pair[0].duplicate()
				landed.erase("minus")
				landed.offset = pair[0].offset + pair[1].offset
				return landed
	if command == 9 and to_symbol and left is int:
		var moved: Dictionary = right.duplicate()
		moved.offset = right.offset + left
		return moved
	if command == 10 and from_symbol and to_symbol and _symbol(left) == _symbol(right):
		return left.offset - right.offset
	if command == 9 and left is String:
		return left + str(right)
	if not left is int or not right is int:
		for value: Variant in [left, right]:
			if value is Dictionary and value.has("unknown"):
				return value
		return {"unknown": "arithmetic on a value that is not a number"}
	match command:
		9: return left + right
		10: return left - right
		11: return left * right
		12: return left / right if right != 0 else 0
		13: return left % right if right != 0 else 0
		15: return int(left != 0 or right != 0)
		16: return int(left != 0 and right != 0)
		17: return left | right
		18: return left & right
		19: return left ^ right
		21: return int(right <= left)
		22: return int(left <= right)
		23: return int(right < left)
		24: return int(left < right)
		25: return int(left == right)
		26: return int(left != right)
		45: return left >> (right & 31)
		46: return left << (right & 31)
	return {"unknown": "operator %d" % command}
