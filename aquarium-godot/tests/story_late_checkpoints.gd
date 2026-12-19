extends SceneTree
## Round-trip late installed scenes through disk and replay a backlog line. Isolate user:// for this test.

const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const CASES := ["aqu_02_11", "aqu_03_08", "aqu_03_13", "hub_01_01", "mar_01_01", "append"]
var failures := 0
var checked := 0


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/script/append.bin"):
		printerr("Installed game required; use a disposable profile.")
		quit(1)
		return
	for language in ["jp", "en"]:
		for scene in CASES:
			_round_trip(language, scene)
	print("Late checkpoint round trips: %d/%d passed" % [checked, 2 * CASES.size()])
	quit(0 if failures == 0 and checked == 2 * CASES.size() else 1)


func _round_trip(language: String, scene: String) -> void:
	var runner := Runner.new(language)
	var step := runner.start(scene)
	var start := failures
	# Use distinct beats so a swapped slot or aliased bank cannot pass the round trip.
	var target := mini(40, int(0.5 * runner_scene_lines(language, scene)))
	var checkpoints: Array[Dictionary] = []
	for index in target:
		if step.kind != "line" or runner.scene_name() != scene:
			break
		if runner.lines.size() >= 2:
			checkpoints.append({"snapshot": runner.snapshot(true), "picture": runner.picture(), "next": runner.peek()})
			if checkpoints.size() > 4:
				checkpoints.pop_front()
		step = runner.advance()
	if not verify(checkpoints.size() == 4, "%s/%s: four checkpoints available" % [language, scene]):
		return
	var path := "user://qa-late-%d-%s-%s" % [OS.get_process_id(), language, scene]
	var saves := Saves.new(path)
	if not verify(saves.write(7, checkpoints[0].snapshot) and saves.autosave(checkpoints[1].snapshot)
			and saves.quicksave(checkpoints[2].snapshot) and saves.suspend(checkpoints[3].snapshot),
			"%s/%s: all four save paths write" % [language, scene]):
		return
	var cold := Saves.new(path)
	var saved := [cold.stored(7).get("snapshot", {}), cold.stored(Saves.AUTO_FIRST).get("snapshot", {}),
			cold.stored(Saves.QUICK_FIRST).get("snapshot", {}), cold.suspended()]
	for index in saved.size():
		var expected := checkpoints[index]
		var snapshot: Dictionary = expected.snapshot
		var where := "%s/%s" % [language, snapshot.beat]
		var reopened := Runner.new(language)
		if not verify(reopened.restore(saved[index]), "%s: disk snapshot resolves" % where):
			continue
		verify(reopened.snapshot(true) == snapshot and reopened.picture() == expected.picture,
				"%s: same position and stage" % where)
		var previous := reopened.lines.size() - 2
		if not verify(reopened.jump(previous), "%s: jump to previous backlog entry" % where):
			continue
		var repeat := reopened.advance()
		verify(repeat.kind == "line" and repeat.line.id == snapshot.beat and reopened.picture() == expected.picture,
				"%s: same beat and visuals on return" % where)
		verify(reopened.peek() == expected.next, "%s: next story step and commands agree" % where)
	if failures == start:
		checked += 1
		print("PASS %s/%s (distinct manual/auto/quick/suspend, backlog replay)" % [language, scene])


func runner_scene_lines(language: String, scene: String) -> int:
	var data := preload("res://story/story_library.gd").scene(language, scene)
	var count := 0
	for node: Dictionary in data.get("nodes", []):
		if node.type == "line":
			count += 1
	return count


func verify(ok: bool, label: String) -> bool:
	if not ok:
		failures += 1
		printerr("FAIL: " + label)
	return ok
