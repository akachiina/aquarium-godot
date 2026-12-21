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
const CHOSEN_FILE := "chosen.dat"
const SUSPEND_FILE := "suspend.dat" # Suspend.dat of the original: one save, taken when the game resumes


static func slot_label(slot: int) -> String:
	if slot >= QUICK_FIRST:
		return "QUICK %d" % (slot - QUICK_FIRST + 1)
	if slot >= AUTO_FIRST:
		return "AUTO %d" % (slot - AUTO_FIRST + 1)
	return str(slot)


## What the slots show, without replaying the story (see save_cards_store.gd).
var cards: Cards
var _directory: String
var _slots: Dictionary[int, Dictionary] = {}
var _legacy_order: Array[int] = []
var _new_slot := -1 # -1 means a legacy catalogue without an explicit NEW marker.
var _chosen := {} # "choice id/option": the options ever taken, which the menu draws grey
var _chosen_unreadable := false
var catalog_revision := 0 # session-only, for display caches
var _unreadable := false # a catalogue is on disk that could not be read


func _init(directory := "user://story-saves") -> void:
	_directory = directory
	cards = Cards.new(directory)
	var chosen_path := _directory.path_join(CHOSEN_FILE)
	var chosen := FileAccess.open(chosen_path, FileAccess.READ)
	_chosen_unreadable = chosen == null and FileAccess.file_exists(chosen_path)
	if chosen != null:
		var taken: Variant = chosen.get_var(false)
		_chosen_unreadable = not taken is Dictionary
		if taken is Dictionary:
			_chosen = taken
		chosen.close()
	var path := _directory.path_join("slots.dat")
	var catalog := FileAccess.open(path, FileAccess.READ)
	_unreadable = catalog == null and FileAccess.file_exists(path)
	if catalog != null:
		var saved: Variant = catalog.get_var(false)
		_unreadable = not saved is Dictionary
		if saved is Dictionary:
			for slot in saved:
				if not (slot is int and slot >= 1 and slot <= TOTAL_SLOTS) or not _read_entry(slot, saved[slot]):
					_unreadable = true
			if _unreadable:
				_warn_unreadable()
			return
	if _unreadable:
		_warn_unreadable()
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
	var next := _chosen.duplicate()
	next["%s/%d" % [choice, option]] = true
	if _chosen_unreadable or not _replace_record(CHOSEN_FILE, next):
		push_warning("Could not remember the chosen option; the existing history was left intact.")
		return
	_chosen = next


func _warn_unreadable() -> void:
	push_warning("The save slot catalogue could not be read completely; it will not be overwritten.")


func _read_entry(slot: int, entry: Variant) -> bool:
	# Whether the beat resolves is asked on each use: story data may be missing, and the file must survive that.
	if entry is Dictionary and entry.get("saved_at") is float and entry.get("snapshot") is Dictionary:
		if entry.has("new_marker"):
			if not entry.new_marker is bool or _new_slot >= 0:
				return false
			_new_slot = slot if entry.new_marker else 0
			entry = entry.duplicate()
			entry.erase("new_marker")
		_slots[slot] = entry
		return true
	elif entry is Dictionary and entry.get("locked") == true and not entry.has("snapshot"):
		_slots[slot] = {"locked": true}
		return true
	return false


## The entry as written, without asking whether its beat resolves: asking replays the story up to it.
## For drawing, which does the asking itself, a slot at a time.
func stored(slot: int) -> Dictionary:
	return _slots.get(slot, {}).duplicate(true)


## Shallow entry for the internal thumbnail renderer, which must not mutate
## its snapshot. A worker receives its own copy when the card is requested.
func display_source(slot: int) -> Dictionary:
	return _slots.get(slot, {}).duplicate()


## Display projection, without snapshot copies, story replay or file writes.
func slot_summary(slot: int) -> Dictionary:
	var entry: Dictionary = _slots.get(slot, {})
	var occupied := entry.has("snapshot")
	var snapshot: Dictionary = entry.get("snapshot", {})
	var unavailable := occupied and (cards.failed(snapshot) or not Runner.Campaigns.restore_error(snapshot).is_empty())
	var locked := bool(entry.get("locked", false))
	return {"slot": slot, "label": slot_label(slot), "occupied": occupied, "locked": locked,
		"unavailable": unavailable, "write_protected": _unreadable or unavailable or locked or slot < 1 or slot > SLOT_COUNT,
		"comment": str(entry.get("comment", "")).left(80), "saved_at": int(entry.get("saved_at", 0)),
		"saved_local": str(entry.get("saved_local", ""))}


