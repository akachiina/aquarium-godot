extends SceneTree
## Standing sprites: the catalogue, what the importer answers about them, their cues, the stage and the view.

const ROOT := "user://game"

var _failures := 0
var _completed := 0


func _initialize() -> void:
	_check_catalog()
	_check_table_answers()
	_check_objects()
	_check_cues()
	_check_stage()
	_check_view()
	_check_expressions()
	_check_icons()
	_check_pan_notes()
	_check_icon_frames()
	_check_needs()
	_check_whole_story()
	check(_completed == 12, "A check stopped before its end (%d of 12 finished)" % _completed)
	if _failures == 0:
		print("Story stand checks passed")
	quit(1 if _failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _check_catalog() -> void:
	var Catalog: GDScript = load("res://installation/stand_catalog.gd")
	var catalog: Dictionary = Catalog.load_catalog(ROOT)
	check(catalog.ok, "The installed tables load: %s" % catalog.get("reason", ""))
	if not catalog.ok:
		return
	check(catalog.rows.size() == 1575, "stand.dat has 1575 rows")
	check(catalog.places[107].at == Vector2i(960, 1080), "Place 107 is the centre")
	check(catalog.places[103].at.x == 600 and catalog.places[104].at.x == 1320, "Places 103 and 104 are the sides")
	check(catalog.places[0].instant and not catalog.places[107].instant, "The third column marks instant places")
	var row: int = Catalog.row_named(catalog, "AQUA_0101EG")
	check(row >= 0 and catalog.rows[row].page == 1 and catalog.rows[row].file == "aqua_0101aw.spm",
		"A row names its file, in lower case, and its page")
	check(catalog.rows[row].portrait == "f_aqua_0101eg.png", "The face is distinct from the standing-sprite atlas")
	check(catalog.rows[row].character == 0, "A row names its character")
	check(Catalog.row_named(catalog, "NOBODY") == -1, "An unknown name has no row")
	var missing: Dictionary = Catalog.load_catalog("user://no-such-game")
	check(not missing.ok and not str(missing.reason).is_empty(), "A missing table says why")
	_completed += 1


func _context() -> RefCounted:
	return load("res://installation/story_importer.gd").context_for(ROOT)


func _check_table_answers() -> void:
	var context := _context()
	check(context.query(0x15F, [107]) == 0 and context.query(0x151, [107]) == -1, "An empty place has no sprite")
	check(context.query(0x157, [107]) == 960 and context.query(0x158, [107]) == 1080, "A place has its coordinates")
	context.apply(0x11E, [107, 0, 0, 20, 0, 0, 100, 100, 100])
	check(context.query(0x15F, [107]) == 1 and context.query(0x151, [107]) == 0, "A shown sprite exists, with its row")
	check(context.query(0x159, [107]) == 0 and context.query(0x15A, [107]) == 0, "A new sprite has no offset")
	context.apply(0x125, [107, 0, -300, 99999, 0, 0])
	check(context.query(0x159, [107]) == -300 and context.query(0x15A, [107]) == 0, "A move sets the offset; 99999 keeps it")
	check(context.query(0x153, [107]) == 660, "The screen position is the place plus the offset")
	check(context.query(0x155, [107]) - context.query(0x153, [107]) == 960, "Still, 0x155 is one place further than 0x153")
	context.apply(0x11E, [107, 1, 0, 20, 0, 0, 100, 100, 100])
	check(context.query(0x151, [107]) == 1 and context.query(0x159, [107]) == -300, "A new expression keeps the offset")

	# A move that nothing waits for leaves the live position unknown until the script waits.
	context.apply(0x125, [107, 50, 100, 99999, 0, 0])
	var live: Variant = context.query(0x155, [107])
	check(live is Dictionary and live.stand == 107 and live.axis == "x" and live.offset == 1920
			and context.query(0x159, [107]) == 100,
		"In motion the live position is a symbol for the stage to read, the destination is a number")
	context.apply(0x13F, [-1, 0])
	check(context.query(0x155, [107]) == 2020, "After the wait it is known again")
	context.apply(0x125, [107, 50, 0, 0, 0, 1])
	check(context.query(0x155, [107]) == 1920, "A move that waits itself leaves nothing unknown")

	# The camera is only known while the game runs: an offset built from it stays symbolic.
	context.apply(0x125, [107, 0, {"camera": "x", "offset": 10}, 0, 0, 0])
	check(context.query(0x153, [107]) == {"camera": "x", "offset": 970}, "A camera offset stays a camera offset")

	# What was kept relative to the camera was a fixed number for the engine: a pan must not move it.
	var panned: RefCounted = context.fork()
	panned.apply(0x66, [43, {"camera": "x", "offset": 10}])
	panned.apply(0x100, [30, {"camera": "x", "offset": -150}, {"camera": "y", "offset": 0}, 0])
	check(panned.query(0x159, [107]) == {"stand": 107, "axis": "x", "offset": 0, "target": true}
		and panned.query(0x67, [43]) == {"camera": "x", "offset": 160}, "An in-flight pan reads the stored stand target but rebases ordinary camera values")
	panned.apply(0x100, [0, 0, 0, 0])
	panned.apply(0x125, [107, 0, {"camera": "x", "offset": 10}, 0, 0, 0])
	panned.apply(0x100, [0, 200, 0, 0])
	check(panned.query(0x159, [107]) == {"camera": "x", "offset": -190}, "Between two known places too")
	panned.apply(0x98, [0, 0, 100, 100, 100])
	check(panned.query(0x159, [107]) == {"camera": "x", "offset": 10}, "A new picture puts the camera at the origin")

	var copy: RefCounted = context.fork()
	copy.apply(0x120, [-1, 0, 20, 0])
	check(copy.query(0x15F, [107]) == 0 and context.query(0x15F, [107]) == 1, "A fork does not share the table")
	check(copy.signature() != context.signature(), "Different tables, different signatures")
	context.apply(0x203, [1])
	check(context.query(0x15F, [107]) == 0, "Each plane has its own table")
	context.apply(0x203, [0])
	context.apply(0x120, [107, 0, 20, 0])
	check(context.query(0x15F, [107]) == 0, "Erasing one place empties it")
	var camera := {"camera": "x", "offset": 10}
	context.apply(0x66, [43, camera])
	context.apply(0x66, [44, 7])
	check(context.query(0x67, [43]) == camera and context.query(0x67, [44]) == 7,
		"A camera position kept in the scripts' map does not make the map unknown")
	var Evaluator: GDScript = load("res://installation/story_evaluator.gd")
	check(Evaluator._compute(9, 5, camera) == {"camera": "x", "offset": 15}, "A number plus the camera is the camera")
	check(Evaluator._compute(10, camera, 4) == {"camera": "x", "offset": 6}, "The camera less a number is the camera")
	check(Evaluator._compute(10, {"camera": "x", "offset": 1000}, camera) == 990,
		"Two positions against the same camera differ by a number")
	var outside: RefCounted = _context()
	outside.apply(0x11E, [-1, 0, 0, 20, 0, 0, 100, 100, 100])
	check(outside.query(0x15F, [-1]) == 0, "A place outside the table shows nothing, as in the engine")
	var unused: RefCounted = _context()
	unused.apply(0x11F, [107, 0, 0, 0, 100, 0, 0, 20, 0, 100, 100, 100])
	check(unused.query(0x15F, [107]) == null, "A stand command the story never uses leaves the table unknown")
	_completed += 1


func _check_objects() -> void:
	var context := _context()
	check(context.query(0x1DB, [500]) == 0 and context.query(0x1DC, [500, 600, 10]) == 500, "The first id is free")
	context.apply(0x175, [500, "feelicon", 0, 0, 0])
	check(context.query(0x1DB, [500]) == 1 and context.query(0x1DC, [500, 600, 10]) == 510, "A used id is skipped")
	check(context.query(0x1FF, [500, 600, 10]) == 500, "The second table is separate")
	context.apply(0x181, [500, 0])
	check(context.query(0x1DB, [500]) == 0, "Removing frees the id")
	context.apply(0x175, [501, "feelicon", 0, 0, 0])
	context.apply(0x181, [-1, 0])
	check(context.query(0x1DB, [501]) == 0, "Removing -1 empties the table")
	_completed += 1


## Every story script, both languages: the table must carry the evaluation past the sprites, and
## what one script leaves on screen must not change what the next one does.
func _check_whole_story() -> void:
	var reasons := {}
	var left: Array = [] # [destination, sprites the script handed on]
	var planes := {}
	for name: String in DirAccess.get_files_at(ROOT.path_join("script")):
		if not (name.begins_with("aqu_") or name.begins_with("mar_") or name.begins_with("hub_")):
			continue
		var host := _context()
		host.watch = {"left": left, "planes": planes}
		var graph := _evaluate(name, host)
		for block: Dictionary in graph.blocks:
			if block.exit.get("kind") == "gap":
				var reason: String = block.exit.reason
				reasons[reason] = reasons.get(reason, 0) + 1
	print("story paths that stop early: ", reasons)
	print("planes that receive sprites: ", planes.keys())
	# None is left: the evaluator follows the variables a script writes from numbers it knows (aqu_01_13's loop counter).
	check(reasons.is_empty(), "Story paths stop in the importer: %s" % reasons)

	check(not left.is_empty(), "The comparison has something to compare: some scripts hand sprites on")
	var done := {}
	while not left.is_empty():
		var entry: Array = left.pop_back()
		var key := str(entry)
		if done.has(key):
			continue
		done[key] = true
		if not FileAccess.file_exists(ROOT.path_join("script/" + str(entry[0]))):
			check(false, "Sprites are handed to a script that is not installed: %s" % entry[0])
			continue
		var inherited := _context()
		inherited._stands = entry[1].duplicate(true)
		inherited.watch = {"left": left, "planes": planes}
		check(_trace(_evaluate(entry[0], inherited)) == _trace(_evaluate(entry[0], _context())),
			"%s must not depend on the sprites handed to it: %s" % [entry[0], entry[1].keys()])
	print("scripts entered with sprites on screen: %d cases, none changed by them" % done.size())
	_completed += 1


func _evaluate(name: String, host: RefCounted) -> Dictionary:
	var script: Dictionary = load("res://story/nexas_script_reader.gd").new().parse(
		FileAccess.get_file_as_bytes(ROOT.path_join("script/" + name)))
	return load("res://installation/story_evaluator.gd").run(script, host)


static func _trace(graph: Dictionary) -> Array:
	return graph.blocks.map(func(block: Dictionary) -> Array:
		return [block.calls.map(func(call: Dictionary) -> Array: return [call.native, call.args]),
			block.exit.get("kind", ""), block.exit.get("reason", ""), block.exit.get("scene", "")])


func _check_cues() -> void:
	var Commands: GDScript = load("res://installation/story_commands.gd")
	var catalog: Dictionary = load("res://installation/stand_catalog.gd").load_catalog(ROOT)
	var cue := func(native: int, args: Array) -> Variant: return Commands.cue(native, args, catalog)
	# 131122 is 50 with easing mode 2 in the high half.
	check(cue.call(0x11E, [107, 1138, 2, 131122, 0, 0, 100, 100, 100]) == {"c": "stand", "place": 107,
		"row": 1138, "character": 2, "file": "marine_0201bs.spm", "page": 21, "from": 2, "frames": 30,
		"ease": 2, "wait": true}, "Show: %s" % [cue.call(0x11E, [107, 1138, 2, 131122, 0, 0, 100, 100, 100])])
	check(cue.call(0x11E, [103, 335, -25, 20, 1, 0, 100, 100, 100]).from == 0, "Only 1 to 8 are directions")
	check(cue.call(0x11E, [-1, 335, 0, 20, 1, 0, 100, 100, 100]) == {}, "A place outside the table shows nothing")
	check(cue.call(0x11E, [103, 999999, 0, 20, 1, 0, 100, 100, 100]) == null, "An unknown row stops the story")
	check(cue.call(0x11E, [103, 335, 0, 20, 1, 1, 100, 50, 100]) == null, "A tint is not drawn: it stops the story")
	check(cue.call(0x120, [-1, 0, 20, 1]) == {"c": "stand_erase", "place": -1, "to": 0, "frames": 12,
		"ease": 0, "wait": false}, "Erase")
	check(cue.call(0x125, [104, 65548, {"camera": "x", "offset": 5}, 99999, 1, 0]) == {"c": "stand_move",
		"place": 104, "x": {"camera": "x", "offset": 5}, "y": null, "frames": 7, "ease": 1,
		"queued": true, "wait": false}, "Move")
	check(cue.call(0x128, [107, 50, 110, 120, 0, 0]) == {"c": "stand_scale", "place": 107, "x": 110, "y": 120,
		"frames": 30, "ease": 0, "queued": false, "wait": false}, "Zoom")
	check(cue.call(0x12C, [107, 100, -5, 5, 0]) == {"c": "stand_sway", "place": 107, "frames": 60,
		"from_deg": -5, "to_deg": 5, "queued": false}, "Sway")
	# 0x130: place, total time, direction bits, size, half a swing, queued, wait (FUN_00659aa0).
	check(cue.call(0x130, [103, 60, 16, 20, 120, 0, 0]) == {"c": "stand_shake", "place": 103, "total": 36,
		"direction": 16, "size": 20, "frames": 72, "queued": false, "wait": false}, "Shake")
	var Table: GDScript = load("res://story/story_stand_table.gd")
	# The engine's own update (0x61BDF0): it swings from the place, and fades out over the total time.
	var shaken := func(direction: int, size: int, period: int, total: int, clock: float) -> Vector2:
		return Table.shake_offset(direction, size, period, total, clock)
	check(shaken.call(16, 20, 72, 36, 0.0) == Vector2.ZERO and shaken.call(16, 20, 72, 36, 36.0) == Vector2.ZERO, "Starts and ends in place")
	check(shaken.call(16, 20, 72, 36, 18.0).distance_to(Vector2(0, 10 * sin(PI / 4))) < 0.01,
		"Half way through, half as large, a quarter into the swing: %s" % shaken.call(16, 20, 72, 36, 18.0))
	check(shaken.call(8, 10, 20, 0, 10.0).distance_to(Vector2(0, -10)) < 0.01
		and shaken.call(8, 10, 20, 0, 30.0).distance_to(Vector2(0, 10)) < 0.01, "Endless: up, then down, each swing one period")
	check(shaken.call(4, 10, 20, 0, 10.0).distance_to(Vector2(10, 0)) < 0.01
		and shaken.call(2, 10, 20, 0, 10.0).distance_to(Vector2(-10, 0)) < 0.01, "Right and left")
	check(shaken.call(0x20008, 60, 24, 12, 6.0).distance_to(Vector2(0, -30 * sin(PI / 4))) < 0.01, "High bits do not steer")
	check(shaken.call(0x400, 10, 20, 0, 30.0).distance_to(Vector2(0, -10)) < 0.01, "One-sided bounce stays on its side")
	check(shaken.call(0x40, 10, 40, 0, 10.0).distance_to(Vector2(0, -10)) < 0.01, "A circle takes one period")
	check(cue.call(0x13F, [-1, 0]) == {"c": "stand_wait", "place": -1, "finish": false}, "Wait")
	check(cue.call(0x155, [107]) == {} and cue.call(0x1DC, [500, 600, 10]) == {}, "Queries have no cue")
	for native: int in [0x11E, 0x120, 0x125, 0x128, 0x12C, 0x130, 0x13F]:
		check(cue.call(native, [{"unknown": "x"}]) == null, "0x%X with unknown arguments stops the story" % native)

	# The engine reads only the low half of a duration as time (FUN_005c7b30); the high half is the curve.
	check(Commands.frames(131122) == 30 and Commands.frames(1) == 1 and Commands.frames(100) == 60, "Durations")
	check(cue.call(0x100, [131122, 10, 0, 1]) == {"c": "pan", "frames": 30, "ease": 2, "x": 10, "y": 0, "wait": true},
		"A pan keeps its curve: %s" % [cue.call(0x100, [131122, 10, 0, 1])])

	var Importer: GDScript = load("res://installation/story_importer.gd")
	var built: Dictionary = Importer.build_scene(ROOT, "jp", "aqu_01_02")
	check(built.ok, "aqu_01_02 builds: %s" % built.get("error", ""))
	if built.ok:
		var kinds := {}
		var blocked := {}
		for node: Dictionary in built.manifest.nodes:
			for item: Dictionary in node.cues + node.get("after", []):
				kinds[item.c] = true
			for name: String in node.blocked:
				blocked[name] = true
		check(kinds.has("stand") and kinds.has("stand_move") and kinds.has("stand_scale"), "The scene shows sprites")
		check(["0x11E", "0x125", "0x128", "0x13F"].all(func(name: String) -> bool: return not blocked.has(name)),
			"No sprite command blocks it: %s" % [blocked.keys()])
		# In a held line (@k), 0x84 waits for the player: what follows it comes with the next line.
		var by_id := {}
		for node: Dictionary in built.manifest.nodes:
			by_id[node.get("id", "")] = node
		var held: Dictionary = by_id.get("aqu_01_02:0113", {})
		var next: Dictionary = by_id.get("aqu_01_02:0114", {})
		var kinds_of := func(list: Array) -> Array: return list.map(func(item: Dictionary) -> String: return item.c)
		check(not "pan" in kinds_of.call(held.get("after", [])) and "pan" in kinds_of.call(next.get("cues", [])),
			"The pan after 0x84 waits for the click: %s / %s" % [kinds_of.call(held.get("after", [])), kinds_of.call(next.get("cues", []))])
		var GraphData: GDScript = load("res://story/story_graph_data.gd")
		check(GraphData.new().parse(JSON.stringify(built.manifest)).is_empty(), "The graph it makes is accepted")
		for item: Array in [["stand", "file"], ["stand_erase", "to"], ["stand_move", "frames"],
				["stand_scale", "x"], ["stand_sway", "to_deg"], ["stand_shake", "size"], ["stand_wait", "finish"]]:
			var broken: Dictionary = built.manifest.duplicate(true)
			var good := {"c": item[0], "place": 107, "row": 0, "character": 0, "file": "a.spm", "page": 0,
				"from": 0, "to": 0, "frames": 1, "ease": 0, "wait": false, "queued": false, "finish": false,
				"x": 0, "y": 0, "total": 0, "direction": 0, "size": 0, "from_deg": 0, "to_deg": 0}
			broken.nodes[0].cues = [good]
			check(GraphData.new().parse(JSON.stringify(broken)).is_empty(), "A whole %s is accepted" % item[0])
			good.erase(item[1])
			broken.nodes[0].cues = [good]
			check(not GraphData.new().parse(JSON.stringify(broken)).is_empty(),
				"A %s without its %s is rejected" % [item[0], item[1]])
	_completed += 1


static func _show(place: int, row: int, frames: int, extra := {}) -> Dictionary:
	var cue := {"c": "stand", "place": place, "row": row, "character": 0, "file": "f%d.spm" % row, "page": row,
		"from": 0, "frames": frames, "ease": 0, "wait": false}
	cue.merge(extra, true)
	return cue


static func _moveto(place: int, x: Variant, y: Variant, frames: int, extra := {}) -> Dictionary:
	var cue := {"c": "stand_move", "place": place, "x": x, "y": y, "frames": frames, "ease": 0,
		"queued": false, "wait": false}
	cue.merge(extra, true)
	return cue


static func _erase_cue(place: int, frames: int, extra := {}) -> Dictionary:
	var cue := {"c": "stand_erase", "place": place, "to": 0, "frames": frames, "ease": 0, "wait": false}
	cue.merge(extra, true)
	return cue


func _check_stage() -> void:
	var Stage: GDScript = load("res://story/story_stage.gd")
	var stage: RefCounted = Stage.new()
	stage.play([_show(107, 1, 12)])
	check(stage.picture().stands[107].alpha == 0.0 and not stage.busy(), "A new sprite fades in without holding the text")
	stage.advance(6.0)
	check(is_equal_approx(stage.picture().stands[107].alpha, 0.5), "Half way through the fade")
	stage.advance(6.0)
	check(stage.picture().stands[107].alpha == 1.0, "Fully shown")

	stage.play([_moveto(107, -300, null, 0), {"c": "stand_scale", "place": 107, "x": 110, "y": 110, "frames": 0,
		"ease": 0, "queued": false, "wait": false}, _show(107, 2, 10)])
	var shown: Dictionary = stage.picture().stands[107]
	check(shown.x == -300 and is_equal_approx(shown.scale_x, 1.1) and shown.previous.page == 1 and shown.mix == 0.0,
		"Over a shown sprite, offset and zoom stay and the old one fades out under the new: %s" % shown)
	stage.advance(10.0)
	check(not stage.picture().stands[107].has("previous") and stage.state().stands[107].row == 2, "Then the old one is gone")

	stage.play([_moveto(107, 100, null, 10), _moveto(107, null, 40, 10, {"queued": true})])
	stage.advance(10.0)
	shown = stage.picture().stands[107]
	check(shown.x == 100 and shown.y == 0, "A queued move waits for the one before: %s" % shown)
	stage.advance(5.0)
	check(is_equal_approx(stage.picture().stands[107].y, 20.0), "Then runs")
	check(stage.state().stands[107].y == 40 and stage.state().stands[107].x == 100, "The state is where it is going")
	stage.advance(5.0)

	stage.play([_moveto(107, 0, 0, 10, {"ease": 2})])
	stage.advance(5.0)
	# Mode 2 slows down: after k of n frames, (kn - k(k-1)/2) / (n(n+1)/2) of the way.
	check(is_equal_approx(stage.picture().stands[107].x, 100.0 - 100.0 * 40.0 / 55.0), "Decelerating move")
	stage.complete()

	stage.play([_moveto(107, 200, null, 20, {"wait": true}), {"c": "window", "open": true}])
	check(stage.busy() and not stage.window, "A waiting move holds what follows")
	stage.advance(20.0)
	check(not stage.busy() and stage.window, "Until it arrives")
	stage.play([_moveto(107, 0, null, 20), {"c": "stand_wait", "place": 107, "finish": false}, {"c": "window", "open": false}])
	check(stage.busy() and stage.window, "A wait command holds until the sprite is still")
	stage.advance(20.0)
	check(not stage.busy() and not stage.window, "And lets go")
	stage.play([_moveto(107, 300, null, 20), {"c": "stand_wait", "place": -1, "finish": true}])
	check(not stage.busy() and stage.picture().stands[107].x == 300, "Or finishes it at once")

	stage.play([_erase_cue(-1, 12)])
	check(stage.state().stands.is_empty() and stage.picture().stands.size() == 1, "An erased sprite fades away")
	stage.play([_show(107, 3, 12)])
	check(stage.picture().stands.size() == 2, "A new one may arrive while the old one is still leaving")
	stage.advance(12.0)
	check(stage.picture().stands.size() == 1 and stage.picture().stands[107].row == 3, "And only the new one stays")
	stage.play([_erase_cue(-1, 12, {"wait": true}), {"c": "window", "open": true}])
	check(stage.busy(), "A waiting erase holds the text")
	stage.complete()
	stage.play([_erase_cue(-1, 12, {"wait": true}), {"c": "window", "open": false}])
	check(not stage.busy(), "With nothing to erase there is nothing to wait for")

	# While the screen is being put together for a transition, sprites are simply there.
	stage.play([_show(107, 4, 12, {"wait": true}), {"c": "crossfade", "frames": 30, "wait": true}])
	check(stage.picture().stands[107].alpha == 1.0 and stage.transition != null
		and stage.transition.from.stands.is_empty(), "A sprite set up before a crossfade does not fade by itself")
	stage.complete()

	# Played frame by frame, finished at once, or reopened: one state.
	var beats: Array = []
	for index in 20:
		beats.append([_erase_cue(-1, 12, {"wait": true}), _show(103, index, 12), _show(104, index + 1, 12),
			_moveto(103, index * 10, 0, 8), _moveto(103, null, 5, 8, {"queued": true}),
			{"c": "stand_sway", "place": 104, "frames": 60, "from_deg": -5, "to_deg": 5, "queued": false},
			{"c": "stand_shake", "place": 103, "total": 6, "direction": 16, "size": 8, "frames": 2, "queued": false, "wait": false},
			_show(103, index + 2, 12)])
	var played: RefCounted = Stage.new()
	var skipped: RefCounted = Stage.new()
	for cues: Array in beats:
		played.play(cues)
		for frame in 7:
			played.advance(1.0)
		skipped.play(cues)
		skipped.complete()
	played.complete()
	check(played.state() == skipped.state(), "Played and skipped reach one state: %s / %s" % [played.state(), skipped.state()])
	check(skipped.picture().stands.size() == 2
		and skipped.picture().stands.values().all(func(item: Dictionary) -> bool: return not item.has("previous")),
		"Skipping leaves no ghost: %s" % skipped.picture().stands)
	var reopened: RefCounted = Stage.new()
	reopened.restore(skipped.state())
	check(reopened.state() == skipped.state() and reopened.pulsing() and not reopened.animating(),
		"A reopened screen is the same, with its endless motions running")

	var fast: RefCounted = Stage.new()
	fast.stand_speed = 32
	fast.play([_show(107, 1, 30, {"wait": true}), _show(107, 2, 30), _erase_cue(107, 30)])
	check(not fast.busy() and not fast.animating() and fast.state().stands.is_empty(),
		"At the highest speed showing and erasing are immediate")
	var slow: RefCounted = Stage.new()
	slow.stand_speed = 0
	# Only showing, erasing and changing faces follow the player's sprite speed (FUN_00658bd0 does not).
	var moved: RefCounted = Stage.new()
	moved.stand_speed = 32
	moved.play([_show(107, 1, 12), _moveto(107, 80, 0, 8)])
	moved.advance(4.0)
	check(is_equal_approx(moved.picture().stands[107].x, 40.0), "A move keeps its time: %s" % moved.picture().stands[107].x)
	# A sway starts from the upright sprite, at the point of its swing nearest to it.
	var swaying: RefCounted = Stage.new()
	swaying.play([_show(107, 1, 0), {"c": "stand_sway", "place": 107, "frames": 40, "from_deg": -5, "to_deg": 5, "queued": false}])
	var angles: Array = [swaying.picture().stands[107].angle]
	for step in 2:
		swaying.advance(10.0)
		angles.append(swaying.picture().stands[107].angle)
	check(absf(angles[0]) < 0.01 and is_equal_approx(angles[1], 5.0) and absf(angles[2]) < 0.01, "Sway: %s" % [angles])
	slow.play([_show(107, 1, 30)])
	slow.advance(30.0)
	check(is_equal_approx(slow.picture().stands[107].alpha, 0.5), "At the lowest speed everything takes twice as long")

	# Seen on the original: a new background comes without the screen zoom of the one before.
	var zoomed: RefCounted = Stage.new()
	zoomed.play([{"c": "screen_zoom", "zoom": 90, "frames": 12, "wait": false},
		{"c": "background", "row": 1, "x": 0, "y": 0, "zoom": 100, "gray": false}])
	zoomed.advance(20.0)
	check(zoomed.state().get("screen_zoom", 1.0) == 1.0, "A new background resets the screen zoom: %s" % zoomed.state())

	# A save keeps what a scene entered with, sprites and the screen's zoom included.
	var Runner: GDScript = load("res://story/story_runner.gd")
	var entry: Dictionary = skipped.state()
	entry["screen_zoom"] = 0.9
	var saved: Dictionary = Runner._normalized({"version": Runner.SAVE_VERSION, "scene": "aqu_01_02", "beat": "x",
		"text_complete": true, "entry": entry, "choices": [], "history": [], "flags": {}})
	check(saved.entry.stands == entry.stands and saved.entry.get("screen_zoom") == 0.9, "Entry state survives: %s" % [saved.get("entry")])
	_completed += 1


func _check_view() -> void:
	var View: GDScript = load("res://story/story_stand_view.gd")
	var view: RefCounted = View.new()
	check(view.setup(ROOT), "The places load")
	var catalog: Dictionary = load("res://installation/stand_catalog.gd").load_catalog(ROOT)
	var row: int = load("res://installation/stand_catalog.gd").row_named(catalog, "AQUA_0101AW")
	var sprite := {"place": 107, "file": catalog.rows[row].file, "page": catalog.rows[row].page, "x": 0.0, "y": 0.0,
		"scale_x": 1.0, "scale_y": 1.0}
	check(view.rect(sprite) == Rect2(960 - 479, 1080 - 1023, 900, 2169), "Place plus the sprite's own rectangle: %s" % view.rect(sprite))
	sprite.x = -300.0
	check(view.rect(sprite).position.x == 960 - 479 - 300, "An offset moves it")
	# 0x128 grows about the point 900 px above the sprite's feet position.
	sprite.x = 0.0
	sprite.scale_x = 1.2
	sprite.scale_y = 1.2
	check(view.transform(sprite).origin.is_equal_approx(Vector2(960, 180))
		and view.transform(sprite).get_scale().is_equal_approx(Vector2(1.2, 1.2)), "Zoom is about that point: %s" % view.transform(sprite))
	check((view.transform(sprite) * Vector2(0, 900)).is_equal_approx(Vector2(960, 180 + 900 * 1.2)), "Feet move away from it")
	check(view.ready({107: sprite}), "An installed sprite is ready")
	check(not view.ready({107: {"place": 107, "file": "nobody.spm", "page": 0}}), "A missing file says so")
	# Behind to front by place alone: 0x128's zoom is not part of the engine's key.
	var order: Array = View.order({104: _at(104, 1.0), 103: _at(103, 1.2), 107: _at(107, 1.0)})
	check(order.map(func(item: Dictionary) -> int: return item.place) == [103, 104, 107], "Draw order: %s" % [order])
	# Sprites stand in the camera's world, like the emotion marks.
	var Visuals: GDScript = load("res://story/story_visuals.gd")
	check(Visuals.world_offset({"background": {"x": -150.0, "y": -300.0}}) == Vector2(150, 300)
		and Visuals.world_offset({"background": null}) == Vector2.ZERO, "The camera moves what stands in front of it")
	# A screen zoom below 100% shows more of the background instead of shrinking the screen.
	var seen: Rect2 = Visuals.zoomed_out(Rect2(100, 100, 1920, 1080), 0.9)
	check(seen.position.distance_to(Vector2(100 - 1920 / 18.0, 40)) < 0.01 and seen.size.distance_to(Vector2(1920 / 0.9, 1200)) < 0.01,
		"The seen region grows about its centre: %s" % seen)
	_check_blend(View)
	_completed += 1


## A change of picture is a straight mix of the two, as the original's frames are: nothing behind the
## sprite may show through where both pictures cover it. The old picture is drawn in two parts.
func _check_blend(View: GDScript) -> void:
	# One row of pixels: only the old picture, both, only the new one (which starts one pixel later).
	var old := Image.create_empty(2, 1, false, Image.FORMAT_RGBA8)
	old.fill(Color.RED)
	var fresh := Image.create_empty(2, 1, false, Image.FORMAT_RGBA8)
	fresh.fill(Color.BLUE)
	var parts: Dictionary = View.split(old, fresh, Vector2i(1, 0))
	check(parts.under.get_pixel(0, 0).a == 0.0 and parts.under.get_pixel(1, 0) == Color.RED
		and parts.rest.get_pixel(0, 0) == Color.RED and parts.rest.get_pixel(1, 0).a == 0.0,
		"The old picture splits by what the new one covers")
	for mix: float in [0.25, 0.75]:
		var weights: Dictionary = View.weights(mix)
		var shown: Array = []
		for x in 3:
			var colour := Color.GREEN # what is behind
			for part: Array in [[parts.under, weights.under, 0], [parts.rest, weights.rest, 0], [fresh, weights.new, 1]]:
				var at: int = x - part[2]
				if at >= 0 and at < part[0].get_width():
					var pixel: Color = part[0].get_pixel(at, 0)
					pixel.a *= part[1]
					colour = colour.blend(pixel)
			shown.append(colour)
		check(shown[0].is_equal_approx(Color.GREEN.lerp(Color.RED, 1.0 - mix))
			and shown[1].is_equal_approx(Color.RED.lerp(Color.BLUE, mix))
			and shown[2].is_equal_approx(Color.GREEN.lerp(Color.BLUE, mix)), "Straight mix at %s: %s" % [mix, shown])


## What a picture needs, so that it can be asked for before it is shown.
func _check_needs() -> void:
	var Visuals: GDScript = load("res://story/story_visuals.gd")
	var visuals: RefCounted = Visuals.new()
	check(visuals.setup(ROOT), "The tables load")
	var rows: Array = load("res://config/button_table.gd").new().load_table(ROOT.path_join("config/visual.dat")).rows
	var row := -1
	for index in rows.size():
		if not str(rows[index][9]).is_empty():
			row = index
			break
	var Catalog: GDScript = load("res://installation/stand_catalog.gd")
	var catalog: Dictionary = Catalog.load_catalog(ROOT)
	var first: Dictionary = catalog.rows[Catalog.row_named(catalog, "AQUA_0101AW")]
	var second: Dictionary = catalog.rows[Catalog.row_named(catalog, "AQUA_0101EG")]
	var picture := {"background": {"row": row, "x": 0.0, "y": 0.0, "zoom": 100.0, "gray": false}, "fade": 0.0, "offsets": {},
		"layers": {900: {"kind": "spm", "name": "feelicon_？.spm", "page": 0, "x": 0.0, "y": 0.0, "alpha": 1.0,
			"scale_x": 1.0, "scale_y": 1.0, "angle": 0.0}},
		"stands": {107: {"place": 107, "file": second.file, "page": second.page, "x": 0.0, "y": 0.0, "scale_x": 1.0,
			"scale_y": 1.0}}}
	var keys: Array = visuals.needs(picture).map(func(need: Array) -> String: return need[0])
	var base := str(rows[row][8]).to_lower()
	check(keys.size() == 3 and keys[0].begins_with("view:%s+%s@" % [base, str(rows[row][9]).to_lower()])
		and keys[1] == "stand:%s#%d" % [second.file, second.page] and keys[2].begins_with("sheet:"),
		"A background with its overlay, a whole sprite and a mark: %s" % [keys])
	picture.background.gray = true
	picture.stands[107].previous = {"file": first.file, "page": first.page}
	picture.stands[107].mix = 0.5
	var changing: Array = visuals.needs(picture).map(func(need: Array) -> String: return need[0])
	check(changing.size() == 5 and changing[0].ends_with(":gray") and changing.has("stand:%s#%d" % [first.file, first.page])
		and changing.has("mix:%s#%d>%s#%d" % [first.file, first.page, second.file, second.page]),
		"A change of expression needs both pictures and their division: %s" % [changing])
	Visuals.release()
	check(not visuals.ready(picture), "Nothing is there yet")
	visuals.request(picture)
	var until := Time.get_ticks_msec() + 20000
	while not visuals.ready(picture) and Time.get_ticks_msec() < until:
		Visuals.cache().pump(1000000)
		OS.delay_msec(2)
	check(visuals.ready(picture), "Asked for, it all arrives")
	check(Visuals.cache().misses == 0 and Visuals.cache().bytes() > 1000000, "From the workers, not the main thread")
	_completed += 1


static func _at(place: int, zoom: float) -> Dictionary:
	return {"place": place, "scale_x": zoom, "scale_y": zoom}


func _check_expressions() -> void:
	var Importer: GDScript = load("res://installation/story_importer.gd")
	var catalog: Dictionary = load("res://installation/stand_catalog.gd").load_catalog(ROOT)
	var made: Dictionary = Importer.expressions("@v1「あ@t0244@hMARINE_A201IKい@t0300@hMARINE_A201IKう」", catalog)
	var row: int = load("res://installation/stand_catalog.gd").row_named(catalog, "MARINE_A201IK")
	check(made.ok and made.cues.size() == 2 and made.cues[0] == {"c": "expression", "at": 244, "row": row,
		"character": catalog.rows[row].character, "file": catalog.rows[row].file, "page": catalog.rows[row].page,
		"portrait": catalog.rows[row].portrait}
		and made.cues[1].at == 300, "Each @h takes the time of the @t before it: %s" % made)
	check(Importer.expressions("@hMARINE_A201IKあ", catalog).cues[0].at == 0, "Without @t it is at once")
	check(Importer.expressions("@t0100あ@hい", catalog).cues.is_empty(), "A bare @h names no sprite")
	check(not Importer.expressions("@hNOBODY_A999XX", catalog).ok, "An unknown name is not passed over")

	for scene: Array in [["aqu_01_02", 1], ["aqu_01_03", 3]]:
		var jp := _expression_lines("jp", scene[0])
		var en := _expression_lines("en", scene[0])
		check(jp.size() >= scene[1] and jp == en,
			"Both languages change the same faces on the same lines of %s: %d / %d" % [scene[0], jp.size(), en.size()])
	var Graph: GDScript = load("res://story/story_graph_data.gd")
	var built: Dictionary = Importer.build_scene(ROOT, "jp", "aqu_01_02")
	check(Graph.new().parse(JSON.stringify(built.manifest)).is_empty(), "The graph with expressions is accepted")

	# A line's second argument is a stand.dat row: the speaker's sprites take it as the line starts
	# (FUN_005b5a00), and the script's questions see it.
	var host: RefCounted = _context()
	var shown_row: int = load("res://installation/stand_catalog.gd").row_named(catalog, "MARINE_A101BS")
	var said_row: int = load("res://installation/stand_catalog.gd").row_named(catalog, "MARINE_A301EG")
	var other_row: int = load("res://installation/stand_catalog.gd").row_named(catalog, "HUBUKI_A101OT")
	host.apply(load("res://installation/story_import_context.gd").STAND_SHOW, [81, shown_row, 0, 12, 0, 0])
	host.apply(load("res://installation/story_import_context.gd").STAND_SHOW, [103, other_row, 0, 12, 0, 0])
	host.apply(0x7F, [3, said_row, "name", "text"])
	check(host.query(0x151, [81]) == said_row and host.query(0x151, [103]) == other_row,
		"A line changes its speaker's sprite: %s %s" % [host.query(0x151, [81]), host.query(0x151, [103])])
	var talking: Dictionary = {}
	for node: Dictionary in built.manifest.nodes:
		if node.get("id", "") == "aqu_01_02:0141":
			talking = node
	var rows: Array = talking.get("cues", []).filter(func(item: Dictionary) -> bool: return item.c == "expression") \
		.map(func(item: Dictionary) -> Array: return [item.at, item.row])
	check(rows == [[0, said_row]], "Line 141 takes its pose with the line: %s" % [rows])

	var Stage: GDScript = load("res://story/story_stage.gd")
	var change := {"c": "expression", "at": 100, "row": 9, "character": 0, "file": "f9.spm", "page": 9}
	var stage: RefCounted = Stage.new()
	stage.play([_show(103, 1, 0), _show(104, 2, 0, {"character": 5}), _moveto(103, 40, 0, 0)])
	stage.play([change])
	check(not stage.busy() and stage.animating() and stage.state().stands[103].row == 1, "It waits its time, holding nothing back")
	stage.advance(59.0)
	check(stage.state().stands[103].row == 1, "Not yet at 0.98 s")
	stage.advance(1.0)
	var shown: Dictionary = stage.picture().stands[103]
	check(shown.row == 9 and shown.x == 40 and shown.previous.page == 1 and stage.state().stands[104].row == 2,
		"At 1 s the character's sprite crossfades where it stands, others stay: %s" % shown)
	stage.advance(12.0)
	check(not stage.animating() and not stage.picture().stands[103].has("previous"), "In 12 frames")
	for finish: String in ["complete", "next beat"]:
		var other: RefCounted = Stage.new()
		other.play([_show(103, 1, 0)])
		other.play([change])
		if finish == "complete":
			other.complete()
		else:
			other.play([])
		check(other.state().stands[103].row == 9, "Going on before the time still changes the face (%s)" % finish)
	_completed += 1


## id -> [[at, row], ...] for every line of a scene that changes an expression.
func _expression_lines(language: String, scene: String) -> Dictionary:
	var found := {}
	var built: Dictionary = load("res://installation/story_importer.gd").build_scene(ROOT, language, scene)
	for node: Dictionary in built.manifest.nodes:
		var changes: Array = node.get("after", []).filter(func(item: Dictionary) -> bool: return item.c == "expression")
		if not changes.is_empty():
			found[node.id] = changes.map(func(item: Dictionary) -> Array: return [item.at, item.row])
	return found


func _check_icons() -> void:
	# The icon functions keep their file name in a local string variable (function 47: the notes).
	var built: Dictionary = load("res://installation/story_importer.gd").build_scene(ROOT, "jp", "aqu_01_02")
	# The camera pans 150 px in line 108: the sparkle of line 113 is on screen at 1180 in the
	# recording, 150 further than the 1030 the sprite's place alone gives.
	for item: Dictionary in built.manifest.nodes:
		if item.get("id") == "aqu_01_02:0113":
			var mark: Array = (item.cues + item.after).filter(func(cue: Dictionary) -> bool: return cue.c == "icon")
			var stage: RefCounted = load("res://story/story_stage.gd").new()
			for prior: Dictionary in built.manifest.nodes:
				stage.play(prior.get("cues", []))
				stage.advance(240.0)
				stage.play(prior.get("after", []))
				stage.advance(240.0)
				if prior.get("id") == item.id:
					break
			var picture: Dictionary = stage.picture()
			check(mark.size() == 1 and picture.layers.has(mark[0].id) \
				and is_equal_approx(picture.layers[mark[0].id].x - picture.background.x, 1180.0),
				"A mark follows its sprite after a pan: %s" % [mark])
	var node := {}
	for item: Dictionary in built.manifest.nodes:
		if item.get("id", "") == "aqu_01_02:0141":
			node = item
	var icons: Array = node.get("after", []).filter(func(item: Dictionary) -> bool: return item.c == "icon")
	check(icons.size() == 2 and icons[0].name == "feelicon_音符.spm" and icons[0].page == 0 and icons[1].page == 1,
		"Two notes with their file: %s blocked %s" % [icons, node.get("blocked", [])])
	var left: Array = built.manifest.nodes.filter(func(item: Dictionary) -> bool:
		return item.type == "line" and not item.blocked.is_empty()).map(
		func(item: Dictionary) -> Array: return [item.id, item.blocked])
	check(left.is_empty(), "Nothing blocks aqu_01_02: %s" % [left.slice(0, 5)])

	# A change of face is not a motion the script waits for: in the recording the mark that follows
	# one starts at once.
	var faces: RefCounted = load("res://story/story_stage.gd").new()
	faces.play([_show(81, 1, 0)])
	faces.play([{"c": "expression", "at": 0, "row": 2, "character": 0, "file": "f2.spm", "page": 2},
		{"c": "stand_wait", "place": -1, "finish": false},
		{"c": "icon", "id": 5, "name": "a.spm", "page": 0, "x": 0, "y": 0}])
	check(faces.picture().layers.has(5) and not faces.busy() and faces.animating()
		and faces.picture().stands[81].has("previous"), "The face still crossfades while the script goes on")

	# What the game plays is the graph read back from JSON: it must be the graph that was built.
	var Graph: GDScript = load("res://story/story_graph_data.gd")
	var read: RefCounted = Graph.new()
	check(read.parse(JSON.stringify(built.manifest)).is_empty(), "The graph is accepted")
	var changed: Array = []
	for index in built.manifest.nodes.size():
		for list: String in ["cues", "after"]:
			var made: Array = built.manifest.nodes[index].get(list, [])
			var back: Array = read.manifest.nodes[index].get(list, [])
			for item in made.size():
				if JSON.stringify(made[item], "", true).replace(".0,", ",").replace(".0}", "}") \
						!= JSON.stringify(back[item], "", true).replace(".0,", ",").replace(".0}", "}"):
					changed.append([built.manifest.nodes[index].get("id"), made[item], back[item]])
	check(changed.is_empty(), "Reading the graph back changes nothing: %s" % [changed.slice(0, 2)])

	# A finite motion is over once a line has been read, so the script may ask where a sprite is.
	var host: RefCounted = _context()
	var Context: GDScript = load("res://installation/story_import_context.gd")
	host.apply(Context.STAND_SHOW, [81, 1251, 1, 60, 1, 0, 100, 100, 100])
	check(host.query(0x155, [81]) is Dictionary, "While it slides in its place is a symbol for the stage")
	host.apply(0x7F, [0, -1, "", ""])
	check(host.query(0x155, [81]) != null, "After a line it has arrived")

	var Commands: GDScript = load("res://installation/story_commands.gd")
	var there := {"camera": "x", "offset": 12}
	check(Commands.cue(0x175, [500, "FeelIcon_A.spm", 1, there, 40, 1]) == {"c": "icon", "id": 500,
		"name": "feelicon_a.spm", "page": 1, "x": there, "y": 40}, "An icon may follow the camera")
	check(Commands.cue(0x182, [500, 100, there, 40, 1, 0]).x == there, "So may a move")
	check(Commands.cue(0x1B5, [5, 1]) == {"c": "sync", "id": 5, "of": "scale"}
		and Commands.cue(0x1B6, [5, 1]).of == "rotate" and Commands.cue(0x1C0, [5, 1]).of == "alpha", "Waits for one property")
	check(Commands.cue(0x1B5, [5, 0]) == null, "A wait which holds the script is not known yet")
	check(Commands.cue(0x18B, [5, 100, -10, 10, 0]) == {"c": "sway", "id": 5, "frames": 60, "from_deg": -10,
		"to_deg": 10, "queue": false, "wait": false}, "A layer sways like a sprite")
	check(Commands.cue(0x184, [5, 100, 0, 60, 1, 0]) == {"c": "drift", "id": 5, "frames": 60, "x": 0, "y": 60,
		"queue": true, "wait": false}, "A drift in hundredths of a pixel per frame")
	var polar: Dictionary = Commands.cue(0x185, [5, 0, 70, 135, 1, 0])
	check(polar.x == -49 and polar.y == 49, "Or by angle: %s" % polar)

	var Stage: GDScript = load("res://story/story_stage.gd")
	var stage: RefCounted = Stage.new()
	stage.play([{"c": "background", "gray": false, "row": 688, "x": 30, "y": 0, "zoom": 100},
		{"c": "icon", "id": 5, "name": "a.spm", "page": 0, "x": {"camera": "x", "offset": 12}, "y": 40},
		{"c": "scale", "id": 5, "frames": 10, "x": 200, "y": 200, "queue": false, "wait": false},
		{"c": "alpha", "id": 5, "frames": 40, "to": 100, "queue": false, "wait": false},
		{"c": "sync", "id": 5, "of": "scale"},
		{"c": "drift", "id": 5, "frames": 0, "x": 0, "y": 200, "queue": true, "wait": false},
		{"c": "sway", "id": 5, "frames": 40, "from_deg": -10, "to_deg": 10, "queue": false, "wait": false}])
	check(stage.state().layers[5].x == 42.0, "The icon stands in the camera's world: %s" % stage.state().layers[5].x)
	stage.advance(10.0)
	check(is_equal_approx(stage.picture().layers[5].y, 40.0), "The drift waits for the scale")
	stage.advance(10.0)
	check(is_equal_approx(stage.picture().layers[5].y, 60.0) and stage.pulsing(),
		"Then drifts while the alpha still runs: %s" % stage.picture().layers[5].y)
	check(is_equal_approx(stage.picture().layers[5].angle, 10.0 * sin(TAU * 20.0 / 40.0))
		and stage.state().layers[5].y == 40.0, "And sways; neither is part of what a save keeps")
	_completed += 1


## A mark's .spm lists frames and how many engine frames each lasts; recorded at 60 updates a second,
## the light bulb is on for 5, off for 5, and so on.
func _check_icon_frames() -> void:
	var Pages: GDScript = load("res://presentation/sprite_pages.gd")
	var blink := [5.0, 5.0, 200.0]
	var shown := {0.0: 0, 4.9: 0, 5.0: 1, 9.9: 1, 10.0: 2, 209.9: 2, 210.0: 0}
	for age: float in shown:
		check(Pages.frame_at(blink, age) == shown[age], "Frame at %s: %d" % [age, Pages.frame_at(blink, age)])
	check(Pages.frame_at(blink, -1.0) == 2, "Without a clock the long frame is shown")

	var stage: RefCounted = load("res://story/story_stage.gd").new()
	stage.play([{"c": "icon", "id": 500, "name": "feelicon_x.spm", "page": 0, "x": 0, "y": 0}])
	stage.advance(7.0)
	check(is_equal_approx(stage.picture().layers[500].age, 7.0) and stage.pulsing(), "A mark counts its frames")
	check(not stage.state().layers[500].has("age"), "The clock is not part of what is saved")
	stage.play([{"c": "remove", "id": 500}])
	stage.advance(1.0)
	check(not stage.pulsing(), "A removed mark stops counting")
	_completed += 1


func _check_pan_notes() -> void:
	for language: String in ["jp", "en"]:
		var built: Dictionary = load("res://installation/story_importer.gd").build_scene(ROOT, language, "aqu_01_10")
		check(built.ok, "Dinner scene imports in " + language)
		if not built.ok:
			continue
		var stage: RefCounted = load("res://story/story_stage.gd").new()
		var found := false
		for node: Dictionary in built.manifest.nodes:
			stage.play(node.get("cues", []))
			stage.finish_blocking()
			stage.play(node.get("after", []))
			if node.get("voice") == "00323":
				found = true
				stage.advance(24.0)
				break
			stage.finish_blocking()
			stage.advance(180.0)
		check(found, "The dinner line runs in " + language)
		var picture: Dictionary = stage.picture()
		check(picture.background != null and picture.stands.get(81, {}).get("x") == 2460.0 and picture.background.x == -250.0,
			"The +120 stand move and -250 camera pan have independent destinations")
		check(is_equal_approx(picture.layers.get(500, {}).get("x", 0.0), 1390.0)
			and is_equal_approx(picture.layers.get(501, {}).get("x", 0.0), 824.0),
			"Both authored notes remain anchored around the corrected stand")
	_completed += 1
