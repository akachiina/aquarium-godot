extends SceneTree
## The story's backlog through the real input path: entries of variable height, the entry and the voice cell
## under the pointer lighting up, the wheel, the scroll bar, the voice cell, the PC system bar and BACK.
## Needs the isolated profile and a display (gamescope).

const Driver := preload("res://tests/ui_driver.gd")
const Saves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")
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
	root.add_child(app)
	await _ui.frames(10)
	var settings = app.get("_settings")
	settings.set_value("option_477", false)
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
	var middle := Vector2(960, 400)
	# read on until a line with a voice and enough lines are behind
	for _step in 80:
		await _ui.press(middle)
		await _ui.frames(4)
		if _step >= 12 and _step % 4 == 0:
			await _ui.drag(middle, middle + Vector2(0, -200), MOUSE_BUTTON_RIGHT)
			var read: Array = backlog.get("_entries")
			if backlog.visible and read.any(func(e: Dictionary) -> bool: return not str(e.voice).is_empty()) \
					and read.size() > 8:
				break
			if backlog.visible:
				await _ui.press(middle, MOUSE_BUTTON_RIGHT)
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

	# the wheel scrolls
	var offset := float(backlog.get("_offset"))
	var picture := _ui.look(LIST)
	await _ui.wheel(Vector2(1000, 500), true)
	check(float(backlog.get("_offset")) < offset and _ui.look(LIST) != picture, "The wheel scrolls up and the picture changes")
	await _ui.wheel(Vector2(1000, 500), false)
	check(is_equal_approx(float(backlog.get("_offset")), offset), "...and back down")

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
	await _ui.press(pill.get_center())
	check(not backlog.visible, "BACK closes the backlog")
	app.queue_free()
	await _ui.frames(2)
	_finished = true
