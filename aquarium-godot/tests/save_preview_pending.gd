extends SceneTree
## Asset-free regression: cached preview lookups and slot activation are independent.
const Menu := preload("res://story/story_save_menu.gd")
const Cards := preload("res://story/story_save_cards.gd")
const Saves := preload("res://story/story_saves.gd")
const Visuals := preload("res://story/story_visuals.gd")

class ProbeVisuals extends Visuals:
	var required: Array = []

	func _thumbnail_needs(_picture: Dictionary) -> Array:
		return required


class ProbeSaves extends Saves:
	var validation_calls := 0

	func peek(_slot: int) -> Dictionary:
		validation_calls += 1
		return {}


var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var directory := "user://save-preview-%d" % OS.get_process_id()
	var store := ProbeSaves.new(directory)
	var cards := Cards.new(null, store, ThemeDB.fallback_font, null, "en")
	var canvas := Control.new()
	var menu := Menu.new()
	menu._save = false
	var events: Array[Array] = []
	menu.slot_requested.connect(func(slot: int, save: bool) -> void: events.append([slot, save]))
	menu._cards = cards
	store._new_slot = 11
	store._slots[11] = {"snapshot": {"scene": "missing_test_scene", "line": "test:0001"}, "saved_at": 42}
	var record: Dictionary = cards._display_record(11)
	check(is_same(record, cards._display_record(11)), "Repeated painting reuses the snapshot lookup")
	check(cards._line_of(canvas, record) == null, "A missing preview is pending, not an empty save")
	check(store.newest_slot() == 11, "The pending occupied slot 11 keeps its NEW marker")
	menu._activate_slot(11)
	check(events == [[11, false]] and store.validation_calls == 0,
		"LOAD can select a pending preview without replaying in the grid")
	check(record.entry.has("snapshot") and record.entry.saved_at == 42, "Preview pending preserves the entry and timestamp")
	store.cards._failed[record.key] = true
	check(cards._line_of(canvas, record) == {}, "A failed worker can end preview polling")
	check(record.entry.has("snapshot") and record.entry.saved_at == 42, "Preview failure does not clear the save")
	store._slots.erase(11)
	store.catalog_revision += 1
	check(cards._display_record(11).entry.is_empty(), "Entry cache refreshes after a catalog transaction")
	var visuals := ProbeVisuals.new()
	const EMPTY := {"background": null, "layers": {}}
	check(visuals.thumbnail_state(EMPTY) == Visuals.ThumbnailState.READY, "An authored black image is not missing")
	visuals.required = [["synthetic:unavailable"]]
	check(visuals.thumbnail_state(EMPTY) == Visuals.ThumbnailState.PENDING, "A texture still loading is not shown as a black image")
	Visuals.cache()._failed["synthetic:unavailable"] = true
	check(visuals.thumbnail_state(EMPTY) == Visuals.ThumbnailState.UNAVAILABLE, "Failed textures use a preview-unavailable placeholder")
	Visuals.release()
	menu.free()
	canvas.free()
	print("Save preview readiness: %d failures" % failures)
	quit(int(failures != 0))


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
