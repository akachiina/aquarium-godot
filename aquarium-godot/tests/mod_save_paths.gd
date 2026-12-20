extends SceneTree
## Real persisted slots and replay with no installed proprietary assets.
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const OWNER := "org.example.savepaths"
const ENTRY := OWNER + "/sample/start"
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	for language: String in ["jp", "en"]:
		_paths(language)
	print("Mod save paths: %d failures" % failures)
	quit(int(failures != 0))

func _paths(language: String) -> void:
	var directory := "user://mod-save-paths-%d-%s" % [int(Time.get_unix_time_from_system() * 1000000), language]
	var saves := Saves.new(directory)
	var vanilla := {"opening_scene": "aqu_01_01"}
	check(_register("Example"), "register independent campaign")
	var runner := Runner.new(language)
	check(runner.start(ENTRY).kind == "choice", "campaign starts with a choice and no prior dialogue")
	var choice := runner.snapshot(true)
	var card := Runner.card_of(runner)
	check(card.get("text") == "[A][B]" and card.get("id") == choice.beat, "card identifies first choice")
	check(saves.autosave(choice) and saves.quicksave(choice) and saves.write(1, choice) and saves.suspend(choice),
		"all four save paths work before any dialogue")
	# An initial failed check should not invalidate the rest of this test.
	check(runner.choose(0).kind == "line", "advance to a line")
	var at_line := runner.snapshot(true)
	check(saves.write(2, at_line) and saves.quicksave(at_line) and saves.autosave(at_line) and saves.suspend(at_line),
		"all four paths accept a running campaign")
	check(saves.startup_entry(true).get("suspend", false) and not saves.clear_suspend(choice),
		"resume precedes autoload; stale completion cannot delete a newer suspend")
	var invalid := at_line.duplicate(true)
	invalid.erase("flags")
	check(Runner.describe(language, invalid).is_empty() and not saves.suspend(invalid),
		"valid campaign ID alone cannot make an incomplete save resumable")
	var indexed := saves.campaign_slots()
	check(indexed.size() == 6 and indexed.all(func(i): return i.id == OWNER + "/sample" and i.reason.is_empty()),
		"STORY indexes manual, auto and quick saves without confusing vanilla progress")
	for i in range(1, indexed.size()):
		check(indexed[i-1].saved_at >= indexed[i].saved_at, "STORY shows latest records first")
	var before := FileAccess.get_file_as_bytes(directory.path_join("slots.dat"))
	var suspend_bytes := FileAccess.get_file_as_bytes(directory.path_join(Saves.SUSPEND_FILE))
	Campaigns.remove_owner(OWNER)
	saves = Saves.new(directory)
	check(saves.campaign_slots().all(func(i): return not i.reason.is_empty()),
		"uninstalled campaign slots stay visible with a reason")
	for slot: int in [1, 2, Saves.AUTO_FIRST, Saves.QUICK_FIRST]:
		var entry := saves.peek(slot)
		check(entry.get("unresolved", false) and entry.has("reason") and not entry.has("snapshot"),
			"unavailable slot %d is not loadable, even with a cached card" % slot)
	check(not saves.write(2, vanilla) and not saves.delete_slot(2) and not saves.edit_comment(2, "new") \
		and not saves.move_slot(2, 3) and not saves.autosave_copy(2), "manual, panel, move and backup protect original")
	saves.toggle_lock(2)
	check(FileAccess.get_file_as_bytes(directory.path_join("slots.dat")) == before, "failed edits leave catalogue byte-identical")
	check(not saves.suspend(vanilla) and not Runner.new(language).restore(saves.suspended())
		and FileAccess.get_file_as_bytes(directory.path_join(Saves.SUSPEND_FILE)) == suspend_bytes, "failed resume/overwrite preserves suspend")
	check(saves.autosave(vanilla) and saves.quicksave(vanilla), "rotations use the next open slots")
	check(saves.startup_entry(true).has("reason") and not saves.clear_suspend(at_line),
		"unavailable suspend is explained rather than falling back to another save")
	for first: int in [Saves.AUTO_FIRST, Saves.QUICK_FIRST]:
		check(saves.stored(first).snapshot == at_line, "rotation leaves inaccessible original in place")
	check(_register("Reworded"), "compatible upgrade")
	saves = Saves.new(directory)
	for slot: int in [1, 2, Saves.AUTO_FIRST, Saves.QUICK_FIRST]:
		var saved: Dictionary = saves.peek(slot).get("snapshot", {})
		var restored := Runner.new(language)
		check(restored.restore(saved), "restore after compatible upgrade: %d" % slot)
		if slot == 1:
			check(not restored.choice.is_empty(), "restored first choice")
		else:
			check(not restored.lines.is_empty() and restored.lines.back().text == "Reworded", "restored revised text")
	var resumed := Runner.new(language)
	check(resumed.restore(saves.suspended()), "successful resume after compatible reinstall")
	check(saves.clear_suspend(at_line) and not saves.has_suspend(), "success consumes only the replayed snapshot")
	check(saves.write(4, at_line), "set a mod slot as newest")
	Campaigns.remove_owner(OWNER)
	check(saves.startup_entry(true).has("reason") and saves.startup_entry(false).is_empty(),
		"autoload explains when the newest slot requires an unavailable campaign")
	check(_register("Reworded"), "re-enable mod")
	var f := FileAccess.open(directory.path_join(Saves.SUSPEND_FILE), FileAccess.WRITE)
	f.store_var(23, false)
	f.close()
	var corrupt := FileAccess.get_file_as_bytes(directory.path_join(Saves.SUSPEND_FILE))
	check(saves.startup_entry(true).has("reason") and not saves.suspend(at_line) and FileAccess.get_file_as_bytes(directory.path_join(Saves.SUSPEND_FILE)) == corrupt,
		"unreadable suspend is not mistaken for an empty destination")
	Campaigns.remove_owner(OWNER)

func _register(text: String) -> bool:
	return Campaigns.register(OWNER, "sample", "Fixture", "start", {"start": [
		{"id":1,"type":"choice","options":[{"text":"A","next":1},{"text":"B","next":1}]},
		{"id":2,"type":"line","text":text,"next":2},{"id":3,"type":"title"}]})

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