## Read-only index for the STORY tab. Do not replay the narrative or copy
## snapshots to draw the picker. The selected slot is checked by peek() on load.
func campaign_slots() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slot: int in _slots:
		var entry: Dictionary = _slots[slot]
		var snapshot: Dictionary = entry.get("snapshot", {})
		var stamp: Variant = snapshot.get("campaign")
		if not stamp is Dictionary or not stamp.get("id") is String or stamp.id.is_empty():
			continue
		result.append({"id": stamp.id, "slot": slot, "label": slot_label(slot),
			"saved_at": entry.saved_at, "date": entry.get("saved_local", ""),
			"reason": Runner.Campaigns.restore_error(snapshot)})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.saved_at > b.saved_at if a.saved_at != b.saved_at else a.slot < b.slot)
	return result


## Cheap structural check before a manual write; write() still validates replay.
func catalog_write_protected(slot: int) -> bool:
	return _unreadable or slot < 1 or slot > SLOT_COUNT or bool(_slots.get(slot, {}).get("locked", false))


## Known slot protection for the panel, without replaying a snapshot during drawing.
func manual_write_protected(slot: int) -> bool:
	var entry: Dictionary = _slots.get(slot, {})
	return slot < 1 or slot > SLOT_COUNT or bool(entry.get("locked", false)) \
		or not Runner.Campaigns.restore_error(entry.get("snapshot", {})).is_empty()


## An entry whose beat cannot be resolved reads as locked, so nothing overwrites it.
func peek(slot: int) -> Dictionary:
	var problem := Runner.Campaigns.restore_error(_slots.get(slot, {}).get("snapshot", {}))
	if not problem.is_empty():
		return {"locked": true, "unresolved": true, "reason": problem}
	if _unresolved(slot):
		return {"locked": true, "unresolved": true}
	return _slots.get(slot, {}).duplicate(true)


func _unresolved(slot: int) -> bool:
	var entry: Dictionary = _slots.get(slot, {})
	if not entry.has("snapshot"):
		return false
	if not Runner.Campaigns.restore_error(entry.snapshot).is_empty():
		return true
	return not cards.knows(entry.snapshot) and Runner.describe("", entry.snapshot).is_empty()


## A write selects one slot, a move carries the marker, and deleting it leaves no NEW.
## Old catalogues did not record the marker; use their former date rule until the next edit.
func newest_slot() -> int:
	if _new_slot < 0:
		return _legacy_newest(true)
	if _new_slot == 0 or cards.failed(_slots[_new_slot].snapshot):
		return 0
	return _new_slot


func _legacy_newest(skip_failed: bool) -> int:
	if _legacy_order.is_empty() and not _slots.is_empty():
		for slot: int in _slots:
			if _slots[slot].has("snapshot"):
				_legacy_order.append(slot)
		_legacy_order.sort_custom(func(a: int, b: int) -> bool:
			return _slots[a].saved_at > _slots[b].saved_at or (_slots[a].saved_at == _slots[b].saved_at and a < b))
	for slot: int in _legacy_order:
		if not skip_failed or not cards.failed(_slots[slot].snapshot):
			return slot
	return 0


func _raw_marker() -> int:
	return _new_slot if _new_slot >= 0 else _legacy_newest(false)


## `card` is what the screen being saved shows; with it the story need not be replayed to know that
## the save resolves.
func write(slot: int, snapshot: Dictionary, card := {}) -> bool:
	if slot < 1 or slot > SLOT_COUNT or snapshot.is_empty() or not Runner.Campaigns.restore_error(snapshot).is_empty() \
			or (card.is_empty() and Runner.describe("", snapshot).is_empty()) \
			or bool(peek(slot).get("locked", false)):
		return false
	if not _commit(slot, _entry_for(snapshot), slot):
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
	return _push(AUTO_FIRST, AUTO_COUNT, _entry_for(snapshot), card)


## A Quicksave goes the same way into the 12 slots of its tab (FUN_005bc3b0 moves each file one place down).
func quicksave(snapshot: Dictionary, card := {}) -> bool:
	return _push(QUICK_FIRST, QUICK_COUNT, _entry_for(snapshot), card)


## "Autosave for previous save data when overwriting" (FUN_005bc600 with a source slot): the save about to be
## replaced is copied to the first Auto slot.
func autosave_copy(slot: int, card := {}) -> bool:
	if manual_write_protected(slot):
		return false
	var entry := peek(slot)
	if not entry.has("snapshot"):
		return false
	return _push(AUTO_FIRST, AUTO_COUNT, entry, card)


static func _entry_for(snapshot: Dictionary) -> Dictionary:
	return {"snapshot": snapshot.duplicate(true), "saved_at": Time.get_unix_time_from_system(),
		"saved_local": Time.get_datetime_string_from_system()}


