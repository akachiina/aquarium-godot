extends SceneTree
## The story's backlog through the real input path: entries of variable height, the entry and the voice cell
## under the pointer lighting up, the wheel, the scroll bar, the voice cell, the PC system bar and BACK.
## Needs the isolated profile and a display (gamescope).

const Driver := preload("res://tests/ui_driver.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")
const Settings := preload("res://config/settings.gd")
const Table := preload("res://config/button_table.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const LIST := Rect2(0, 0, 1860, 1034)

var _failures := 0
var _ui: Driver
var _finished := false
var _voices: Array[String] = []


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	root.size = Vector2i(1920, 1080)
	_ui = Driver.new(self)
	await _run()
	check(_finished, "The run stopped before its end (a script error above)")
	if _failures == 0:
		print("Story backlog checks passed")
	quit(1 if _failures else 0)


func _story() -> Array:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://backlog-app-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	var settings := Settings.new("user://backlog-settings-%d.cfg" % OS.get_process_id())
	settings.set_values({"option_477": false, "ui_language": "en"})
	app.set("_settings", settings)
	root.add_child(app)
	await _ui.frames(10)
	app.call("_start_story", {}, "")
	await _ui.seconds(1.5)
	return [app, app.get("_screen")]


## Where an entry of the open backlog is on screen (1920 space).
func _top(backlog: Control, index: int) -> float:
	return float(backlog.get("_entries")[index].top) - float(backlog.get("_offset"))


func _visible_entry(backlog: Control, want_voice: bool) -> int:
	var entries: Array = backlog.get("_entries")
	for index in entries.size():
		var top := _top(backlog, index)
		if top >= 0.0 and top + entries[index].height <= 1034.0 and want_voice == not str(entries[index].voice).is_empty():
			return index
	return -1


func _run() -> void:
	var made := await _story()
	var app: Control = made[0]
	var story: Control = made[1]
	var backlog: Control = story.get_node("Backlog")
	backlog.voice_requested.connect(func(voice: String, _character: int) -> void: _voices.append(voice))
	# Keep the live runner, but test the no-history case before putting its log back.
	var read_lines: Array[Dictionary] = story._runner.lines.duplicate()
	var pending: Array = story._runner.pending.duplicate()
	story._runner.lines.clear()
	story._runner.pending.clear()
	app._notice().clear()
	story._open_backlog()
	check(not backlog.visible and app._notice().message.is_empty(), "ordinary empty Backlog request is silent")
	story._on_control_pressed(7)
	check(not backlog.visible and app._notice().message == "There is no backlog."
		and app._notice()._failed, "the explicit empty Backlog button presents the installed red notice")
	var sound: AudioStreamPlayer = story.get("_failure_sounds")
	check(sound != null and int(sound.get("played").get("fail", 0)) == 1, "the button plays one failure SE")
	app._notice().clear()
	story.run_command(4)
	check(not backlog.visible and app._notice().message == "There is no backlog."
		and sound != null and int(sound.get("played").get("fail", 0)) == 2,
		"the assigned Backlog command shares the explicit button failure")
	app._notice().clear()
	story._runner.lines.assign(read_lines)
	story._runner.pending.assign(pending)
	var middle := Vector2(960, 400)
	# read on until a line with a voice and enough lines are behind
	for _step in 80:
		await _ui.press(middle)
		await _ui.frames(4)
		if _step >= 12 and _step % 4 == 0:
			await _ui.drag(middle, middle + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
			var read: Array = backlog.get("_entries")
			if backlog.visible and read.any(func(e: Dictionary) -> bool: return not str(e.voice).is_empty()) \
					and read.size() > 8 and float(backlog.get("_offset")) > 160.0:
				break
			if backlog.visible:
				await _ui.seconds(0.35)
				await _ui.press(middle, MOUSE_BUTTON_RIGHT)
				await _ui.seconds(0.35)
	check(backlog.visible, "Right + up opens the backlog")
	await _ui.frames(15)
	var entries: Array = backlog.get("_entries")
	check(entries.size() > 8, "Enough lines were read to scroll (%d)" % entries.size())
	check(Driver.unsized(story).is_empty(), "No clickable control without an area: %s" % [Driver.unsized(story)])

	# variable heights: lines * 58 + 28, stacked without gaps
	var heights := {}
	var stacked := true
	var running := 0.0
	for entry: Dictionary in entries:
		heights[entry.height] = true
		stacked = stacked and is_equal_approx(entry.top, running) \
			and is_equal_approx(entry.height, entry.lines.size() * 58.0 + 28.0)
		running += entry.height
	check(stacked, "Entries stack with heights of lines * 58 + 28")
	check(heights.size() > 1, "Entries differ in height (%s)" % [heights.keys()])
	check(is_equal_approx(_top(backlog, entries.size() - 1) + entries[-1].height, 1034.0),
		"Opens at the end: the last entry ends at the bar")

	# hover lights the entry under the pointer. The game's own cursor is part of the picture, so each picture
	# is read where the cursor is not (a strip of the entry away from where the pointer is put).
	var away := Vector2(1500, 1060)
	var plain := _visible_entry(backlog, false)
	if plain < 0:
		plain = _visible_entry(backlog, true)
	check(plain >= 0, "An entry is on screen")
	var area := Rect2(560, _top(backlog, plain) + 6, 300, entries[plain].height - 8)
	await _ui.move(away)
	var before := _ui.look(area)
	await _ui.move(Vector2(1500, area.position.y + 40))
	var lit := _ui.look(area)
	check(lit != before, "The entry under the pointer changes its picture")
	await _ui.move(away)
	check(_ui.look(area) == before, "...and goes back when the pointer leaves")

	# the voice cell lights its own box and plays on click
	var voiced := _visible_entry(backlog, true)
	check(voiced >= 0, "An entry with a voice is on screen")
	if voiced >= 0:
		var cell := Rect2(360, _top(backlog, voiced) + 6, 120, entries[voiced].height - 8)
		var text_box := Rect2(560, cell.position.y, 300, cell.size.y)
		await _ui.move(away)
		var cold := _ui.look(cell)
		var text_cold := _ui.look(text_box)
		await _ui.move(Vector2(160, cell.position.y + 40))
		check(_ui.look(cell) != cold, "The pointer on the voice cell lights the left cell")
		check(_ui.look(text_box) == text_cold, "...and not the text box")
		await _ui.move(Vector2(1500, cell.position.y + 40))
		check(_ui.look(text_box) != text_cold, "The pointer on the text lights the text box")
		check(_ui.look(cell) == cold, "...and not the voice cell")
		await _ui.press(Vector2(160, cell.position.y + 40))
		check(_voices.size() == 1, "A click on the voice cell asks for its voice")

	# CONFIG's Slow / Normal / Fast wheel radios map to 40 / 80 / 160 px in the
	# original, regardless of which variable-height entry is at the top.
	var settings = app.get("_settings")
	var old_speed: int = settings.value("mouse_wheel_speed")
	var offset := float(backlog.get("_offset"))
	check(offset > 160.0, "Backlog can scroll all three steps without clipping")
	await _ui.move(Vector2(1000, 500))
	var picture := _ui.look(LIST)
	var steps := {472: 40.0, 473: 80.0, 474: 160.0}
	for row: int in steps:
		settings.set_value("mouse_wheel_speed", row)
		var expected: float = steps[row]
		await _ui.wheel(Vector2(1000, 500), true)
		check(is_equal_approx(offset - float(backlog.get("_offset")), expected),
			"Wheel option %d moves the backlog up %d px" % [row, expected])
		check(_ui.look(LIST) != picture, "Scrolling changes the rendered backlog")
		await _ui.wheel(Vector2(1000, 500), false)
		check(is_equal_approx(float(backlog.get("_offset")), offset),
			"Wheel option %d moves down by the same step and clamps at the end" % row)
	settings.set_value("mouse_wheel_speed", old_speed)

	# the scroll bar drags
	await _ui.drag(Vector2(1890, 1000), Vector2(1890, 300))
	var dragged := float(backlog.get("_offset"))
	check(dragged < offset and _ui.look(LIST) != picture, "Dragging the scroll bar scrolls")
	await _ui.drag(Vector2(1890, 300), Vector2(1890, 1080))
	check(is_equal_approx(float(backlog.get("_offset")), offset), "...to the end and back")

	# the system bar: its pills react and BACK closes
	var bar := backlog.get("_buttons")[5] as Control
	check(bar.size.x > 0.0 and bar.size.y > 0.0, "BACK has an area")
	var pill := Rect2(bar.global_position, bar.size * 1.0)
	await _ui.move(pill.get_center())
	check(await _ui.distinct_looks(pill, 0.8) > 1, "The pointer on BACK makes its pill pulse")
	var cancel := InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	var old_beat: String = story.snapshot().beat
	root.push_input(cancel, true)
	check(backlog.visible and story.covered(), "BACK keeps the story covered while the backlog exits")
	var accept := InputEventAction.new()
	accept.action = &"ui_accept"
	accept.pressed = true
	root.push_input(accept, true)
	check(story.snapshot().beat == old_beat and not story.get_node("Confirmation").visible,
		"real viewport input does not advance the story or select a row during closure")
	await _ui.seconds(0.4)
	check(not backlog.visible, "BACK closes the backlog")
	await _check_language_switch(app, story, backlog, middle)
	app.queue_free()
	await _ui.frames(2)
	_finished = true


## Change the language with the visible CONFIG controls, then reopen the backlog and hover BACK.
func _check_language_switch(app: Control, story: Control, backlog: Control, middle: Vector2) -> void:
	var chip := backlog.get("_help") as Label
	var back_picture := 0
	var descriptions: Array[String] = []
	for lang: String in ["en", "jp"]:
		var table := Table.new().load_table(Localized.table("user://game", lang, "button.dat"))
		check(table.ok, "The original %s button table loads" % lang)
		if not table.ok:
			return
		descriptions.append(table.rows[70][6])
	check(descriptions[0] != descriptions[1], "The original backlog help differs across languages")
	for row: int in [0, 561, 562]:
		var language := "jp" if row == 561 else "en"
		if row != 0:
			var config_bar := backlog.get_node("SystemBar/Row67") as Control
			await _ui.press(config_bar.get_global_rect().get_center())
			await _ui.seconds(1.2)
			var config := app.get_node_or_null("ConfigScreen") as Control
			var option := config.get_node_or_null("Controls/Row%d" % row) as Control if config != null else null
			check(option != null, "CONFIG shows the selector for %s (screen = %s)" % [language, app.get("_screen").name])
			if option == null:
				return
			check(option.size.x > 0.0 and option.size.y > 0.0, "The selector occupies the viewport")
			await _ui.press(option.get_global_rect().get_center())
			await _ui.seconds(0.8)
			config = app.get_node_or_null("ConfigScreen") as Control
			check(config != null, "CONFIG reloads after selecting %s" % language)
			if config == null:
				return
			var back := config.get_node("%Back") as Control
			await _ui.press(back.get_global_rect().get_center())
			await _ui.seconds(1.1)
			check(app.get("_screen") == story and story.call("save_menu_assets").language == language \
					and story.call("snapshot").language == "en",
				"Returning from CONFIG updates only the interface to %s" % language)
		await _ui.drag(middle, middle + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
		await _ui.seconds(0.35)
		check(backlog.visible, "Reopen the backlog in %s" % language)
		if not backlog.visible:
			return
		var back_bar := backlog.get_node("SystemBar/Row70") as Control
		await _ui.move(back_bar.get_global_rect().get_center())
		await _ui.seconds(0.35)
		check(chip.visible and chip.text == descriptions[int(language == "jp")],
			"Backlog shows %s BACK help after CONFIG (got: %s)" % [language, chip.text])
		if chip.visible and row == 0:
			back_picture = _ui.look(Rect2(1300, 900, 560, 125))
		elif chip.visible and row == 561:
			check(_ui.look(Rect2(1300, 900, 560, 125)) != back_picture,
				"Changing language redraws the help area")
		if row == 562:
			await _ui.press(back_bar.get_global_rect().get_center())
