extends SceneTree
## Evaluator and story graph. The installed checks need an isolated profile (XDG_DATA_HOME).

const Evaluator := preload("res://installation/story_evaluator.gd")
const Context := preload("res://installation/story_import_context.gd")
const GraphData := preload("res://story/story_graph_data.gd")
const Runner := preload("res://story/story_runner.gd")
const Commands := preload("res://installation/story_commands.gd")
const Library := preload("res://story/story_library.gd")
const Stage := preload("res://story/story_stage.gd")
const Saves := preload("res://story/story_saves.gd")
const Importer := preload("res://installation/story_importer.gd")
const Reader := preload("res://story/nexas_script_reader.gd")
const ROOT := "user://game"

# Opcodes used by the synthetic scripts.
const VALUE := 0
const PUSH := 4
const PARAM := 5
const POP := 6
const CALL := 7
const LOAD := 8
const STORE := 14
const LESS := 24 # r0 = r1 < r0
const EQUAL := 25
const LABEL := 27
const END := 28
const INCREMENT := 34
const RETURN := 64
const JUMP := 65 # to the target plus one
const JUMP_ZERO := 66
const JUMP_NOT_ZERO := 67

var _failures := 0
var _completed := 0


func _initialize() -> void:
	_check_constant_loop()
	_check_unknown_branch()
	_check_choice_and_labels()
	_check_endless_loop()
	_check_installed_scripts()
	_check_context()
	_check_scene_graphs()
	_check_runner()
	_check_saved_positions()
	_check_second_scene()
	_check_menus()
	_check_other_destination()
	_check_autosaves()
	_check_save_cards()
	_check_inherited_state()
	_check_message()
	_check_layer_shake()
	check(_completed == 17, "A check stopped before its end (%d of 17 finished)" % _completed)
	if _failures == 0:
		print("Story graph checks passed")
	quit(0 if _failures == 0 else 1)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


static func script(main: Array, functions := [], strings := []) -> Dictionary:
	var ops := func(list: Array) -> Array:
		return list.map(func(pair: Array) -> Dictionary: return {"cmd": pair[0], "arg": pair[1]})
	return {"opcodes": ops.call(main), "constant_strings": strings, "functions": functions.map(
		func(body: Array) -> Dictionary: return {"id": body[0], "opcodes": ops.call(body[1]), "constant_strings": []})}


static func natives(block: Dictionary) -> Array:
	return block.calls.map(func(call: Dictionary) -> int: return call.native)


func _check_constant_loop() -> void:
	# for (i = 0; i < 3; i++) native_1(i)
	var body := [[VALUE, 0], [STORE, 0],
		[VALUE, 0], [LOAD, 0], [PUSH, 0], [VALUE, 3], [POP, 1], [LESS, 0], [JUMP_ZERO, 14],
		[VALUE, 0], [LOAD, 0], [PARAM, 0], [CALL, 0x10001], [INCREMENT, 0], [JUMP, 1], [RETURN, 0]]
	var result := Evaluator.run(script([[CALL, 0x8007], [END, 0]], [[7, body]]))
	check(result.ok and result.blocks[0].calls.map(func(c: Dictionary) -> Array: return c.args) == [[0], [1], [2]],
		"A loop with a known bound is unrolled: %s" % [result])
	_completed += 1


func _check_unknown_branch() -> void:
	var result := Evaluator.run(script([[CALL, 0x15F], [JUMP_ZERO, 2], [CALL, 0x78], [END, 0]]))
	var exit: Dictionary = result.blocks[0].exit
	check(exit.kind == "gap" and "0x15F" in exit.reason and not 0x78 in natives(result.blocks[0]),
		"A branch on an unanswered query stops the path, taking no side: %s" % [result.blocks])
	_completed += 1


func _check_choice_and_labels() -> void:
	# label 0: two options, show; 0 goes to label 10, 1 goes to label 30
	var main := [[LABEL, 0], [CALL, 0x74], [CALL, 0x74], [CALL, 0x75],
		[PUSH, 0], [VALUE, 0], [POP, 1], [EQUAL, 0], [JUMP_NOT_ZERO, 10], [JUMP, 13],
		[LABEL, 99], [VALUE, 10], [PARAM, 0], [CALL, 0x10059], [END, 0],
		[VALUE, 30], [PARAM, 0], [CALL, 0x10059], [END, 0],
		[LABEL, 10], [CALL, 0x78], [END, 0],
		[LABEL, 30], [CALL, 0x79], [END, 0]]
	# jnz -> op 11 (option 0); jmp -> op 14+1 = 15 (option 1)
	main[8] = [JUMP_NOT_ZERO, 10]
	main[9] = [JUMP, 14]
	var result := Evaluator.run(script(main))
	var blocks: Array = result.blocks
	var exit: Dictionary = blocks[0].exit
	check(exit.kind == "choice" and exit.to.size() == 2, "A choice has one path per option: %s" % [exit])
	if exit.kind == "choice" and exit.to.size() == 2:
		var ends: Array = []
		for option: int in exit.to:
			var step: Dictionary = blocks[option].exit
			ends.append(natives(blocks[step.to]) if step.kind == "next" else step)
		check(ends == [[0x78], [0x79]], "Each option reaches its own label: %s" % [ends])
	_completed += 1


func _check_endless_loop() -> void:
	var result := Evaluator.run(script([[CALL, 0x8001], [END, 0]], [[1, [[JUMP, -1], [RETURN, 0]]]]))
	check(result.blocks[0].exit.kind == "gap" and "limit" in result.blocks[0].exit.reason,
		"An endless loop is reported, not hung on: %s" % [result.blocks[0].exit])
	_completed += 1


## Parity with an independent implementation of the same opcodes.
func _check_installed_scripts() -> void:
	var files := Array(DirAccess.get_files_at(ROOT.path_join("script"))).filter(func(name: String) -> bool:
		return name.begins_with("aqu_") and name.ends_with(".bin"))
	check(files.size() == 84, "The installed game has 84 story scripts, saw %d" % files.size())
	var finished := 0
	var total := 0
	for name: String in files:
		var parsed: Dictionary = Reader.new().parse(FileAccess.get_file_as_bytes(ROOT.path_join("script").path_join(name)))
		var result := Evaluator.run(parsed)
		check(result.ok, "%s: %s" % [name, result.get("error", "")])
		if name.ends_with("_en.bin"):
			continue
		for call: Dictionary in Evaluator.linear_calls(parsed):
			if call.native & 0x8000:
				total += 1
				if Evaluator.call_function(parsed, call.native & 0x7FFF, call.args).ok:
					finished += 1
	check(total == 6130 and finished == 2467, "Function calls that finish with no query answered: %d of %d" % [finished, total])
	_completed += 1


