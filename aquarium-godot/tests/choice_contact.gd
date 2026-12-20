extends SceneTree
## By default this exercises the opening choice without proprietary resources.
## -- --installed [--jp] also restores the first real story choice in an isolated profile.
const Opening := preload("res://story/story_opening_choice.gd")
const Choice := preload("res://story/story_choice.gd")
var answers: Array[String] = []
var errors := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		printerr("FAIL: ", label)


func run() -> void:
	var menu := Opening.new()
	menu.selected.connect(func(code: String) -> void: answers.append(code))
	root.add_child(menu)
	for i in 120:
		await process_frame
		if not menu._choice.is_entering():
			break
	var box: Rect2 = Choice.layout(["A", "B"], menu.WIDTH)[0]
	var pos := menu._choice.size * box.get_center() / Choice.SCREEN
	var outside := Vector2.ZERO
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	root.push_input(motion, true)
	check(menu._choice.lit() == 0, "native mouse points at the first box")
	motion.position = outside
	root.push_input(motion, true)
	check(menu._choice.lit() == -1, "mouse leave")
	touch(pos, true)
	check(answers.is_empty() and menu._choice.lit() == 0, "preview without taking choice")
	touch(pos, false, false, 1)
	check(answers.is_empty() and menu._choice.lit() == 0, "another finger cannot confirm")

	drag(outside)
	check(menu._choice.lit() == -1, "dragging out clears pulse")
	drag(pos)
	check(menu._choice.lit() == 0, "return to same box restores preview")
	touch(outside, false)
	check(answers.is_empty() and menu._choice.lit() == -1, "release outside cancels")
	touch(pos, true)
	touch(pos, false, true)
	check(answers.is_empty() and menu._choice.lit() == -1, "OS cancellation")
	touch(pos, true)
	touch(pos, false)
	check(answers == ["jp"], "one tap selects once")
	menu.queue_free()
	await process_frame
	if "--installed" in OS.get_cmdline_user_args():
		await installed_story()
	print("choice_contact failures: ", errors)
	quit(int(errors > 0))


func touch(position: Vector2, down: bool, canceled := false, finger := 0) -> void:
	var event := InputEventScreenTouch.new()
	event.position = position
	event.pressed = down
	event.canceled = canceled
	event.index = finger
	root.push_input(event, true)


func drag(position: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.position = position
	root.push_input(event, true)


func installed_story() -> void:
	var lang := "jp" if "--jp" in OS.get_cmdline_user_args() else "en"
	var stage := preload("res://story/story_screen.tscn").instantiate() as Control
	var settings := preload("res://config/settings.gd").new()
	var saves := preload("res://story/story_saves.gd").new("user://test-choice-input")
	var assets := preload("res://presentation/game_assets.gd").new("user://game")
	stage.first_scene = "aqu_01_02"
	stage.begin_on_ready = false
	if not stage.setup(assets, settings, lang, saves, lang):
		check(false, "cannot prepare installed story")
		stage.free()
		return
	root.add_child(stage)
	var runner := preload("res://story/story_runner.gd").new(lang)
	var step := runner.start(stage.first_scene)
	for i in 160:
		if step.kind != "line":
			break
		step = runner.advance()
	if step.kind != "choice" or not stage.restore(runner.snapshot(true)):
		check(false, "cannot restore the first choice")
		stage.queue_free()
		return
	var ask: String = step.choice.id
	var view: Control = stage._choice
	if await wait_for(func() -> bool: return view.visible and stage.settled()):
		var box: Rect2 = Choice.layout(view._texts)[0]
		var pos: Vector2 = view.get_global_transform() * (box.get_center() * view.size / Choice.SCREEN)
		var outside := Vector2(600, 100)
		touch(pos, true)
		await process_frame
		check(view.lit() == 0 and stage._runner.choice.get("id") == ask, "held story option")
		drag(outside)
		check(view.lit() == -1, "drag out of story option")
		touch(outside, false)
		check(stage._runner.choice.get("id") == ask, "no selection outside")
		touch(pos, true)
		touch(pos, false)
		check(await wait_for(func() -> bool: return stage._runner.choice.get("id") != ask),
			"release commits story choice")
	else:
		check(false, "story choice did not become visible")
	stage.queue_free()
	await process_frame


func wait_for(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 18000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return condition.call()
