extends RefCounted
## What SAVE/LOAD shows of a save (its line, speaker and screen), kept in a file beside the saves so
## that listing them does not replay the story. Derived data: a missing or damaged file only means the
## cards are worked out again, once, on a worker. The saves themselves are never touched.

const Runner := preload("res://story/story_runner.gd")
const Library := preload("res://story/story_library.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const GraphData := preload("res://story/story_graph_data.gd")
const VERSION := 1

var _path: String
var _cards := {} # key -> {stamp, card}
var _stamps := {} # "language/scene" -> what the story data was, until forget()
var _queue := {} # key -> [snapshot, language, speculative], waiting for the worker
var _failed := {} # keys that did not resolve, not to be asked again until forget()
var _task := -1
var _working := "" # the key the worker has
var _priority := "" # an explicitly selected slot may cut ahead of thumbnail work
var _pumped_frame := -1
var _result := {}
var _unsaved := false


func _init(directory: String) -> void:
	_path = directory.path_join("cards.dat")
	var file := FileAccess.open(_path, FileAccess.READ)
	if file == null:
		return
	# The first line is the digest of the rest: a damaged file is noticed before it is decoded.
	var digest := file.get_line()
	var bytes := file.get_buffer(file.get_length() - file.get_position())
	if bytes.is_empty() or _digest(bytes) != digest:
		return
	var stored: Variant = bytes_to_var(bytes)
	if stored is Dictionary and stored.get("version") == VERSION and stored.get("cards") is Dictionary:
		_cards = stored.cards


## {id, text, speaker, character, stage, language}, or {} when there is none to trust.
func get_card(snapshot: Dictionary, language: String, key := "") -> Dictionary:
	var entry: Variant = _cards.get(_key(snapshot, language) if key.is_empty() else key)
	if not entry is Dictionary or entry.get("stamp") != _stamp(snapshot, language) or entry.stamp.is_empty():
		return {}
	return entry.card


## Only the graph actually used for restore can certify a tagged save.
func knows(snapshot: Dictionary) -> bool:
	return not get_card(snapshot, Runner.language_of(snapshot, "en")).is_empty()


## A failure belongs to the requested graph, not every locale of the save.
func failed(snapshot: Dictionary, language := "en") -> bool:
	return not _failed.is_empty() and _failed.has(_key(snapshot, Runner.language_of(snapshot, language)))


## Retry explicitly selected saves. A failed preview is not permanent evidence
## that the scripts or their derived cache are still unavailable.
func prioritize(snapshot: Dictionary, language: String, key: String) -> void:
	_failed.erase(key)
	request(snapshot, language, key)
	if _queue.has(key):
		_priority = key


func pending(key: String) -> bool:
	return _working == key or _queue.has(key)


func put(snapshot: Dictionary, card: Dictionary) -> void:
	if not card.is_empty():
		_failed.erase(_key(snapshot, str(card.language)))
	_store_card(snapshot, card)
	_flush()


## Asks for a card to be worked out. False when it is known that there is none.
func request(snapshot: Dictionary, language: String, key := "", speculative := false) -> bool:
	if key.is_empty():
		key = _key(snapshot, language)
	if _failed.has(key):
		return false
	if _queue.has(key):
		if not speculative:
			_queue[key][2] = false
	elif key != _working:
		# Repainting the same pending card does not need another copy of its snapshot.
		_queue[key] = [snapshot.duplicate(true), _normal(language), speculative]
	return true


func cancel_speculative() -> void:
	for key: String in _queue.keys():
		if _queue[key][2]:
			_queue.erase(key)


func _next_job() -> String:
	if _queue.has(_priority):
		return _priority
	for key: String in _queue:
		if not _queue[key][2]:
			return key
	return _queue.keys()[0]


## A menu can share the pump with Main without multiplying its per-frame work.
func pump_frame(allow_flush := true) -> void:
	var frame := Engine.get_process_frames()
	if _pumped_frame != frame:
		_pumped_frame = frame
		pump(allow_flush)


## Takes what the worker has finished and gives it the next one. Call once a frame while cards are
## being waited for.
func pump(allow_flush := true) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		_collect()
	if _queue.is_empty():
		if allow_flush:
			_flush()
		return
	_working = _next_job()
	_priority = ""
	var job: Array = _queue[_working]
	_queue.erase(_working)
	var result := {"snapshot": job[0], "language": job[1]}
	_result = result
	_task = WorkerThreadPool.add_task(func() -> void:
		result["card"] = rebuild(result.snapshot, result.language), false)


## Waits for the worker; what was still queued is left for another time.
func finish() -> void:
	_queue.clear()
	if _task >= 0:
		_collect()
	_flush()


## Asks again about what did not resolve: the story data may only have been missing.
func forget() -> void:
	_failed.clear()
	_stamps.clear()


## Drops the cards of saves that are no longer there.
func keep(snapshots: Array) -> void:
	var wanted := {}
	for snapshot: Dictionary in snapshots:
		for language: String in ["jp", "en", Runner.language_of(snapshot, "jp")]:
			wanted[_key(snapshot, language)] = true
	for key: String in _cards.keys():
		if not wanted.has(key):
			_cards.erase(key)
			_unsaved = true
	_flush()


## Works a card out by replaying the story with scenes of its own, so that a thread may do it.
static func rebuild(snapshot: Dictionary, language: String) -> Dictionary:
	if not Runner.opening_scene_of(snapshot).is_empty():
		return Runner.opening_card(snapshot)
	var scenes := {}
	var load_scene := func(wanted: String, name: String) -> Dictionary:
		if not scenes.has(name):
			scenes[name] = Library.read(wanted, name)
		return scenes[name]
	var runner := Runner.new(_normal(language), load_scene)
	if snapshot.is_empty() or not runner.restore(snapshot, false):
		return {}
	return Runner.card_of(runner)


func _collect() -> void:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var card: Dictionary = _result.get("card", {})
	if card.is_empty():
		_failed[_working] = true
	else:
		_failed.erase(_working)
		_store_card(_result.snapshot, card)
	_working = ""
	_result = {}


func _store_card(snapshot: Dictionary, card: Dictionary) -> void:
	if card.is_empty():
		return
	var language := str(card.language)
	_cards[_key(snapshot, language)] = {"stamp": _stamp(snapshot, language), "card": card.duplicate(true)}
	_unsaved = true


func _flush() -> void:
	if not _unsaved:
		return
	var bytes := var_to_bytes({"version": VERSION, "cards": _cards})
	DirAccess.make_dir_recursive_absolute(_path.get_base_dir())
	var temporary := "%s.%d.partial" % [_path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return
	var written := file.store_line(_digest(bytes)) and file.store_buffer(bytes)
	file.close()
	if written and DirAccess.rename_absolute(temporary, _path) == OK:
		_unsaved = false
	else:
		DirAccess.remove_absolute(temporary)


## What the card was made from: the graph's version and the installed script of its scene. A card
## from other data is not believed, so that a save which stopped resolving stays protected.
func _stamp(snapshot: Dictionary, language: String) -> String:
	var name := Runner.scene_of(snapshot)
	var translated := ""
	if Library.Campaigns.locales != null:
		translated = Library.Campaigns.locales.story_revision(language)
	if Library.Campaigns.is_custom(name):
		var requirement := Library.Campaigns.requirement(name)
		if requirement.is_empty() or not Library.Campaigns.restore_error(snapshot).is_empty():
			return ""
		return "campaign:%d:%s:%s" % [GraphData.VERSION, requirement.revision, translated]
	var key := "%s/%s/%s" % [Library.game_root, _normal(language), name]
	if not _stamps.has(key):
		var path := Localized.script(Library.game_root, "jp" if not translated.is_empty() else _normal(language), name)
		_stamps[key] = ("%d:%d" % [GraphData.VERSION, FileAccess.get_modified_time(path)]) + (":" + translated if not translated.is_empty() else "") \
			if not name.is_empty() and FileAccess.file_exists(path) else ""
	return _stamps[key]


static func _digest(bytes: PackedByteArray) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	return hashing.finish().hex_encode()


## The UI can reuse this key while it holds an unchanged snapshot.
static func lookup_key(snapshot: Dictionary, language: String) -> String:
	return _key(snapshot, language)


static func _key(snapshot: Dictionary, language: String) -> String:
	return _normal(language) + var_to_str(snapshot).sha256_text()


static func _normal(language: String) -> String:
	return Library._story_locale(language)