## Only what the engine's own code shows may be answered: see the story architecture spec.
func _check_context() -> void:
	var context := Context.new()
	check(context.query(0x15F, [103]) == 0 and context.query(0x209, []) == 0 and context.query(0x67, [5]) == 0,
		"A scene starts with no standing sprite, selection 0 and an empty value map")
	context.apply(0x203, [100])
	context.apply(0x203, [-1])
	context.apply(0x66, [100, 7])
	check(context.query(0x209, []) == 100 and context.query(0x67, [100]) == 7 and context.query(0x67, [101]) == 0,
		"Selection and map follow the script's writes; a negative selection changes nothing")
	var other: RefCounted = context.fork()
	other.apply(0x66, [100, 8])
	check(context.query(0x67, [100]) == 7 and other.signature() != context.signature(), "Paths keep their own state")
	other.apply(0x66, [null, 1])
	check(other.query(0x67, [100]) == null, "A write to an unknown key makes the map unknown")
	context.apply(0x160, [103])
	check(context.query(0x15F, [103]) == null, "After any standing sprite command, existence is not guessed")
	check([1, 2, 3].all(func(index: int) -> bool: return Context.new().query(0x69, [index]) == 1)
		and Context.new().query(0x69, [4]) == null and Context.new().query(0x68, [4]) == null,
		"Only the three named player preferences are answered")
	# The preference branches may only add the call they guard, so taking them loses nothing.
	var script: Dictionary = Reader.new().parse(FileAccess.get_file_as_bytes(ROOT.path_join("script/aqu_01_01.bin")))
	var without := Evaluator.call_function(script, 75, [0], Fixed.new(0))
	var with := Evaluator.call_function(script, 75, [0], Fixed.new(1))
	var added: Array = natives(with)
	for native: int in natives(without):
		added.erase(native)
	check(without.ok and with.ok and added == [0x23, 0x93], "Preferences guard autosave and the skip stop: %s" % [added])
	_completed += 1


func _scene(name: String, language: String) -> Dictionary:
	var built: Dictionary = Importer.build_scene(ROOT, language, name)
	check(built.ok, "%s %s must import: %s" % [name, language, built.get("error", "")])
	if not built.ok:
		return {}
	var data := GraphData.new()
	var problem: String = data.parse(JSON.stringify(built.manifest))
	check(problem.is_empty(), "%s %s must read back: %s" % [name, language, problem])
	return data.manifest


## Follows the single way forward from `index` and returns the nodes met, up to the first fork or stop.
static func chain(manifest: Dictionary, index: int) -> Array:
	var nodes: Array = []
	while index >= 0 and nodes.size() <= manifest.nodes.size():
		var node: Dictionary = manifest.nodes[index]
		nodes.append(node)
		index = node.get("next", -1)
	return nodes


static func lines_of(nodes: Array) -> Array:
	return nodes.filter(func(node: Dictionary) -> bool: return node.type == "line")


## What must not depend on the language: node types, IDs and edges.
static func shape(manifest: Dictionary) -> Array:
	return manifest.nodes.map(func(node: Dictionary) -> Array:
		return [node.type, node.get("id", ""), node.get("next", -1), node.get("scene", ""),
			node.get("options", []).map(func(option: Dictionary) -> int: return option.next)])


func _check_scene_graphs() -> void:
	var opening := _scene("aqu_01_01", "jp")
	if opening.is_empty():
		return
	var nodes := chain(opening, opening.entry)
	var ids: Array = lines_of(nodes).map(func(node: Dictionary) -> String: return node.id)
	check(ids == range(234).map(func(index: int) -> String: return "aqu_01_01:%04d" % index),
		"The opening is one chain of its 234 lines")
	check(nodes.back().type == "transfer" and nodes.back().scene == "aqu_01_02",
		"It ends by moving to aqu_01_02: %s" % [nodes.back().type])

	var second := _scene("aqu_01_02", "jp")
	nodes = chain(second, second.entry)
	var choice: Dictionary = nodes.back()
	check(lines_of(nodes).size() == 65 and choice.type == "choice" and choice.options.size() == 2,
		"aqu_01_02 reaches its first choice after 65 lines: %d, %s" % [lines_of(nodes).size(), choice.type])
	if choice.type != "choice":
		return
	var first := chain(second, choice.options[0].next)
	check(first.back().type == "transfer" and first.back().scene == "aqu_01_03",
		"The first option is followed through to the next script: %s" % [first.back()])
	var other := chain(second, choice.options[1].next)
	check(lines_of(other).size() == 1 and other.back().type == "choice", "The second option asks again")
	check(second.nodes.any(func(node: Dictionary) -> bool: return node.type == "transfer" and node.scene == "mar_01_01"),
		"One way out leads to mar_01_01")
	for name in ["aqu_01_01", "aqu_01_02"]:
		var english := _scene(name, "en")
		var japanese := _scene(name, "jp")
		check(shape(english) == shape(japanese), "%s has the same graph in both languages" % name)
	var transfers: Array = _scene("aqu_01_01", "en").nodes.filter(
		func(node: Dictionary) -> bool: return node.type == "transfer")
	check(transfers.size() == 1 and transfers[0].scene == "aqu_01_02", "A scene name carries no language suffix")
	_completed += 1


static func node(type: String, extra := {}, row := -1) -> Dictionary:
	var made := {"type": type, "cues": [], "gaps": [], "blocked": []}
	if row >= 0:
		made.cues = [{"c": "background", "row": row, "x": 0, "y": 0, "zoom": 100, "gray": false}]
	made.merge(extra, true)
	return made


static func line(id: String, next: int, row := -1) -> Dictionary:
	return node("line", {"id": id, "next": next, "after": [], "text": id, "stops": [], "voice": ""}, row)


## Two scenes and a third that is not ported: a pass, a transfer, a menu with two ways and a gap.
static func story() -> Dictionary:
	return {
		"aqu_01_01": {"ok": true, "name": "aqu_01_01", "entry": 0, "nodes": [
			line("aqu_01_01:0000", 1, 1), node("pass", {"next": 2}, 2), line("aqu_01_01:0001", 3),
			node("transfer", {"scene": "two"}, 3)]},
		"two": {"ok": true, "name": "two", "entry": 0, "nodes": [
			line("two:0000", 1), node("choice", {"id": "two:c00", "options": [{"next": 2, "text": "left"}, {"next": 4, "text": "right"}]}),
			line("two:0001", 3, 10), node("gap", {"reason": "branch on native 0x15F"}),
			line("two:0002", 5, 20), node("transfer", {"scene": "three"})]},
	}


static func runner_over(scenes: Dictionary) -> RefCounted:
	return Runner.new("jp", func(_language: String, name: String) -> Dictionary:
		return scenes.get(name, {"ok": false, "error": "Missing original script: " + name}))


static func ids(runner: RefCounted) -> Array:
	return runner.lines.map(func(entry: Dictionary) -> String: return entry.id)


