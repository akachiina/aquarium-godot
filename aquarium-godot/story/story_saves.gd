extends RefCounted
## The edge panel, save menu and title share the same local story slots.

const Runner := preload("res://story/story_runner.gd")
const Cards := preload("res://story/save_cards_store.gd")
const SLOT_COUNT := 120
const TOTAL_SLOTS := 156
const AUTO_FIRST := 121 # the two Auto tabs, 24 slots
const AUTO_COUNT := 24
const QUICK_FIRST := 145 # the Quicksave tab, 12 slots (QuickSave%03d.dat of the original, FUN_005bc3b0)
const QUICK_COUNT := 12
const SUSPEND_FILE := "suspend.dat" # Suspend.dat of the original: one save, taken when the game resumes

## What the slots show, without replaying the story (see save_cards_store.gd).
var cards: Cards
var _directory: String
var _slots: Dictionary[int, Dictionary] = {}
var _chosen := {} # "choice id/option": the options ever taken, which the menu draws grey
var _unreadable := false # a catalogue is on disk that could not be read


func _init(directory := "user://story-saves") -> void:
	_directory = directory
	cards = Cards.new(directory)
	var chosen := FileAccess.open(_directory.path_join("chosen.dat"), FileAccess.READ)
	if chosen != null:
		var taken: Variant = chosen.get_var(false)
		if taken is Dictionary:
			_chosen = taken
	var catalog := FileAccess.open(_directory.path_join("slots.dat"), FileAccess.READ)
	if catalog != null:
		var saved: Variant = catalog.get_var(false)
		_unreadable = not saved is Dictionary
		if saved is Dictionary:
			for slot in saved:
				if slot is int and slot >= 1 and slot <= TOTAL_SLOTS:
					_read_entry(slot, saved[slot])
			return
	for slot in range(1, SLOT_COUNT + 1):
		var file := FileAccess.open(_path(slot), FileAccess.READ)
		if file == null:
			continue
		var entry: Variant = file.get_var(false)
		file.close()
		_read_entry(slot, entry)


func was_chosen(choice: String, option: int) -> bool:
	return _chosen.has("%s/%d" % [choice, option])


## Remembered across runs and saves, as the original does.
func mark_chosen(choice: String, option: int) -> void:
	if was_chosen(choice, option):
		return
	_chosen["%s/%d" % [choice, option]] = true
	DirAccess.make_dir_recursive_absolute(_directory)
	var file := FileAccess.open(_directory.path_join("chosen.dat"), FileAccess.WRITE)
	if file == null or not file.store_var(_chosen, false):
		push_warning("Could not remember the chosen option")


func _read_entry(slot: int, entry: Variant) -> void:
	# Whether the beat resolves is asked on each use: story data may be missing, and the file must survive that.
	if entry is Dictionary and entry.get("saved_at") is float and entry.get("snapshot") is Dictionary:
		_slots[slot] = entry
	elif entry is Dictionary and entry.get("locked") == true and not entry.has("snapshot"):
		_slots[slot] = {"locked": true}


## The entry as written, without asking whether its beat resolves: asking replays the story up to it.
## For drawing, which does the asking itself, a slot at a time.
func stored(slot: int) -> Dictionary:
	return _slots.get(slot, {}).duplicate(true)


## An entry whose beat cannot be resolved reads as locked, so nothing overwrites it.
func peek(slot: int) -> Dictionary:
	if _unresolved(slot):
		return {"locked": true, "unresolved": true}
	return _slots.get(slot, {}).duplicate(true)


func _unresolved(slot: int) -> bool:
	var entry: Dictionary = _slots.get(slot, {})
	return entry.has("snapshot") and not cards.knows(entry.snapshot) \
		and Runner.describe("", entry.snapshot).is_empty()


## The slot the menu marks as new. It does not replay the story: a save is passed over only once it
## is known not to resolve.
func newest_slot() -> int:
	var dated := _slots.keys().filter(func(slot: int) -> bool: return _slots[slot].has("snapshot"))
	dated.sort_custom(func(a: int, b: int) -> bool: return _slots[a].saved_at > _slots[b].saved_at)
	for slot: int in dated:
		if not cards.failed(_slots[slot].snapshot):
			return slot
	return 0


## `card` is what the screen being saved shows; with it the story need not be replayed to know that
## the save resolves.
func write(slot: int, snapshot: Dictionary, card := {}) -> bool:
	if slot < 1 or slot > SLOT_COUNT or snapshot.is_empty() \
			or (card.is_empty() and Runner.describe("", snapshot).is_empty()) \
			or bool(peek(slot).get("locked", false)):
		return false
	if not _commit(slot, {"snapshot": snapshot.duplicate(true), "saved_at": Time.get_unix_time_from_system()}):
		return false
	cards.put(snapshot, card)
	return true


## CONFIG's "Autosave" rows, each a pair of options (on, off): at choices, when loading, when overwriting, when exiting.
const AUTOSAVE_OPTIONS := {"choice": 205, "load": 207, "overwrite": 209, "exit": 211}


## Whether the player has the autosave of that kind on (the original's per-kind switches, DAT_009b1528).
static func wants(settings: RefCounted, kind: String) -> bool:
	var option: int = AUTOSAVE_OPTIONS[kind]
	return settings.value("option_%d" % option, option) == option


