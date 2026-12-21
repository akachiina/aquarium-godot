extends SceneTree
## Local-only save checks with synthetic story graphs and on-disk catalogues.
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Cards := preload("res://story/save_cards_store.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var scene := "profile_test"
	var first := {"id": scene + ":0000", "type": "line", "blocked": [], "cues": [], "after": [],
		"text": "One", "next": 1}
	var last := {"id": scene + ":0001", "type": "line", "blocked": [], "cues": [], "after": [],
		"text": "Two", "next": 2}
	var graph := {"ok": true, "name": scene, "entry": 0, "nodes": [first, last]}
	var older := {"version": 2, "language": "jp", "scene": scene, "beat": last.id,
		"text_complete": true, "entry": {}, "choices": [], "flags": {}, "history": []}
	var loader := func(_locale: String, _scene: String) -> Dictionary: return graph
	var full := Runner.new("jp", loader)
	var preview := Runner.new("jp", loader)
	check(full.restore(older) and preview.restore(older, false), "Old stage shape remains readable without migration")
	check(full.lines.size() == 2 and preview.lines.size() == 1, "Preview retains only the final card")
	check(Runner.card_of(full) == Runner.card_of(preview), "Preview and full restore resolve the same beat and stage")
	last.blocked = ["synthetic unimplemented cue"]
	check(not full.restore(older) and not preview.restore(older, false), "Real blocked beats do not silently rebase")
	check(full.lines.size() == 2 and full.lines.back().id == older.beat, "Failure leaves the live position intact")
	var folder := "user://save-source-compat-%d" % OS.get_process_id()
	var source := Saves.new(folder)
	var en_key := Cards.lookup_key(older, "en")
	var jp_key := Cards.lookup_key(older, "jp")
	source.cards._failed[en_key] = true
	check(not source.cards.failed(older), "An alternate locale failure does not lock the tagged source")
	source.cards._failed[jp_key] = true
	check(source.cards.failed(older), "The saved source's failed replay is recognized")
	source.cards.prioritize(older, "jp", jp_key)
	check(source.cards.pending(jp_key) and not source.cards.failed(older), "An explicit load can retry a prior preview failure")
	check(source._persist({10: {"snapshot": older, "saved_at": 5.0}}, 10), "Write the older test fixture")
	var path := folder.path_join("slots.dat")
	var before := FileAccess.get_file_as_bytes(path)
	var store := Saves.new(folder)
	check(store.peek(10).get("unresolved", false), "Missing installed source leaves the occupied record unresolved")
	check(not store.write(10, older, Runner.card_of(full)) and not store.delete_slot(10) and not store.move_slot(10, 11),
		"An unresolved slot cannot be overwritten, deleted or moved")
	check(FileAccess.get_file_as_bytes(path) == before, "Failed reads and attempted writes preserve catalogue bytes")
	print("Save source compatibility: %d failures" % failures)
	quit(int(failures != 0))


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", message)
