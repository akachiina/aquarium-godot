extends SceneTree
## Installed authored expressions, history, visibility and the first boat frame in both scripts.
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Dialogue := preload("res://story/dialogue_view.gd")
const Backlog := preload("res://story/story_backlog.gd")

var failures := 0
var completed := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	for locale: String in ["jp", "en"]:
		_run(locale)
	check(completed == 2, "both locale runs finished")
	Visuals.release()
	print("Portrait and boat checks: %d failures" % failures)
	quit(1 if failures else 0)


func _run(locale: String) -> void:
	var runner := Runner.new(locale)
	var step := runner.start("mar_01_01")
	var stage := Stage.new()
	var found := 0
	for _i in 300:
		if step.kind == "choice":
			step = runner.choose(0)
			continue
		if step.kind != "line":
			break
		var line: Dictionary = step.line
		if line.voice in ["01911", "20385", "20420"]:
			found += 1
			stage.restore(line.stage)
			var restored := Runner.new(locale)
			check(restored.restore(runner.snapshot(true)), "%s %s restores" % [locale, line.id])
			if restored.lines.is_empty():
				return
			var recorded: Dictionary = restored.lines.back()
			check(recorded.portrait == line.portrait and recorded.stage == line.stage, "replayed history and stage")
			if line.voice == "01911":
				check(stage.window_portrait(line) == "f_aqua_0101gk2.png", "Aqua's authored window expression")
				var large := Visuals.portrait("b" + line.portrait)
				check(large != null and large.get_size() == Vector2(528, 396), "large installed dialogue face")
				stage.play([{"c": "expression", "at": 0, "row": 1439, "character": 2, "file": "marine_u101bs.spm",
					"page": 24, "portrait": "f_marine_0101tj3.png"}])
				check(stage.window_portrait(line) == line.portrait, "another character does not own this portrait")
			elif line.voice == "20385":
				check(stage.window_portrait(line).is_empty(), "no duplicate window face beside speaker's stand")
				check(line.portrait == "f_marine_0101tj3.png" and not stage.portraits_hidden, "history keeps her expression")
				var small := Visuals.portrait(line.portrait)
				check(small != null and small.get_size() == Vector2(197, 197), "small installed history face")
				var backlog := Backlog.new()
				backlog._dialogue = Dialogue.new()
				backlog._layout(restored.lines)
				var row: Dictionary = backlog._entries.back()
				check(row.get("portrait") == line.portrait and row.height >= 243, "historical face has its own row height")
				backlog.free()
			else:
				check(stage.portraits_hidden and stage.window_portrait(line).is_empty(), "boat hides dialogue face")
				var images := ["marine_3_2.spm", "aqua_1.spm", "fubuki_1.spm"]
				for index in images.size():
					var layer: Dictionary = stage.picture().layers.get(20 + index, {})
					check(layer.get("name") == images[index] and layer.get("alpha") == 1.0, "boat cast %s" % images[index])
				break
		step = runner.advance()
	check(found == 3, "all three checkpoints reached in " + locale)
	completed += 1
