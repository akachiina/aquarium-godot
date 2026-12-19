extends SceneTree
## Global progress: the flag store, read text shared between languages, safe writes, the developer overlay and what
## the installed scripts write to it. Needs the isolated profile (XDG_DATA_HOME) for the installed checks only.

const Progress := preload("res://story/story_progress.gd")
const Library := preload("res://story/story_library.gd")
const Commands := preload("res://installation/story_commands.gd")
const DIRECTORY := "user://progress-test"

var _failures := 0


func _initialize() -> void:
	_clean()
	_check_flags()
	_check_read_text()
	_check_persistence()
	_check_damaged_files()
	_check_developer()
	_check_commands()
	_check_installed()
	_clean()
	if _failures == 0:
		print("Story progress checks passed")
	quit(0 if _failures == 0 else 1)


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _check_flags() -> void:
	var progress := Progress.new()
	check(not progress.cg_unlocked(3) and not progress.event_seen(0) and progress.system_flag(13) == 0, "A new store is empty")
	check(progress.apply({"kind": "system", "index": 13, "value": 1}) and progress.system_flag(13) == 1, "The clear flag is set")
	check(not progress.apply({"kind": "system", "index": 13, "value": 1}), "Writing the same value changes nothing")
	check(not progress.apply({"kind": "system", "index": 3, "value": 1}) and progress.system_flag(3) == 0,
		"System flags 0 to 5 are CONFIG's, not progress")
	check(not progress.apply({"kind": "system", "index": 1000, "value": 1}), "A system flag past its array is ignored")
	check(progress.apply({"kind": "cg", "index": 805, "value": 1}) and not progress.apply({"kind": "cg", "index": 806, "value": 1}),
		"CG flags stop at 806")
	check(progress.apply({"kind": "bgm", "index": 17, "value": 1}) and not progress.apply({"kind": "bgm", "index": 18, "value": 1}),
		"BGM flags stop at 18")
	check(progress.apply({"kind": "event", "index": 45, "value": 1}) and not progress.apply({"kind": "event", "index": 46, "value": 1}),
		"Event flags stop at 46")
	check(progress.apply({"kind": "bgm", "index": 15, "value": 1}) and progress.apply({"kind": "bgm", "index": 15, "value": 0}) \
		and not progress.bgm_unlocked(15), "A flag written back to 0 is locked again, as the original does")
	check(progress.apply({"kind": "trophy", "index": 10, "value": 1}) and progress.trophy_unlocked(10), "A trophy is recorded")
	check(not progress.apply({"kind": "nothing", "index": 0, "value": 1}), "An unknown kind is ignored")


func _check_read_text() -> void:
	var progress := Progress.new()
	progress.mark_read("aqu_01_01:0042", "jp")
	check(progress.is_read("aqu_01_01:0042", "en") and progress.is_read("aqu_01_01:0042", "jp"), "Read text is shared by the languages")
	check(not progress.is_read("aqu_01_01:0043", "en"), "Only the line read is read")
	check(not progress.is_read("title", "en") and not progress.is_read("", "en"), "What is not a line is never read")
	# aqu_02_11: the English script has one more line, at ordinal 111
	check(Progress.shared_ordinal("aqu_02_11", "en", 110) == 110 and Progress.shared_ordinal("aqu_02_11", "en", 111) == -1 \
		and Progress.shared_ordinal("aqu_02_11", "en", 112) == 111 and Progress.shared_ordinal("aqu_02_11", "en", 214) == 213,
		"English aqu_02_11 meets the Japanese ordinals")
	check(Progress.shared_ordinal("aqu_02_11", "jp", 150) == 150 and Progress.shared_ordinal("aqu_01_01", "en", 500) == 500,
		"Nothing else is shifted")
	progress.mark_read("aqu_02_11:0112", "en")
	check(progress.is_read("aqu_02_11:0111", "jp") and not progress.is_read("aqu_02_11:0112", "jp"),
		"An English line after the insertion is the Japanese line before it")
	progress.mark_read("aqu_02_11:0111", "en")
	check(progress.is_read("aqu_02_11:0111", "en") and not progress.is_read("aqu_02_11:0110", "jp"), "The English-only line is kept alone")
	check(progress.read_count("aqu_02_11") == 2 and progress.read_count("aqu_01_01") == 1, "Lines are counted by scene")