## The newest autosave takes the first Auto slot and the older ones move down; locked ones stay put.
## Nothing the player did not ask for may replace a catalogue that could not be read.
func autosave(snapshot: Dictionary, card := {}) -> bool:
	return _push(AUTO_FIRST, AUTO_COUNT, snapshot, card)


## A Quicksave goes the same way into the 12 slots of its tab (FUN_005bc3b0 moves each file one place down).
func quicksave(snapshot: Dictionary, card := {}) -> bool:
	return _push(QUICK_FIRST, QUICK_COUNT, snapshot, card)


## "Autosave for previous save data when overwriting" (FUN_005bc600 with a source slot): the save about to be
## replaced is copied to the first Auto slot.
func autosave_copy(slot: int, card := {}) -> bool:
	var entry := peek(slot)
	if not entry.has("snapshot"):
		return false
	return autosave(entry.snapshot, card)


func _push(first: int, count: int, snapshot: Dictionary, card: Dictionary) -> bool:
	if _unreadable or snapshot.is_empty() \
			or (card.is_empty() and not cards.knows(snapshot) and Runner.describe("", snapshot).is_empty()):
		return false
	var open := range(first, first + count).filter(
		func(slot: int) -> bool: return not bool(peek(slot).get("locked", false)))
	if open.is_empty():
		return false
	var next := _slots.duplicate()
	for index in range(open.size() - 1, 0, -1):
		if _slots.has(open[index - 1]):
			next[open[index]] = _slots[open[index - 1]]
		else:
			next.erase(open[index])
	next[open[0]] = {"snapshot": snapshot.duplicate(true), "saved_at": Time.get_unix_time_from_system()}
	if not _persist(next):
		return false
	if not card.is_empty():
		cards.put(snapshot, card)
	return true


## The newest of the slots of a tab (0 when it is empty): what Quickload loads.
func newest_in(first: int, count: int) -> int:
	var best := 0
	for slot in range(first, first + count):
		var entry: Dictionary = _slots.get(slot, {})
		if entry.has("snapshot") and (best == 0 or entry.saved_at > _slots[best].saved_at):
			best = slot
	return best


## Suspend: the position the game resumes from at its next start. It is taken, and deleted, by the load.
func suspend(snapshot: Dictionary) -> bool:
	if snapshot.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(_directory)
	var path := _directory.path_join(SUSPEND_FILE)
	var temporary := "%s.%d.partial" % [path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_var(snapshot, false)
	file.close()
	if not written or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return false
	return true


func has_suspend() -> bool:
	return FileAccess.file_exists(_directory.path_join(SUSPEND_FILE))


## The suspended position, or {}. It stays until clear_suspend: a position that cannot be opened is not lost by trying.
func suspended() -> Dictionary:
	var file := FileAccess.open(_directory.path_join(SUSPEND_FILE), FileAccess.READ)
	if file == null:
		return {}
	var snapshot: Variant = file.get_var(false)
	file.close()
	return snapshot if snapshot is Dictionary else {}


## "This save data is deleted after loading the game."
func clear_suspend() -> void:
	DirAccess.remove_absolute(_directory.path_join(SUSPEND_FILE))


func toggle_lock(slot: int) -> void:
	if slot < 1 or slot > TOTAL_SLOTS or _unresolved(slot):
		return
	var entry := peek(slot)
	entry["locked"] = not bool(entry.get("locked", false))
	if entry.get("snapshot") == null and not entry.locked:
		var next := _slots.duplicate()
		next.erase(slot)
		_persist(next)
	else:
		_commit(slot, entry)


func _commit(slot: int, entry: Dictionary) -> bool:
	var next := _slots.duplicate()
	next[slot] = entry
	return _persist(next)


func delete_slot(slot: int) -> bool:
	var entry := peek(slot)
	if not entry.has("snapshot") or entry.get("locked", false):
		return false
	var next := _slots.duplicate()
	next.erase(slot)
	return _persist(next)


func move_slot(source: int, target: int) -> bool:
	var from := peek(source)
	var to := peek(target)
	if source == target or source > SLOT_COUNT or target < 1 or target > SLOT_COUNT \
			or not from.has("snapshot") \
			or from.get("locked", false) or to.get("locked", false):
		return false
	var next := _slots.duplicate()
	next[target] = from
	if to.has("snapshot"):
		next[source] = to
	else:
		next.erase(source)
	return _persist(next)


func edit_comment(slot: int, comment: String) -> bool:
	var entry := peek(slot)
	if not entry.has("snapshot") or entry.get("locked", false):
		return false
	entry["comment"] = comment.strip_edges().left(80)
	return _commit(slot, entry)


func _persist(next: Dictionary[int, Dictionary]) -> bool:
	var created := DirAccess.make_dir_recursive_absolute(_directory)
	if created != OK and created != ERR_ALREADY_EXISTS:
		return false
	var path := _directory.path_join("slots.dat")
	var temporary := "%s.%d.partial" % [path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_var(next, false)
	file.close()
	if not written or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return false
	_slots = next
	cards.keep(next.values().filter(func(entry: Dictionary) -> bool: return entry.has("snapshot")) \
		.map(func(entry: Dictionary) -> Dictionary: return entry.snapshot))
	return true


func _path(slot: int) -> String:
	return _directory.path_join("slot%03d.dat" % slot)