func _check_runner() -> void:
	var runner := runner_over(story())
	check(runner.start().line.id == "aqu_01_01:0000", "The story starts at its first line")
	var step: Dictionary = runner.advance()
	check(step.line.id == "aqu_01_01:0001" and step.cues.size() == 1 and runner.picture().background.row == 2,
		"Changes between two lines come with the second: %s" % [step.cues])
	check(runner.advance(false).line.id == "two:0000" and runner.scene_name() == "aqu_01_01"
		and ids(runner).size() == 2, "Looking ahead moves nothing")
	step = runner.advance()
	check(step.line.id == "two:0000" and runner.scene_name() == "two" and runner.picture().background.row == 3,
		"The way out of a scene plays into the next")
	step = runner.advance()
	check(step.kind == "choice" and step.choice.options.size() == 2 and runner.advance().kind == "choice"
		and runner.choose(2).is_empty(), "A menu is not walked past")
	check(runner.choose(1).line.id == "two:0002", "An option leads to its own way")
	step = runner.advance()
	check(step.kind == "stop" and "three" in step.reason and runner.advance().kind == "stop"
		and runner.lines.back().id == "two:0002", "Where nothing follows, it says why and stays: %s" % [step])
	check(runner.jump(2) and ids(runner) == ["aqu_01_01:0000", "aqu_01_01:0001", "two:0000"]
		and runner.advance().kind == "choice", "A backlog jump forgets what came after, the answer too")
	check(runner.choose(0).line.id == "two:0001", "The other option can be taken")
	step = runner.advance()
	check(step.kind == "stop" and "0x15F" in step.reason, "A gap is named: %s" % [step])
	var blocked := story()
	blocked.two.nodes[4].blocked = ["0xD8"]
	var other := runner_over(blocked)
	other.start()
	other.advance()
	other.advance()
	other.advance()
	step = other.choose(1)
	check(step.kind == "stop" and "0xD8" in step.reason and other.advance().kind == "choice",
		"A command not implemented stops before its node and keeps the menu: %s" % [step])
	_completed += 1


func _check_saved_positions() -> void:
	var runner := runner_over(story())
	runner.start()
	runner.advance()
	runner.advance()
	runner.advance()
	var at_menu: Dictionary = runner.snapshot(true)
	runner.choose(1)
	var saved: Dictionary = runner.snapshot(true)
	var loaded := runner_over(story())
	check(loaded.restore(saved) and loaded.picture() == runner.picture() and ids(loaded) == ids(runner)
		and ids(loaded).back() == "two:0002" and loaded.snapshot(true) == saved,
		"A save after an option brings back that way, screen and backlog: %s" % [ids(loaded)])
	check(loaded.restore(at_menu) and not loaded.choice.is_empty() and loaded.choose(0).line.id == "two:0001",
		"A save at the menu opens at the menu")
	var old := {"version": 1, "scene": Runner.OLD_SCENE, "beat": "aqu_01_01:0001", "text_complete": true}
	var before := old.duplicate()
	check(loaded.restore(old) and ids(loaded) == ["aqu_01_01:0000", "aqu_01_01:0001"] and old == before,
		"A version 1 save opens on its line and is not rewritten")
	var kept: Array = ids(loaded)
	for broken: Dictionary in [{}, saved.merged({"beat": "two:0009"}, true), saved.merged({"choices": [{}]}, true),
			saved.merged({"entry": {"window": 7}}, true), saved.merged({"version": 3}, true),
			saved.merged({"choices": [{"id": "two:c00", "option": 9}]}, true)]:
		check(not loaded.restore(broken) and ids(loaded) == kept, "An unreadable save changes nothing: %s" % [broken])
	var changed := story()
	changed.aqu_01_01.nodes[0].blocked = ["0xD8"]
	var later := runner_over(changed)
	check(later.restore(saved) and ids(later) == ["two:0000", "two:0002"],
		"If an earlier scene can no longer be replayed, the save still opens: %s" % [ids(later)])
	# The installed opening: a version 2 save shows the same screen as playing there.
	var played := Runner.new("jp")
	played.start()
	for index in 100:
		played.advance()
	var again := Runner.new("en")
	check(again.restore(played.snapshot(false)) and again.picture() == played.picture()
		and again.lines.size() == 101, "A save changes language and keeps the screen")
	_completed += 1


