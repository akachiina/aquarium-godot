extends RefCounted
## What the player has unlocked or read, kept apart from the save slots (the original keeps it in Save\Config.dat
## and Save\Script.dat, never inside a slot). Loading a save, going back to the title or replaying a scene never
## takes anything away from it, and no save depends on it.
##
## The original's arrays, with the sizes it writes (Config.dat, FUN_005f9690): 1000 system flags, 806 CG flags,
## 18 BGM flags, 46 event flags (one per event.dat row). Each native only writes an index inside its array.
## System flags 0 to 5 are CONFIG's own preferences (exit message, the two jump stops, autosave at an event
## start; watchsystemflg.dat names them), so the port keeps them in its settings, not here. Flag 13 is the
## clear flag, 17 the number of clears. Trophies (native 0x24D) go to a platform interface in the original;
## the port only records the index.
##
## Read text is one flag per line, which the original keys by script name and line index and so shares between
## languages. The port keys it by beat id (scene:NNNN), which is the same in both languages except where the
## English script has a line the Japanese one does not (READ_ALIGN).
##
## Developer unlock (unlock_all) is a separate, memory-only store: it answers "unlocked" for CG, BGM, events
## and the clear flag, never reads or writes the real file, and is only reachable with AQUARIUM_DEV_UNLOCK=1
## in a debug build (or by a test building it directly).

const VERSION := 1
const DEFAULT_PATH := "user://progress.json"
const SYSTEM_FLAGS := 1000
const CONFIG_FLAGS := 6 # system flags 0 to 5 belong to CONFIG
const CLEAR_FLAG := 13
const CG_FLAGS := 806
const BGM_FLAGS := 18
const EVENT_FLAGS := 46
const TROPHIES := 11
const FLUSH_AFTER_MSEC := 5000

## Lines only one language has, by scene and language: the ordinals of the beats the other language lacks.
## The later ordinals of that language shift down by one to meet the other language's. Checked against the
## installed graphs by tests/story_progress.gd.
const READ_ALIGN := {"aqu_02_11": {"en": [111]}}

var persistent := false
var developer := false
var _path := ""
var _locked := false # the file on disk must not be overwritten
var _dirty := false
var _last_flush := 0
var _system := {}
var _cg := {}
var _bgm := {}
var _events := {}
var _trophies := {}
var _read := {} # scene -> {ordinal: true}


## `path` empty keeps everything in memory (tests, the developer store). `unlock_all` is the developer overlay.
func _init(path := "", unlock_all := false) -> void:
	developer = unlock_all
	if path.is_empty() or unlock_all:
		return
	_path = path
	persistent = true
	_load()


## The store the game uses: the real file, or the memory-only developer store when asked for (debug builds only).
static func open(path := DEFAULT_PATH) -> RefCounted:
	if developer_requested():
		return new("", true)
	return new(path)


static func developer_requested() -> bool:
	return OS.is_debug_build() and OS.get_environment("AQUARIUM_DEV_UNLOCK") == "1"


# ---------------------------------------------------------------- flags

func system_flag(index: int) -> int:
	if developer and index == CLEAR_FLAG:
		return 1
	return int(_system.get(index, 0))


func cg_unlocked(index: int) -> bool:
	return developer or int(_cg.get(index, 0)) != 0


func bgm_unlocked(index: int) -> bool:
	return developer or int(_bgm.get(index, 0)) != 0


func event_seen(index: int) -> bool:
	return developer or int(_events.get(index, 0)) != 0


func trophy_unlocked(index: int) -> bool:
	return int(_trophies.get(index, 0)) != 0


## Applies the progress cue a script produced ({c: progress, kind, index, value}). Out of range does nothing,
## as in the original (each native checks the index against its array). True when something changed.
func apply(cue: Dictionary) -> bool:
	var index := int(cue.get("index", -1))
	var value := int(cue.get("value", 1))
	match str(cue.get("kind", "")):
		"system":
			return index >= CONFIG_FLAGS and index < SYSTEM_FLAGS and _put(_system, index, value)
		"cg":
			return index >= 0 and index < CG_FLAGS and _put(_cg, index, value)
		"bgm":
			return index >= 0 and index < BGM_FLAGS and _put(_bgm, index, value)
		"event":
			return index >= 0 and index < EVENT_FLAGS and _put(_events, index, value)
		"trophy":
			return index >= 0 and index < TROPHIES and _put(_trophies, index, value)
	return false


func _put(table: Dictionary, index: int, value: int) -> bool:
	if int(table.get(index, 0)) == value:
		return false
	if value == 0:
		table.erase(index)
	else:
		table[index] = value
	_changed(true)
	return true


# ---------------------------------------------------------------- read text

## "aqu_02_11", "en", 112 -> the ordinal the other language knows it by, or -1 for a line only `language` has.
static func shared_ordinal(scene: String, language: String, ordinal: int) -> int:
	var inserted: Array = READ_ALIGN.get(scene, {}).get(language, [])
	var shift := 0
	for at: int in inserted:
		if ordinal == at:
			return -1
		if ordinal > at:
			shift += 1
	return ordinal - shift


## Translate a saved beat without renumbering native IDs. An English-only continuation
## belongs to the preceding Japanese page. Choices and old, untagged saves keep their IDs.
static func localized_beat(beat: String, source: String, target: String) -> String:
	if source == target or source not in ["en", "jp"]:
		return beat
	var parts := split(beat)
	if parts.is_empty() or not READ_ALIGN.has(parts[0]):
		return beat
	var ordinal: int = parts[1]
	var shared := shared_ordinal(parts[0], source, ordinal)
	while shared < 0 and ordinal > 0:
		ordinal -= 1
		shared = shared_ordinal(parts[0], source, ordinal)
	if shared < 0:
		return beat
	for extra: int in READ_ALIGN[parts[0]].get(target, []):
		if extra <= shared:
			shared += 1
	return "%s:%04d" % [parts[0], shared]


