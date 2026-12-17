extends SceneTree
## The BONUS catalogue: the tables it reads, the divergences between the Japanese and English data, and what the
## story can and cannot unlock of it. Needs the isolated profile (XDG_DATA_HOME) with the game installed.

const Catalog := preload("res://extra/extra_catalog.gd")
const Library := preload("res://story/story_library.gd")
const Commands := preload("res://installation/story_commands.gd")
const Progress := preload("res://story/story_progress.gd")

var _failures := 0


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	_check_unlock_calls()
	for language: String in ["en", "jp"]:
		var catalog: RefCounted = Catalog.open("user://game", language)
		check(catalog != null, "%s: the catalogue opens" % language)
		if catalog == null:
			continue
		_check_shape(catalog, language)
		_check_reach(catalog, language)
	_check_divergences()
	_check_progress()
	if _failures == 0:
		print("Extra catalogue checks passed")
	quit(0 if _failures == 0 else 1)


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _check_unlock_calls() -> void:
	check(Commands.implicit_unlock(0x98, [87, 0, 100, 100, 100]) == {"c": "progress", "kind": "cg", "index": 87, "value": 1},
		"SetVisual unlocks the CG of its row")
	check(Commands.implicit_unlock(0x20B, [3]) == {"c": "progress", "kind": "bgm", "index": 3, "value": 1}
		and Commands.implicit_unlock(0x20C, [4, 0, 0, 0, 0, 0, 0]).kind == "bgm"
		and Commands.implicit_unlock(0x20F, [5, 0]).index == 5, "The BGM handlers unlock the track")
	check(Commands.implicit_unlock(0x98, [-1, 0, 100, 100, 100]).is_empty() and Commands.implicit_unlock(0x98, [1]).is_empty()
		and Commands.implicit_unlock(0x5, [1, 0]).is_empty(), "Nothing else, and no row out of range, unlocks")


func _check_shape(catalog: RefCounted, language: String) -> void:
	var entries := 0
	var no_thumbnail := 0
	var no_image := 0
	for group: Dictionary in catalog.groups:
		for entry: Dictionary in group.entries:
			entries += 1
			no_image += int(not entry.image)
			no_thumbnail += int(entry.thumbnail.is_empty())
			check(entry.image or entry.thumbnail.is_empty(), "%s: a CG with no picture has no thumbnail (%d)" % [language, entry.flag])
	check(catalog.groups.size() == 28 and entries == 336, "%s: 28 groups and 336 CGs (%d, %d)" % [language, catalog.groups.size(), entries])
	check(no_image == 29 and no_thumbnail == 29, "%s: 29 gallery CGs have no picture in the original's data (%d, %d)" % [language, no_image, no_thumbnail])
	check(catalog.tracks.size() == 16 and catalog.tracks.all(func(t: Dictionary) -> bool: return t.title != "" and t.bgm < 16),
		"%s: 16 titled tracks, none of the title, ending-loop-less or unused rows" % language)
	check(catalog.events.size() == 46 and catalog.events.all(func(e: Dictionary) -> bool: return e.type == 0),
		"%s: 46 events, all of the common type (the route types are leftovers)" % language)


## What the story's graphs can unlock, over every event script and every branch: the gallery CGs, the tracks and
## the events nothing in the story ever opens.
func _check_reach(catalog: RefCounted, language: String) -> void:
	var rows := {}
	var tracks := {}
	var seen := {}
	for event: Dictionary in catalog.events:
		if event.script.is_empty():
			continue
		var scene: Dictionary = Library.read(language, event.script)
		check(scene.get("ok", false), "%s: %s reads" % [language, event.script])
		for node: Dictionary in scene.get("nodes", []):
			check(node.type != "gap" and node.blocked.is_empty(), "%s: %s has no stop" % [language, event.script])
			for cue: Dictionary in node.get("cues", []) + node.get("after", []):
				if cue.c == "progress" and cue.value == 1:
					({"cg": rows, "bgm": tracks, "event": seen}.get(cue.kind, {}))[int(cue.index)] = true
	var never: Array = []
	var never_shown := 0
	for group: Dictionary in catalog.groups:
		for entry: Dictionary in group.entries:
			if not rows.has(entry.flag):
				never.append(entry.flag)
				never_shown += int(entry.image)
	check(never.size() == 83 and never_shown == 54,
		"%s: 83 gallery CGs are never unlocked by the story, 54 of them with a picture (%d, %d)" % [language, never.size(), never_shown])
	check(catalog.tracks.all(func(t: Dictionary) -> bool: return tracks.has(t.bgm)), "%s: every listed track can be unlocked" % language)
	var unseen: Array = range(46).filter(func(i: int) -> bool: return not seen.has(i))
	check(unseen == [27, 36, 38, 43], "%s: events nothing marks as seen: %s" % [language, unseen])


## EN and JP name the same 46 events; where they differ it is data, not a missing event.
func _check_divergences() -> void:
	var en: RefCounted = Catalog.open("user://game", "en")
	var jp: RefCounted = Catalog.open("user://game", "jp")
	var odd := func(catalog: RefCounted) -> Dictionary:
		var found := {}
		for event: Dictionary in catalog.events:
			if event.status != Catalog.Resolution.OK:
				found[event.index] = [event.status, event.script]
		return found
	check(odd.call(jp) == {28: [Catalog.Resolution.CASE, "aqu_02_14b"], 36: [Catalog.Resolution.MISSING, ""]},
		"JP: only a difference of case (aqu_02_14B) and the absent aqu_03_07: %s" % [odd.call(jp)])
	check(odd.call(en) == {28: [Catalog.Resolution.CASE, "aqu_02_14b"], 36: [Catalog.Resolution.MISSING, ""],
		43: [Catalog.Resolution.SUBSTITUTED, "mar_01_01"], 44: [Catalog.Resolution.SUBSTITUTED, "hub_01_01"]},
		"EN: the same, and aqu_04_01/02 stand for mar_01_01/hub_01_01 (the Japanese names): %s" % [odd.call(en)])
	check(en.events[43].named == "aqu_04_01" and jp.events[43].named == "mar_01_01", "The names each table gave are kept")
	var untitled: Array = en.events.filter(func(e: Dictionary) -> bool: return e.title.is_empty()).map(func(e: Dictionary) -> int: return e.index)
	check(untitled == [36, 41], "Only aqu_03_07 and aqu_03_12 are untitled: %s" % [untitled])


func _check_progress() -> void:
	var catalog: RefCounted = Catalog.open("user://game", "en")
	var progress := Progress.new()
	check(not catalog.group_open(progress, 0) and catalog.completion(progress).cg[0] == 0, "A new player has nothing open")
	progress.apply({"kind": "cg", "index": 87, "value": 1})
	progress.apply({"kind": "bgm", "index": 14, "value": 1})
	progress.apply({"kind": "event", "index": 0, "value": 1})
	check(catalog.group_open(progress, 0) and catalog.open_entries(progress, 0).size() == 1
		and not catalog.group_open(progress, 1), "A group opens with one of its CGs and shows only the open ones")
	check(catalog.track_open(progress, 0) and not catalog.track_open(progress, 1), "The first track on screen is the opening (bgm 14)")
	check(catalog.event_open(progress, 0) and not catalog.event_open(progress, 1), "An event opens when it was seen")
	var done: Dictionary = catalog.completion(progress)
	check(done.music == [1, 16] and done.event == [1, 45] and done.cg[0] == 1, "Completion counts what can be shown: %s" % [done])