func _check_second_scene() -> void:
	# Both fades go through system/RuleNN.fil, NN one past the low half (the CRuleFade constructor).
	check(Commands.cue(0xD8, [100, 65536, 0]) == {"c": "wipe", "rule": 1, "frames": 60, "wait": true, "flip_x": true}
		and Commands.cue(0xD8, [20, 65537, 1]) == {"c": "wipe", "rule": 2, "frames": 12, "wait": false, "flip_x": true}
		and Commands.cue(0xD8, [100, 0, 0]) == {"c": "wipe", "rule": 1, "frames": 60, "wait": true}
		and Commands.cue(0xD8, [100, 6 | 262144 | 131072, 0]) == {"c": "wipe", "rule": 7, "frames": 60, "wait": true,
			"flip_y": true, "invert": true}
		and Commands.cue(0xD8, [100, 6 | 524288, 0]) == null, "0xD8 reveals through a rule image (bits 16-18 are mirror x, mirror y, invert)")
	check(Commands.cue(0xD9, [100, 0, 0]) == {"c": "wipe", "rule": 1, "frames": 60, "wait": true, "close": true}
		and Commands.cue(0xD9, [100, 65536, 0]) == {"c": "wipe", "rule": 1, "frames": 60, "wait": true, "close": true,
			"flip_x": true}
		and Commands.cue(0xD9, [100, 6 | 524288, 0]) == null, "0xD9 covers through a rule image")
	check(Commands.cue(0xFA, [20, 105, 105, 960, 540, 0]) == {"c": "screen_zoom", "zoom": 105, "frames": 12, "wait": false}
		and Commands.cue(0xFA, [20, 105, 105, 0, 0, 0]) == null, "0xFA zooms the whole screen about its centre")
	var stage := Stage.new()
	stage.play([{"c": "fade", "to": 100, "frames": 0, "wait": false}, {"c": "wipe", "rule": 1, "frames": 30, "wait": true}])
	check(stage.busy() and stage.transition.rule == 1 and stage.fade == 0.0, "The reveal holds the text while it runs")
	stage.advance(15.0)
	check(is_equal_approx(stage.picture().wipe.progress, 0.5), "And knows how far it is")
	stage.advance(15.0)
	check(not stage.busy() and stage.transition == null and not stage.picture().has("wipe"), "Then it is gone")
	# CONFIG's effect speed scales every screen effect: 32 is instant, 0 is twice as long, 16 is as scripted.
	var masked := Stage.new()
	masked.play([{"c": "crossfade", "mask": 3, "frames": 60, "wait": true, "flip_x": true}])
	check(masked.transition.mask == 3 and masked.transition.flip_x and is_equal_approx(masked.wipe_progress(), 0.0),
		"A rule cross fade keeps its rule and runs as a wipe")
	var quick := Stage.new()
	quick.effect_speed = 32
	quick.play([{"c": "wipe", "rule": 1, "frames": 60, "wait": true}])
	check(not quick.busy() and quick.transition == null, "Effect speed 32 makes a wipe instant")
	var slow_wipe := Stage.new()
	slow_wipe.effect_speed = 0
	slow_wipe.play([{"c": "wipe", "rule": 1, "frames": 60, "wait": true}])
	check(slow_wipe.transition.frames == 120, "Effect speed 0 doubles it")
	stage.play([{"c": "wipe", "rule": 1, "frames": 60, "wait": true, "close": true}])
	check(stage.picture().fade == 0.0 and stage.state().fade == 1.0 and stage.picture().wipe.progress == 1.0,
		"Covering starts from the whole picture and is saved as covered")
	stage.advance(45.0)
	check(is_equal_approx(stage.picture().wipe.progress, 0.25), "And closes at the same pace")
	stage.advance(15.0)
	check(not stage.busy() and stage.picture().fade == 1.0 and not stage.picture().has("wipe"), "It stays black")
	_check_click()
	# BlurZoom (FUN_006430b0, FUN_005a1ff0): weight of the new picture 0x100/(n+1), growth per pass in pixels.
	check(Commands.cue(0xFF, [10, 10, 10, 0]) == {"c": "blur", "frames": 6, "level": 23, "zoom": 10, "wait": false}
		and Commands.cue(0xFF, [5, 0, 0, 0]) == {"c": "blur", "frames": 3, "level": 256, "zoom": 0, "wait": false},
		"BlurZoom: %s %s" % [Commands.cue(0xFF, [10, 10, 10, 0]), Commands.cue(0xFF, [5, 0, 0, 0])])
	var pulse: RefCounted = stage.get_script().new()
	pulse.play([{"c": "blur", "frames": 6, "level": 23, "zoom": 10, "wait": false}])
	pulse.advance(3)
	var half: Dictionary = pulse.picture().get("blur", {})
	check(half.get("level", 0.0) < 256.0 and half.get("level", 0.0) > 23.0 and half.get("zoom", 0.0) == 5.0, "The pulse comes on over its frames: %s" % half)
	pulse.complete()
	check(pulse.state().get("blur") == [23.0, 10.0], "Skip lands on the pulse's end: %s" % [pulse.state().get("blur")])
	var again: RefCounted = stage.get_script().new()
	again.restore(pulse.state())
	check(again.state() == pulse.state(), "A restore keeps the pulse")
	pulse.play([{"c": "blur", "frames": 6, "level": 256, "zoom": 0, "wait": false}])
	pulse.complete()
	check(not pulse.state().has("blur") and not pulse.picture().has("blur"), "Off leaves nothing")
	# Object groups (FUN_006affb0, FUN_006b06e0): the rain of aqu_01_13.
	var rain: Array = []
	for call: Array in [[0x1F1, [100, "Rain.spm", 0, 0, 1]], [0x1F3, [100, 1, 1]], [0x1F4, [100, -420, -180, 2280, 740]],
			[0x1F5, [100, -420, -180, 2280, -180]], [0x1F8, [100, 40, 80, -1, -1]], [0x1F7, [100, 4000, 6000, 86, 88]],
			[0x1FC, [100, 100, 3, 100, 0]]]:
		rain.append(Commands.cue(call[0], call[1]))
	check(rain.all(func(cue: Variant) -> bool: return cue is Dictionary and not cue.is_empty()), "Group calls convert: %s" % [rain])
	var rain_seed := 0 # Exercise the same spread before and after restoring; the actual rain remains random.
	var wet: RefCounted = stage.get_script().new()
	wet._groups._random.seed = rain_seed
	wet.play(rain)
	var drops: Array = wet.picture().get("groups", [])
	check(drops.size() > 10 and drops.all(func(drop: Dictionary) -> bool: return drop.name == "rain.spm" and drop.y < 740 and drop.x >= -420 and drop.x < 2280), "A faded-in group is already spread out: %d" % drops.size())
	check(drops.any(func(drop: Dictionary) -> bool: return drop.y > 300), "down the screen, not only at its birth line")
	check(drops.all(func(drop: Dictionary) -> bool: return drop.alpha == 0.0), "A new mode-3 rain group starts its prewarmed drops at zero alpha")
	var before := str(drops)
	wet.advance(2)
	check(str(wet.picture().groups) != before and wet.picture().groups.size() > 10, "and it goes on falling")
	drops = wet.picture().groups
	var passing: Array = drops.filter(func(drop: Dictionary) -> bool: return drop.age >= 2)
	var newborn: Array = drops.filter(func(drop: Dictionary) -> bool: return drop.age < 2)
	check(not passing.is_empty() and passing.all(func(drop: Dictionary) -> bool: return is_equal_approx(drop.alpha, 2.0 / 60.0)),
		"The already moving drops fade in over the authored 60 ticks")
	check(newborn.size() == 2 and newborn.all(func(drop: Dictionary) -> bool: return drop.alpha == 1.0),
		"Newborn drops take the group's target alpha immediately")
	var skipped: RefCounted = stage.get_script().new()
	skipped.play(rain)
	skipped.complete()
	check(skipped.state() == wet.state() and skipped.state().groups[100].alpha == 1.0, "Skip reaches the same state")
	check(skipped.picture().groups.all(func(drop: Dictionary) -> bool: return drop.alpha == 1.0),
		"Skipping also lands the prewarmed drops, not just their saved target")
	var reloaded: RefCounted = stage.get_script().new()
	reloaded._groups._random.seed = rain_seed
	reloaded.restore(wet.state())
	check(reloaded.state() == wet.state() and reloaded.picture().groups.size() > 10, "A load brings the rain back")
	check(reloaded.picture().groups.all(func(drop: Dictionary) -> bool: return drop.alpha == 1.0),
		"A restore keeps the final intensity without playing the fade over again")
	check(wet.pulsing() and not wet.animating(), "Rain never ends, so nothing waits for it")
	wet.play([Commands.cue(0x1F2, [100])])
	check(not wet.state().has("groups") and not wet.picture().has("groups"), "Removing a group takes its marks at once")
	# Hearts: born one at a time, rising, gone when they leave the clip.
	var love: RefCounted = stage.get_script().new()
	love.play([Commands.cue(0x1F1, [500, "FeelIcon_H.spm", 0, 0, 1]), Commands.cue(0x1F3, [500, 150, 150]),
		Commands.cue(0x1F4, [500, 0, 0, 800, 720]), Commands.cue(0x1F5, [500, 400, 300, 400, 300]),
		Commands.cue(0x1F7, [500, 100, 100, 270, 270])])
	love.advance(89)
	check(love.picture().groups.is_empty(), "Nothing before the interval")
	love.advance(1)
	check(love.picture().groups.size() == 1 and love.picture().groups[0].y == 300.0, "One mark after it: %s" % [love.picture().groups])
	check(love.picture().groups[0].alpha == 1.0, "Groups without FadeObjectGroup keep their full image alpha")
	love.advance(60)
	check(is_equal_approx(love.picture().groups[0].y, 240.0), "rising a pixel a frame: %s" % [love.picture().groups[0].y])
	love.advance(241)
	check(love.picture().groups.all(func(mark: Dictionary) -> bool: return mark.y >= 0.0), "and dropped above the clip")
	# RasterXObject (FUN_00650930) on the mark of vertical lines.
	var raster: Variant = Commands.cue(0x190, [10, 200, 4, 70, 8, 0, 0])
	check(raster == {"c": "raster", "id": 10, "frames": 120, "amplitude": 4, "frequency": 70, "speed": 8,
		"queue": false, "wait": false}, "RasterXObject: %s" % [raster])
	var waving: RefCounted = stage.get_script().new()
	waving.play([{"c": "icon", "id": 10, "name": "feelicon.spm", "page": 0, "x": 0, "y": 0}, raster])
	# CCounter gives integer speed before it advances for the next tick.
	var previous := 0.0
	for point: Array in [[0.0, 0, 0], [29.5, 0, 896], [30.0, 1, 960], [60.0, 2, 5760],
			[90.0, 3, 14400], [119.0, 3, 26432], [120.0, 4, 26880], [128.0, 4, 30976],
			[248.0, 4, 26880]]:
		waving.advance(point[0] - previous)
		var wave: Dictionary = waving.picture().layers[10].wave
		check(wave.amplitude == point[1] and wave.clock == point[2],
			"Native raster at age %s: %s" % [point[0], wave])
		previous = point[0]
	var batched: RefCounted = stage.get_script().new()
	batched.play([{"c": "icon", "id": 10, "name": "feelicon.spm", "page": 0, "x": 0, "y": 0}, raster])
	batched.advance(248)
	check(batched.picture().layers[10].wave == waving.picture().layers[10].wave,
		"The same clock is reached at any frame grouping")
	stage.play([{"c": "screen_zoom", "zoom": 105, "frames": 12, "wait": false}])
	stage.advance(12.0)
	check(is_equal_approx(stage.picture().screen_zoom, 1.05) and stage.state().screen_zoom == 1.05, "The zoom stays")
	stage.play([{"c": "screen_zoom", "zoom": 100, "frames": 12, "wait": false}])
	stage.complete()
	check(not stage.state().has("screen_zoom"), "Back at 100%% it leaves no trace in the state")
	var marked: Dictionary = Library._markup("このぐらいの@r露出@ろ・し・ゅ・つ@の方")
	check(marked.text == "このぐらいの露出の方" and marked.ruby == [{"from": 6, "count": 2, "text": "ろ・し・ゅ・つ"}],
		"@r puts a reading above its words: %s" % [marked])
	var slow: Dictionary = Library._markup("@m00@aゆっくり")
	check(slow.text == "ゆっくり" and slow.text_speed == 0 and slow.auto_advance, "@m00@a: typing speed 0 and a line that goes on by itself")
	check(Library._markup("@m04@aそう").text_speed == 4 and Library._markup("ふつう").text_speed == -1
		and not Library._markup("ふつう").auto_advance, "@mNN is the line's typing speed; no mark leaves the player's")
	check(Library._markup("くせに～@t0397このこの～").text == "くせに～このこの～"
		and Library._markup("@n@t0244@hMARINE_A201IKなく").text == "\nなく"
		and Library._markup("Hm.@t0100@hAQUA_A101KNBut it").text == "Hm.But it", "Voice timing marks are not text")
	var Screen := load("res://story/story_screen.gd")
	check(Screen.auto_wait_frames("あいう", 50.0) == float((6 + 100) * 16 / 20 + 1)
		and Screen.auto_wait_frames("ab", 100.0) == 1.0 and Screen.auto_wait_frames("", 0.0) == float(100 * 32 / 20 + 1),
		"Auto waits (N + 100) * (32 - speed) / 20 + 1 frames, N in half glyphs: %s" % Screen.auto_wait_frames("あいう", 50.0))
	check(Screen.skip_wait_frames(100.0) == 1.0 and Screen.skip_wait_frames(0.0) == 8.0, "Skip goes on every 9 - level frames")
	var timed: Array = Library._markup("くせに～@t0397このこの～@t0420！").voice_marks
	check(timed.size() == 2 and timed[0].glyph == 4 and timed[0].ms == 3970 and timed[1].glyph == 9 and timed[1].ms == 4200,
		"@tNNNN is the glyph that waits for the voice and the time, in centiseconds: %s" % [timed])
	var scene := _scene("aqu_01_02", "jp")
	var nodes := chain(scene, scene.entry)
	var unfinished: Array = nodes.filter(func(entry: Dictionary) -> bool: return not entry.blocked.is_empty())
	check(unfinished.is_empty(), "Nothing blocks the way to the first choice: %s" % [unfinished.map(
		func(entry: Dictionary) -> Array: return entry.blocked)])
	check(lines_of(nodes).any(func(entry: Dictionary) -> bool: return "@t" in entry.gaps), "The timing marks are named gaps")
	for language in ["jp", "en"]:
		var runner := Runner.new(language)
		var step: Dictionary = runner.start()
		while step.kind == "line":
			step = runner.advance()
		check(step.kind == "choice" and runner.choice.id == "aqu_01_02:c00" and runner.lines.size() == 234 + 65,
			"%s plays from the start to the first choice: %s %d" % [language, step.get("reason", step.kind), runner.lines.size()])
		if step.kind != "choice":
			continue
		check(not runner.picture().window and runner.picture().background.row == 24,
			"The menu appears over the picture without the message window: %s" % [runner.picture()])
		var texts: Array = runner.choice.options.map(func(option: Dictionary) -> String: return option.text.strip_edges())
		check(texts.size() == 2 and not texts[0].is_empty() and texts[0] != texts[1], "Both options have text")
		var card: Dictionary = Runner.describe(language, runner.snapshot(true))
		check(card.get("text") == "[%s][%s]" % texts and card.get("speaker") == "",
			"The card of a save made at a menu lists its options: %s" % [card.get("text")])
	_completed += 1