## A line id ("aqu_01_01:0042") -> [scene, ordinal], or [] for anything that is not a line.
static func split(line_id: String) -> Array:
	var cut := line_id.rfind(":")
	if cut <= 0 or not line_id.substr(cut + 1).is_valid_int():
		return []
	return [line_id.substr(0, cut), line_id.substr(cut + 1).to_int()]


func is_read(line_id: String, language: String) -> bool:
	var parts := split(line_id)
	if parts.is_empty():
		return false
	var ordinal := shared_ordinal(parts[0], language, parts[1])
	# a line only one language has is kept under a negative key of its own: -(ordinal + 1), per language
	if ordinal < 0:
		ordinal = _only_key(parts[1], language)
	return (_read.get(parts[0], {}) as Dictionary).has(ordinal)


func mark_read(line_id: String, language: String) -> void:
	var parts := split(line_id)
	if parts.is_empty():
		return
	var ordinal := shared_ordinal(parts[0], language, parts[1])
	if ordinal < 0:
		ordinal = _only_key(parts[1], language)
	var scene: Dictionary = _read.get(parts[0], {})
	if scene.has(ordinal):
		return
	scene[ordinal] = true
	_read[parts[0]] = scene
	_changed(false)


static func _only_key(ordinal: int, language: String) -> int:
	return -(ordinal + 1) - (100000 if language == "en" else 0)


func read_count(scene: String) -> int:
	return (_read.get(scene, {}) as Dictionary).size()


# ---------------------------------------------------------------- persistence

func dirty() -> bool:
	return _dirty


## Writes the file when something changed (a temporary file renamed over it, so a crash leaves the old one).
## False when the write failed; true when there was nothing to write.
func flush() -> bool:
	if not _dirty or not persistent:
		return true
	if _locked:
		return false
	var directory := _path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(directory)
	var temporary := "%s.%d.partial" % [_path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_string(JSON.stringify(_model()))
	file.close()
	if not written or DirAccess.rename_absolute(temporary, _path) != OK:
		DirAccess.remove_absolute(temporary)
		return false
	_dirty = false
	_last_flush = Time.get_ticks_msec()
	return true


## Flags are written at once (the original saves Config.dat when they change); read marks, which change at
## every line, wait for a few seconds or for the caller's flush().
func _changed(at_once: bool) -> void:
	_dirty = true
	if persistent and (at_once or Time.get_ticks_msec() - _last_flush >= FLUSH_AFTER_MSEC):
		flush()


func _model() -> Dictionary:
	var read := {}
	for scene: String in _read:
		var ordinals: Array = (_read[scene] as Dictionary).keys()
		ordinals.sort()
		read[scene] = ordinals
	return {
		"version": VERSION, "system": _text_keys(_system), "cg": _sorted(_cg), "bgm": _sorted(_bgm),
		"events": _sorted(_events), "trophies": _sorted(_trophies), "read": read,
	}


static func _sorted(table: Dictionary) -> Array:
	var keys: Array = table.keys()
	keys.sort()
	return keys


static func _text_keys(table: Dictionary) -> Dictionary:
	var out := {}
	for key: int in table:
		out[str(key)] = table[key]
	return out


func _load() -> void:
	if not FileAccess.file_exists(_path):
		return
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		_locked = true
		push_warning("Progress could not be opened; the existing file is kept unchanged")
		return
	var text := file.get_as_text()
	file.close()
	var model: Variant = JSON.parse_string(text)
	if not model is Dictionary or not _whole_number(model.get("version")):
		_set_aside("unreadable")
		return
	if int(model.version) > VERSION:
		_locked = true # written by a newer build: never write it back
		push_warning("%s is from a newer version (%d): progress is not saved" % [_path, int(model.version)])
		return
	var system: Variant = model.get("system", {})
	if system is Dictionary:
		for key: Variant in system:
			if str(key).is_valid_int() and _whole_number(system[key]):
				_system[str(key).to_int()] = int(system[key])
	else:
		_locked = true
	_take(_cg, model.get("cg"))
	_take(_bgm, model.get("bgm"))
	_take(_events, model.get("events"))
	_take(_trophies, model.get("trophies"))
	var read: Variant = model.get("read", {})
	if read is Dictionary:
		for scene: Variant in read:
			if read[scene] is Array:
				var ordinals := {}
				for ordinal: Variant in read[scene]:
					if _whole_number(ordinal):
						ordinals[int(ordinal)] = true
				_read[str(scene)] = ordinals
	else:
		_locked = true
	if _locked:
		push_warning("Progress has a damaged section; the existing file is kept unchanged")


func _take(table: Dictionary, values: Variant) -> void:
	if values is Array:
		for value: Variant in values:
			if _whole_number(value):
				table[int(value)] = 1
	elif values != null:
		_locked = true


static func _whole_number(value: Variant) -> bool:
	return (value is int) or (value is float and value == floorf(value))


## A file that cannot be read is kept under another name instead of being overwritten, and the store starts empty.
func _set_aside(reason: String) -> void:
	var aside := "%s.%s-%d-%d" % [_path, reason, Time.get_unix_time_from_system() * 1000, OS.get_process_id()]
	if FileAccess.file_exists(aside) or DirAccess.rename_absolute(_path, aside) != OK:
		_locked = true
		push_warning("Progress file %s; could not move it aside, leaving it unchanged" % reason)
	else:
		push_warning("Progress file %s; kept as %s" % [reason, aside.get_file()])