func _path(name: String) -> String:
	return DIRECTORY.path_join(name)


func _check_persistence() -> void:
	var path := _path("progress.json")
	var first := Progress.new(path)
	first.apply({"kind": "system", "index": 13, "value": 1})
	check(FileAccess.file_exists(path), "A flag is written at once")
	first.mark_read("aqu_01_02:0007", "en")
	check(first.dirty(), "Read text waits for a flush")
	check(first.flush() and not first.dirty(), "The flush writes it")
	var second := Progress.new(path)
	check(second.system_flag(13) == 1 and second.is_read("aqu_01_02:0007", "jp"), "Progress survives a new run")
	check(not FileAccess.file_exists(path + ".%d.partial" % OS.get_process_id()), "No temporary file is left behind")
	# an interrupted write (a stray partial file) never replaces the progress
	var stray := FileAccess.open(path + ".1.partial", FileAccess.WRITE)
	stray.store_string("{broken")
	stray.close()
	check(Progress.new(path).system_flag(13) == 1, "A partial file next to it is ignored")


func _check_damaged_files() -> void:
	var path := _path("damaged.json")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("not json")
	file.close()
	var damaged := Progress.new(path)
	check(damaged.system_flag(13) == 0 and not FileAccess.file_exists(path), "A file that cannot be read is set aside, not overwritten")
	var asides := Array(DirAccess.get_files_at(DIRECTORY)).filter(func(name: String) -> bool: return name.begins_with("damaged.json.unreadable"))
	check(asides.size() == 1, "The unreadable file is kept")
	var future := _path("future.json")
	file = FileAccess.open(future, FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": Progress.VERSION + 1, "cg": [1, 2]}))
	file.close()
	var newer := Progress.new(future)
	newer.apply({"kind": "cg", "index": 5, "value": 1})
	newer.flush()
	check(JSON.parse_string(FileAccess.get_file_as_string(future)).version == Progress.VERSION + 1, "A newer file is never overwritten")
	var odd := _path("odd.json")
	file = FileAccess.open(odd, FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "cg": [1, "x", -5, 9999], "system": {"13": 1, "zzz": 1}, "read": {"a": [1, "x"], "b": 3}}))
	file.close()
	var odd_store := Progress.new(odd)
	check(odd_store.system_flag(13) == 1 and odd_store.read_count("a") == 1, "Wrong entries are skipped, the rest is read")
	var partial := _path("partial.json")
	var partial_source := JSON.stringify({"version": Progress.VERSION, "system": [], "cg": [7]})
	file = FileAccess.open(partial, FileAccess.WRITE)
	file.store_string(partial_source)
	file.close()
	var partial_store := Progress.new(partial)
	check(partial_store.cg_unlocked(7), "Valid flags can still be read beside a malformed section")
	partial_store.apply({"kind": "bgm", "index": 1})
	check(not partial_store.flush() and FileAccess.get_file_as_string(partial) == partial_source,
		"Malformed structured data is not overwritten by another unlock")
	if OS.get_name() in ["Linux", "macOS", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]:
		var unreadable := _path("denied.json")
		var original := JSON.stringify({"version": Progress.VERSION, "cg": [8]})
		file = FileAccess.open(unreadable, FileAccess.WRITE)
		file.store_string(original)
		file.close()
		if FileAccess.set_unix_permissions(unreadable, 0) == OK:
			if FileAccess.open(unreadable, FileAccess.READ) == null:
				var denied := Progress.new(unreadable)
				denied.apply({"kind": "bgm", "index": 2})
				check(not denied.flush(), "Progress cannot be saved over an unreadable file")
			FileAccess.set_unix_permissions(unreadable, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
			check(FileAccess.get_file_as_string(unreadable) == original, "A file that cannot be opened remains in place")


func _check_developer() -> void:
	var path := _path("real.json")
	var real := Progress.new(path)
	real.apply({"kind": "cg", "index": 4, "value": 1})
	var before := FileAccess.get_file_as_string(path)
	var dev := Progress.new(path, true)
	check(dev.cg_unlocked(700) and dev.bgm_unlocked(17) and dev.event_seen(45) and dev.system_flag(13) == 1,
		"The developer overlay unlocks everything")
	dev.apply({"kind": "cg", "index": 9, "value": 1})
	dev.mark_read("aqu_01_01:0001", "en")
	dev.flush()
	check(FileAccess.get_file_as_string(path) == before, "The developer overlay never touches the real file")
	check(not Progress.new(path).cg_unlocked(9) and not dev.persistent, "Nothing it did reaches the real progress")
	check(not Progress.new(path).cg_unlocked(700), "The real progress stays as it was")


func _check_commands() -> void:
	check(Commands.cue(0x68, [13, 1, 1]) == {"c": "progress", "kind": "system", "index": 13, "value": 1}, "SetSystemFlg becomes a progress cue")
	check(Commands.cue(0x6A, [7, 1, 0]).kind == "cg" and Commands.cue(0x6C, [14, 1, 1]).kind == "bgm" \
		and Commands.cue(0x70, [3, 1, 1]).kind == "event", "CG, BGM and event flags become progress cues")
	check(Commands.cue(0x24D, [4]) == {"c": "progress", "kind": "trophy", "index": 4, "value": 1}, "A trophy becomes a progress cue")
	check(Commands.cue(0x88, []) == {"c": "read_check", "on": true} and Commands.cue(0x89, []).on == false, "The read check switches")
	check(Commands.cue(0x68, [13, {"camera": "x"}, 1]) == null, "A flag with a value that is not known stops the story")


func _check_installed() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(installed checks skipped: no installed game)")
		return
	# the clear flag and the event flags are in the scripts that write them
	var ending := Library.scene("en", "aqu_03_13")
	check(ending.ok and _has_cue(ending, "progress", func(cue: Dictionary) -> bool: return cue.kind == "system" and cue.index == 13 and cue.value == 1),
		"aqu_03_13 sets the clear flag")
	var opening := Library.scene("en", "aqu_01_01")
	check(opening.ok and _has_cue(opening, "progress", func(cue: Dictionary) -> bool: return cue.kind == "event" and cue.value == 1),
		"A scene marks its event as seen at its end")
	# English and Japanese line ids meet, but for aqu_02_11
	for scene: String in ["aqu_01_01", "aqu_01_05", "aqu_02_01", "aqu_03_13", "aqu_02_11"]:
		var jp := _ids(Library.scene("jp", scene))
		var en := _ids(Library.scene("en", scene))
		if jp.is_empty() or en.is_empty():
			check(false, "%s has no lines" % scene)
			continue
		var shared := {}
		var only := 0
		for id: String in en:
			var parts := Progress.split(id)
			var ordinal := Progress.shared_ordinal(scene, "en", parts[1])
			if ordinal < 0:
				only += 1
			else:
				shared["%s:%04d" % [scene, ordinal]] = true
		var missing := jp.filter(func(id: String) -> bool: return not shared.has(id))
		var extra: int = Progress.READ_ALIGN.get(scene, {}).get("en", []).size()
		check(only == extra and missing.is_empty() and shared.size() == jp.size(),
			"%s: English lines meet the Japanese ones (%d English-only, %d unmatched)" % [scene, only, missing.size()])


static func _ids(scene: Dictionary) -> Array:
	var ids: Array = []
	for node: Dictionary in scene.get("nodes", []):
		if node.get("type") == "line":
			ids.append(node.id)
	return ids


static func _has_cue(scene: Dictionary, kind: String, test: Callable) -> bool:
	for node: Dictionary in scene.nodes:
		for cue: Dictionary in node.get("cues", []) + node.get("after", []):
			if cue.c == kind and test.call(cue):
				return true
	return false


func _clean() -> void:
	var directory := DirAccess.open(DIRECTORY)
	if directory != null:
		for name: String in directory.get_files():
			directory.remove(name)
	DirAccess.remove_absolute(DIRECTORY)