func _check_menus() -> void:
	var runner := runner_over(story())
	runner.start()
	runner.advance()
	runner.advance()
	runner.advance()
	runner.choose(1)
	var menus: Array = runner.lines.back().get("menus", [])
	check(menus.size() == 1 and menus[0].options == ["left", "right"] and menus[0].chosen == 1,
		"The backlog keeps the menu before the line it led to: %s" % [menus])
	var loaded := runner_over(story())
	check(loaded.restore(runner.snapshot(true)) and loaded.lines.back().get("menus", []).size() == 1
		and loaded.lines.back().menus[0].chosen == 1, "A loaded save has the menu in its backlog too")
	check(loaded.jump_menu(loaded.lines.size() - 1, 0) and loaded.choice.get("id") == "two:c00"
		and ids(loaded).back() == "two:0000" and loaded.choose(0).line.id == "two:0001"
		and loaded.lines.back().menus[0].chosen == 0, "A jump to the menu asks it again: %s" % [ids(loaded)])
	var directory := "user://choice-check"
	DirAccess.remove_absolute(directory + "/chosen.dat")
	var saves := Saves.new(directory)
	check(not saves.was_chosen("two:c00", 1), "Nothing is chosen at first")
	saves.mark_chosen("two:c00", 1)
	var reopened := Saves.new(directory)
	check(reopened.was_chosen("two:c00", 1) and not reopened.was_chosen("two:c00", 0),
		"A chosen option is remembered between runs")
	DirAccess.remove_absolute(directory + "/chosen.dat")
	DirAccess.remove_absolute(directory)
	var Choice: GDScript = load("res://story/story_choice.gd")
	var boxes: Array = Choice.layout(["何事も引き際が肝心", "退路なんて最初からなかった"])
	check(boxes == [Rect2(694, 417, 531, 64), Rect2(694, 517, 531, 64)], "The boxes of the first menu sit as observed: %s" % [boxes])
	check(absf(Choice.layout(["できるワケがない", "男に二言はない！"])[0].size.x - 335.0) <= 1.0,
		"And the second menu is narrower")
	check(Choice.glow(0.0) == Color(0, 0, 0) and Choice.glow(0.307).is_equal_approx(Color8(222, 74, 0))
		and Choice.glow(0.614).is_equal_approx(Color(0, 0, 0)), "The box under the pointer pulses every 0.614 s")
	_completed += 1