func _push(first: int, count: int, entry: Dictionary, card: Dictionary) -> bool:
	var snapshot: Dictionary = entry.snapshot
	if _unreadable or snapshot.is_empty() or not Runner.Campaigns.restore_error(snapshot).is_empty() \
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
	next[open[0]] = entry
	if not _persist(next, open[0]):
		return false
	if not card.is_empty():
		cards.put(snapshot, card)
	return true


## Suspend: the position the game resumes from at its next start. It is taken, and deleted, by the load.
func suspend(snapshot: Dictionary) -> bool:
	if snapshot.is_empty() or Runner.scene_of(snapshot).is_empty() or not Runner.Campaigns.restore_error(snapshot).is_empty():
		return false
	# A damaged or unknown record reads as {} too. Only an absent file is an empty slot.
	if has_suspend() and not suspend_error(suspended()).is_empty():
		return false
	return _replace_record(SUSPEND_FILE, snapshot)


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


## A missing file is handled before this call; an unreadable file is not an empty slot.
func suspend_error(snapshot: Dictionary) -> String:
	var reason := Runner.Campaigns.restore_error(snapshot)
	if not reason.is_empty():
		return reason
	return "Could not resume the suspended game. Its data was kept." if Runner.describe("", snapshot).is_empty() else ""


## Suspend takes precedence over Autoload even when its requirements are missing.
func startup_entry(autoload: bool) -> Dictionary:
	if has_suspend():
		var snapshot := suspended()
		var reason := suspend_error(snapshot)
		return {"snapshot": snapshot, "suspend": true} if reason.is_empty() else {"reason": reason}
	if autoload:
		var slot := newest_slot()
		var entry := peek(slot)
		if entry.has("reason"):
			return {"reason": entry.reason}
		if entry.has("snapshot"):
			return {"snapshot": entry.snapshot, "slot": slot}
	return {}


## A late completion must not delete a different suspend written since this one was opened.
func clear_suspend(resumed: Dictionary) -> bool:
	if resumed.is_empty() or not Runner.Campaigns.restore_error(resumed).is_empty() or suspended() != resumed:
		return false
	return DirAccess.remove_absolute(_directory.path_join(SUSPEND_FILE)) == OK


func toggle_lock(slot: int) -> void:
	if slot < 1 or slot > SLOT_COUNT or _unresolved(slot):
		return
	var entry := peek(slot)
	entry["locked"] = not bool(entry.get("locked", false))
	if entry.get("snapshot") == null and not entry.locked:
		var next := _slots.duplicate()
		next.erase(slot)
		_persist(next)
	else:
		_commit(slot, entry)


func _commit(slot: int, entry: Dictionary, marker := -1) -> bool:
	var next := _slots.duplicate()
	next[slot] = entry
	return _persist(next, marker)


func delete_slot(slot: int) -> bool:
	if manual_write_protected(slot):
		return false
	var entry := peek(slot)
	if not entry.has("snapshot") or entry.get("locked", false):
		return false
	var next := _slots.duplicate()
	next.erase(slot)
	return _persist(next, 0 if _raw_marker() == slot else -1)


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
	var marker := _raw_marker()
	return _persist(next, target if marker == source else (source if marker == target else marker))


func edit_comment(slot: int, comment: String) -> bool:
	if manual_write_protected(slot):
		return false
	var entry := peek(slot)
	if not entry.has("snapshot") or entry.get("locked", false):
		return false
	entry["comment"] = comment.strip_edges().left(80)
	return _commit(slot, entry)


func _persist(next: Dictionary[int, Dictionary], marker := -1) -> bool:
	if _unreadable:
		return false
	if marker < 0:
		marker = _raw_marker()
	# Store the marker in the same atomic catalogue write, without adding a non-slot key.
	# One false marker distinguishes an intentional clear from a legacy date-only catalogue.
	var catalog := next.duplicate()
	for slot: int in next:
		if (slot == marker or marker == 0) and next[slot].has("snapshot"):
			catalog[slot] = next[slot].duplicate()
			catalog[slot]["new_marker"] = slot == marker
			break
	if not _replace_record("slots.dat", catalog):
		return false
	_slots = next
	catalog_revision += 1
	_new_slot = marker
	_legacy_order.clear()
	cards.keep(next.values().filter(func(entry: Dictionary) -> bool: return entry.has("snapshot")) \
		.map(func(entry: Dictionary) -> Dictionary: return entry.snapshot))
	return true


func _replace_record(name: String, record: Dictionary) -> bool:
	var created := DirAccess.make_dir_recursive_absolute(_directory)
	if created != OK and created != ERR_ALREADY_EXISTS:
		return false
	# Write beside the destination so a failed write leaves the old record intact.
	var path := _directory.path_join(name)
	var temporary := "%s.%d.partial" % [path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written := file.store_var(record, false)
	file.close()
	if not written or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return false
	return true


func _path(slot: int) -> String:
	return _directory.path_join("slot%03d.dat" % slot)