## An effect icon's page is the language's own (wait_2.spm is page 0 in jp, 1 in en), so a save opened
## in the other language shows the same screen with that page.
func _without_pages(screen: Dictionary) -> Dictionary:
	var copy := screen.duplicate(true)
	for layer: Dictionary in copy.layers.values():
		layer.erase("page")
	return copy


## The installed way through three menus into the next route, saved there and opened in the other language.
func _check_other_destination() -> void:
	var runner := Runner.new("jp")
	var step: Dictionary = runner.start()
	var answered := 0
	while step.kind != "stop":
		if step.kind == "choice":
			step = runner.choose(1)
			answered += 1
		else:
			step = runner.advance()
	check(answered == 3 and runner.scene_name() == "mar_01_01", "Always the second option leaves for mar_01_01: %d %s" % [answered, step.reason])
	# mar_01_01 ends with LoadScript "Title.bin": the story hands back to the title, with its closing cues.
	check(step.kind == "stop" and step.get("title", false) and not step.cues.is_empty(), "The end of mar_01_01 returns to the title: %s" % [step.get("reason")])
	# CancelSkipMode and VoicePlay (0x92, 0x225).
	check(Commands.cue(0x92, []) == {"c": "cancel_skip"}, "0x92 cancels skip mode")
	check(Commands.cue(0x225, [1, "Change_View_Akarui", 0]) == {"c": "voice", "name": "change_view_akarui", "character": 1}, "0x225 plays the character's voice")
	# The English script writes furigana with an empty reading around an emphasised word.
	var marked: Dictionary = load("res://story/story_library.gd")._markup("Which means the @rheroine@@ is me!")
	check(marked.text == "Which means the heroine is me!" and marked.ruby.is_empty(), "An empty reading: %s" % marked)
	# A voice id may carry a letter (01922B), and a mark the port does not know is left in the text for the
	# library to block the line (not its whole scene).
	var scene: Dictionary = load("res://story/story_library.gd").scene("jp", "mar_01_01")
	check(scene.ok and scene.nodes.any(func(node: Dictionary) -> bool:
		return node.get("id") == "mar_01_01:0164" and node.voice == "01922B" and node.blocked.is_empty()),
		"A lettered voice id is read: %s" % scene.get("error", ""))
	check("@" in load("res://story/story_library.gd")._markup("a @q9 b").text, "An unknown mark stays in the text")
	var Styled := load("res://story/story_library.gd")
	check(not "@" in Styled._markup("「ご主人様」@s0003").text, "The mark back to the normal style is not text")
	# @s00NN is a row of system.dat's font styles: row 0 is the muttering one (22x27), the story's is 36x40.
	var muttered: Dictionary = Styled._markup("@s0001「ご主人様」@s0003")
	check(muttered.text == "「ご主人様」" and muttered.glyph_scale.is_equal_approx(Vector2(22.0 / 36.0, 27.0 / 40.0)),
		"@s0001 draws the line in the small style: %s %s" % [muttered.text, muttered.glyph_scale])
	check(Styled._markup("@s6060「！」").glyph_scale.is_equal_approx(Vector2(60.0 / 36.0, 60.0 / 40.0)),
		"@sWWHH is a glyph cell, against the story's 36x40")
	var loaded := Runner.new("en")
	var count := func(from: RefCounted) -> int:
		var menus := 0
		for entry: Dictionary in from.lines:
			menus += entry.menus.size()
		return menus
	check(loaded.restore(runner.snapshot(true)) and ids(loaded) == ids(runner) and _without_pages(loaded.picture()) == _without_pages(runner.picture())
		and count.call(loaded) == 3 and count.call(runner) == 3,
		"Its save opens in either language with screen, backlog and menus")
	_completed += 1


## Autosaves take slots 121 to 144, the newest first, as the original's two Auto tabs do.
func _check_autosaves() -> void:
	var directory := "user://autosave-check"
	var catalogue := directory + "/slots.dat"
	DirAccess.remove_absolute(catalogue)
	var runner := Runner.new("jp")
	runner.start()
	var made: Array[Dictionary] = []
	for index in 27:
		made.append(runner.snapshot(true))
		runner.advance()
	var saves := Saves.new(directory)
	var beat := func(slot: int) -> String: return saves.peek(slot).get("snapshot", {}).get("beat", "")
	check(saves.autosave(made[0]) and beat.call(121) == made[0].beat, "The first autosave takes the first Auto slot")
	check(saves.autosave(made[1]) and beat.call(121) == made[1].beat and beat.call(122) == made[0].beat,
		"A newer one pushes the older down")
	saves.toggle_lock(122)
	check(not saves.stored(122).get("locked", false) and not saves.edit_comment(122, "changed")
		and not saves.delete_slot(122), "Players cannot toggle, edit or delete an Auto slot")
	# Keep the protection flag on Auto slots from legacy catalogues.
	var legacy := saves.stored(122)
	legacy["locked"] = true
	saves._commit(122, legacy)
	saves.autosave(made[2])
	check(beat.call(121) == made[2].beat and beat.call(122) == made[0].beat and beat.call(123) == made[1].beat,
		"A locked autosave stays where it is: %s" % [[beat.call(121), beat.call(122), beat.call(123)]])
	for index in range(3, 27):
		saves.autosave(made[index])
	check(beat.call(121) == made[26].beat and beat.call(144) == made[4].beat and beat.call(122) == made[0].beat
		and saves.peek(145).is_empty() and saves.peek(1).is_empty(),
		"The oldest unlocked one is dropped; manual and quick slots are untouched: %s" % [beat.call(144)])
	check(saves.newest_slot() == 121 and Saves.new(directory).peek(144) == saves.peek(144),
		"Autosaves are on disk and the newest is marked as such")
	check(not saves.autosave({}), "Nothing unreadable is autosaved")
	var broken := FileAccess.open(catalogue, FileAccess.WRITE)
	broken.store_var("not a catalogue")
	broken.close()
	var damaged := FileAccess.get_file_as_bytes(catalogue)
	var damaged_saves := Saves.new(directory)
	check(not damaged_saves.autosave(made[0]) and FileAccess.get_file_as_bytes(catalogue) == damaged,
		"A catalogue that cannot be read is never replaced behind the player's back")
	damaged_saves.toggle_lock(1)
	check(damaged_saves.stored(1).is_empty() and FileAccess.get_file_as_bytes(catalogue) == damaged,
		"A lock click does not replace an unreadable catalogue")
	broken = FileAccess.open(catalogue, FileAccess.WRITE)
	broken.store_var({1: null, 2: {"locked": true}})
	broken.close()
	damaged = FileAccess.get_file_as_bytes(catalogue)
	damaged_saves = Saves.new(directory)
	check(damaged_saves.stored(2).get("locked", false), "Valid entries in a damaged catalogue still load")
	damaged_saves.toggle_lock(3)
	check(damaged_saves.stored(3).is_empty() and FileAccess.get_file_as_bytes(catalogue) == damaged,
		"A malformed slot entry is not discarded when another slot changes")
	broken = FileAccess.open(catalogue, FileAccess.WRITE)
	broken.store_var({2: {"locked": true}, Saves.TOTAL_SLOTS + 1: {"locked": true}})
	broken.close()
	damaged = FileAccess.get_file_as_bytes(catalogue)
	damaged_saves = Saves.new(directory)
	damaged_saves.toggle_lock(3)
	check(damaged_saves.stored(2).get("locked", false) and damaged_saves.stored(3).is_empty()
		and FileAccess.get_file_as_bytes(catalogue) == damaged,
		"Changing a known slot does not erase an unsupported catalogue entry")
	DirAccess.remove_absolute(catalogue)
	var clean := Saves.new(directory)
	clean.toggle_lock(1)
	check(Saves.new(directory).stored(1).get("locked", false), "A fresh catalogue still saves a lock")
	DirAccess.remove_absolute(catalogue)
	DirAccess.remove_absolute(directory)
	_completed += 1


## SAVE/LOAD lists saves from a file of its own: no story is replayed, and slots.dat is not touched.
func _check_save_cards() -> void:
	var directory := "user://cards-check"
	var catalogue := directory + "/slots.dat"
	var cards := directory + "/cards.dat"
	for path: String in [catalogue, cards]:
		DirAccess.remove_absolute(path)
	var runner := Runner.new("jp")
	runner.start()
	for index in 5:
		runner.advance()
	var saved: Dictionary = runner.snapshot(true)
	var card := Runner.card_of(runner)
	check(card.get("id") == saved.beat and not str(card.get("text")).is_empty() and card.get("stage") == runner.picture()
		and card.get("language") == "jp", "The card of where one is: %s" % [card.get("id")])
	Library.described.clear()
	var saves := Saves.new(directory)
	check(saves.write(1, saved, card) and Library.described.is_empty(), "Writing with a card replays nothing")
	var reopened := Saves.new(directory)
	check(reopened.newest_slot() == 1 and reopened.peek(1).get("snapshot") == saved and Library.described.is_empty(),
		"Nor does asking about it later")
	check(reopened.cards.get_card(saved, "jp") == card, "The card is on disk")
	check(reopened.cards.get_card(saved, "en").is_empty(), "One per language")
	var bytes := FileAccess.get_file_as_bytes(catalogue)
	check(Saves.Cards.rebuild(saved, "jp") == card, "Working it out again gives the same")
	check(str(Saves.Cards.rebuild(saved, "en").get("language")) == "en" and Library.described.is_empty(),
		"Without the shared caches, so a thread may do it")
	var broken: Dictionary = saved.duplicate(true)
	broken["scene"] = "aqu_99_99"
	check(Saves.Cards.rebuild(broken, "jp").is_empty(), "What cannot be resolved has no card")
	reopened._commit(2, {"snapshot": broken, "saved_at": 1.0})
	check(reopened.peek(2).get("unresolved") == true and not reopened.write(2, saved, card),
		"And its save stays protected")
	check(reopened.cards.request(saved, "en"), "A card is asked for")
	var until := Time.get_ticks_msec() + 10000
	while reopened.cards.get_card(saved, "en").is_empty() and Time.get_ticks_msec() < until:
		reopened.cards.pump()
		OS.delay_msec(5)
	check(reopened.cards.get_card(saved, "en").get("id") == saved.beat, "A worker brings it")
	check(reopened.cards.request(broken, "jp"), "An unresolvable one too")
	until = Time.get_ticks_msec() + 10000
	while reopened.cards.request(broken, "jp") and Time.get_ticks_msec() < until:
		reopened.cards.pump()
		OS.delay_msec(5)
	check(not reopened.cards.request(broken, "jp"), "Which is not asked for again and again")
	reopened.cards.forget()
	check(reopened.cards.request(broken, "jp"), "Until told to forget: the data may only have been missing")
	reopened.cards.finish()
	bytes = FileAccess.get_file_as_bytes(catalogue)
	var damaged := FileAccess.open(cards, FileAccess.WRITE)
	damaged.store_string("not cards")
	damaged.close()
	var after := Saves.new(directory)
	check(after.cards.get_card(saved, "jp").is_empty() and after.peek(1).get("snapshot") == saved,
		"A damaged cards file only means doing them again")
	check(FileAccess.get_file_as_bytes(catalogue) == bytes, "And the saves are as they were")
	check(after.delete_slot(1) and after.delete_slot(2) == false, "Deleting still works")
	var game_root := Library.game_root
	Library.game_root = "user://no-such-game"
	after.cards.forget()
	after.cards.put(saved, card)
	check(after.cards.get_card(saved, "jp").is_empty(), "Without the story data a card is not believed")
	Library.game_root = game_root
	after.cards.forget()
	for path: String in [catalogue, cards]:
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)
	_completed += 1


## The engine never clears the scripts' own map between scripts, and the importer starts each one
## from an empty map. For what can be played today, no map seen left behind may change anything.
func _check_inherited_state() -> void:
	var slots := {84: -1}
	for key in range(104, 120):
		slots[key] = -1
	var left := [{94: 1280, 194: 1280}, {3: 150, 13: -150, 94: 1280, 194: 1280}, {3: -300, 94: 1280, 95: 960}, slots]
	for scene: String in ["aqu_01_01", "aqu_01_02", "mar_01_01"]:
		var script: Dictionary = Reader.new().parse(FileAccess.get_file_as_bytes(ROOT.path_join("script/%s.bin" % scene)))
		var clean := _playable(Importer.scene_graph(script, scene))
		check(not clean.is_empty(), "%s has something to play" % scene)
		for values: Dictionary in left:
			check(_playable(Importer.scene_graph(script, scene, Seeded.new(values))) == clean,
				"%s must not depend on what an earlier script left: %s" % [scene, values.keys()])
	# The control: key 1 is how the replay gallery tells a script it was launched from there.
	var opening: Dictionary = Reader.new().parse(FileAccess.get_file_as_bytes(ROOT.path_join("script/aqu_01_01.bin")))
	check(_playable(Importer.scene_graph(opening, "aqu_01_01", Seeded.new({1: 1})))
		!= _playable(Importer.scene_graph(opening, "aqu_01_01")), "The comparison can see inherited state")
	_completed += 1


## The nodes a player can reach before the story stops at something not implemented, without indices.
static func _playable(graph: Dictionary) -> Array:
	var found: Array = []
	if not graph.ok:
		return found
	var seen := {}
	var pending: Array = [graph.entry]
	while not pending.is_empty():
		var index: int = pending.pop_front()
		if seen.has(index):
			continue
		seen[index] = true
		var node: Dictionary = graph.nodes[index].duplicate(true)
		if node.type == "gap" or not node.blocked.is_empty():
			found.append(["stop", node.type, node.get("id", ""), node.blocked])
			continue
		if node.has("next"):
			pending.append(node.next)
			node.erase("next")
		for option: Dictionary in node.get("options", []):
			pending.append(option.next)
			option.erase("next")
		found.append(node)
	return found


class Seeded:
	extends "res://installation/story_import_context.gd"

	func _init(values := {}) -> void:
		_values = values.duplicate()


class Fixed:
	extends "res://installation/story_import_context.gd"
	var preference: int

	func _init(value: int) -> void:
		preference = value

	func query(native: int, args: Array) -> Variant:
		return preference if native == 0x69 else super(native, args)


## FUN_00628550: a click ends a script wait whose second argument is 0. Transitions and moving sprites
## are waited for to the end (recordings of the original: two clicks during a crossfade change nothing).
func _check_click() -> void:
	check(Commands.cue(0x5, [100, 0]) == {"c": "wait", "frames": 60, "click": true}
		and Commands.cue(0x5, [100, 1]) == {"c": "wait", "frames": 60}, "Only some waits can be clicked away")
	var stage := Stage.new()
	stage.play([{"c": "wait", "frames": 60, "click": true}, {"c": "crossfade", "frames": 120, "wait": true},
		{"c": "wait", "frames": 30}])
	stage.advance(10.0)
	stage.click()
	check(stage.transition != null and stage.transition.elapsed == 0.0 and stage.busy(),
		"The click ends the wait; the crossfade starts and plays")
	stage.advance(30.0)
	stage.click()
	check(stage.busy() and stage.transition != null and stage.transition.elapsed == 30.0,
		"A click does not cut a transition")
	stage.advance(90.0)
	stage.click()
	check(stage.busy(), "Nor a wait that is not to be clicked away")
	stage.advance(30.0)
	check(not stage.busy(), "Which ends by itself")


## The window comes and goes in 32 - speed frames (FUN_0067ff70) and the text an advance leaves behind in
## 6 (32 - speed) / 16 (FUN_00681580): 16 and 6 with CONFIG's "Textbox" in the middle.
func _check_message() -> void:
	var message: Node2D = load("res://story/story_message.gd").new()
	message.present(true, true)
	check(message.alpha == 1.0 and not message.moving(), "A loaded screen is simply there")
	message.present(false, false)
	check(message.alpha == 1.0 and message.moving(), "Closing starts from the whole window")
	message.advance(8.0)
	check(is_equal_approx(message.alpha, 0.5), "Half gone after 8 frames: %s" % message.alpha)
	message.advance(8.0)
	check(message.alpha == 0.0 and not message.moving(), "Gone after 16")
	message.present(true, false)
	message.advance(4.0)
	check(is_equal_approx(message.alpha, 0.25), "And back at the same pace: %s" % message.alpha)
	message.advance(12.0)
	message.leave_text()
	check(message.holding() and message.moving(), "An advance leaves the old text on its way out")
	message.advance(3.0)
	check(is_equal_approx(message.left, 0.5), "Half gone after 3 frames: %s" % message.left)
	message.advance(3.0)
	check(not message.holding() and not message.moving(), "Gone after 6, and the new text may begin")
	message.present(true, true)
	message.present(false, true)
	message.present(true, false, true)
	check(message.alpha == 1.0, "A text without a window is simply there")
	message.leave_text()
	message.present(true, false, true)
	check(message.holding(), "And still leaves the one before it gently")
	message.hurry()
	check(not message.holding(), "A player who asks for the whole text does not wait for the old one")
	message.speed = 32
	message.present(false, false)
	message.advance(1.0)
	check(message.alpha == 0.0, "At the fastest setting a frame is enough")
	message.free()
	_completed += 1


## 0x18F takes (id, total, direction bits, size, half a swing, queued, wait), like the standing sprites'
## shake and with the same wave (FUN_0061bdf0). Total 0 shakes for as long as the layer stays: the
## yellow mark of aqu_01_02:0033 moves up-left and down-right, 3.5 px each way every 24 frames.
func _check_layer_shake() -> void:
	var endless: Dictionary = Commands.cue(0x18F, [10, 0, 10, 5, 20, 0, 0])
	check(endless == {"c": "jitter", "id": 10, "total": 0, "direction": 10, "size": 5, "frames": 12,
		"queue": false, "wait": false}, "A shake without a duration is a cue: %s" % [endless])
	var stage: RefCounted = load("res://story/story_stage.gd").new()
	stage.play([{"c": "icon", "id": 10, "name": "x.spm", "page": 0, "x": 100, "y": 200}, endless])
	var at := func() -> Vector2:
		var layer: Dictionary = stage.picture().layers[10]
		return Vector2(layer.x, layer.y) + stage.picture().offsets.get(10, Vector2.ZERO) - Vector2(100, 200)
	stage.advance(6.0)
	var reach: Vector2 = at.call()
	check(is_equal_approx(absf(reach.x), 5.0 * sqrt(0.5)) and is_equal_approx(reach.x, reach.y),
		"Furthest after half a swing, along the diagonal: %s" % reach)
	stage.advance(12.0)
	check(at.call().is_equal_approx(-reach), "And as far the other way one swing later: %s" % at.call())
	stage.advance(1200.0)
	check(stage.pulsing() and at.call().length() > 1.0, "It never ends")
	var kept: Dictionary = stage.state()
	stage.restore(kept)
	stage.advance(6.0)
	check(at.call().is_equal_approx(reach), "A loaded screen shakes again: %s" % at.call())

	stage.play([Commands.cue(0x18F, [10, 0, 8, 7, 100, 0, 0])])
	stage.advance(30.0)
	check(is_zero_approx(at.call().x) and is_equal_approx(absf(at.call().y), 7.0), "8 is up and down: %s" % at.call())
	stage.play([Commands.cue(0x18F, [10, 10, 1, 8, 1, 1, 0])])
	stage.advance(2.5)
	check(at.call().length() > 0.0, "A short one shakes at random: %s" % at.call())
	stage.advance(10.0)
	check(at.call() == Vector2.ZERO and not stage.animating(), "And stops, taking the endless one with it")
	_completed += 1
