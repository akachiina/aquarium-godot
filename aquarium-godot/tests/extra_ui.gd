extends SceneTree
## BONUS through the real app and the real input path: the screen has an area, clicks arrive, the page and the tab
## picture change, hovering pulses and shows the original's help text, and the bar's buttons work.
## Needs the isolated profile with the game installed and a display.

const Driver := preload("res://tests/ui_driver.gd")
const Extra := preload("res://extra/extra_screen.gd")
const Progress := preload("res://story/story_progress.gd")

var _failures := 0
var _ui: Driver
var _finished := false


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
		print("Extra UI checks passed")
	quit(1 if _failures else 0)


func _run() -> void:
	var app: Control = (load("res://app/main.tscn") as PackedScene).instantiate()
	var progress := Progress.new()
	for flag: int in [86, 87, 88]: # Three variants of the first CG group; the rest stay locked.
		progress.apply({"kind": "cg", "index": flag, "value": 1})
	app.set("_progress", progress)
	root.add_child(app)
	await _ui.frames(240)
	app.get("_settings").set_value("ui_language", "en")
	app._extra()
	await _ui.seconds(0.75)
	var screen = app._screen
	check(screen is Extra, "The BONUS screen is up")
	if not screen is Extra:
		return
	check(screen.size.is_equal_approx(Vector2(1920, 1080)), "The screen has the window's area (%s)" % screen.size)
	check(Driver.unsized(screen).is_empty(), "No clickable control without an area: %s" % [Driver.unsized(screen)])
	var tabs := Rect2(1330, 20, 560, 80)
	var page := Rect2(0, 120, 1800, 880)
	var cg_page := _ui.look(page)
	var bar_strip := Rect2(1865, 20, 40, 1000) # the scroll bar only CG MODE has; the tiles themselves step with time
	var cg_strip := _ui.look(bar_strip)
	var cg_tabs := _ui.look(tabs)
	# the tabs, by mouse
	await _ui.move(Vector2(1700, 60))
	check(screen.help_text() == "Opens the Music Box.", "Hovering MUSIC MODE says what it opens (%s)" % screen.help_text())
	await _ui.press(Vector2(1700, 60))
	check(screen.tab() == 1, "A click on MUSIC MODE selects it")
	await _ui.move(Vector2(900, 5))
	await _ui.frames(20)
	check(_ui.look(page) != cg_page, "The page changed to the music page")
	check(_ui.look(tabs) != cg_tabs, "The tab picture shows the other tab selected")
	await _ui.press(Vector2(1450, 60))
	await _ui.move(Vector2(900, 5))
	await _ui.frames(20) # the glow fades out over eight ticks
	check(screen.tab() == 0 and _ui.look(bar_strip) == cg_strip and _ui.look(tabs) == cg_tabs, "...and CG MODE brings the first page back")
	# the tiles: a locked one pulses like every other highlight
	var locked := -1
	for group in 28:
		if screen.tile_state(group) == "locked":
			locked = group
			break
	check(locked >= 0, "The profile has a locked CG to look at")
	if locked >= 0:
		var rect: Rect2 = screen.tile_rect(locked)
		var still := _ui.look(rect)
		await _ui.move(rect.get_center())
		check(await _ui.distinct_looks(rect, 1.4) >= 3, "A NO DATA tile pulses under the pointer")
		await _ui.move(Vector2(900, 5))
		check(_ui.look(rect) == still, "...and goes quiet when the pointer leaves")
	# the tiles step through the group's CGs
	var varied := -1
	for group in 12:
		if screen.tile_variants(group) >= 3:
			varied = group
			break
	check(varied >= 0, "The profile has a group with several CGs")
	if varied >= 0:
		var rect: Rect2 = screen.tile_rect(varied)
		check(await _ui.distinct_looks(rect, 3.0) >= 3, "A group's tile steps through its CGs")
	# the scroll bar: dragging the handle moves the grid
	var before_drag := _ui.look(page)
	await _ui.drag(Vector2(1888, 60), Vector2(1888, 1000))
	check(screen.top_row() == screen.max_top_row() and _ui.look(page) != before_drag, "Dragging the scroll bar to the bottom scrolls to the last rows (%d)" % screen.top_row())
	await _ui.drag(Vector2(1888, 1000), Vector2(1888, 20))
	check(screen.top_row() == 0, "...and back to the top")
	# the player bar, music tab
	await _ui.press(Vector2(1700, 60))
	await _ui.move(Vector2(1580, 1056))
	check(screen.help_text() == "Plays the previous track.", "The bar's buttons carry their help (%s)" % screen.help_text())
	var bar_button := Rect2(1558, 1034, 52, 46)
	await _ui.move(Vector2(1830, 1056))
	check(await _ui.distinct_looks(Rect2(1805, 1034, 52, 46), 1.4) >= 3, "A bar button pulses under the pointer")
	var mode: int = screen.player().mode
	await _ui.press(Vector2(1830, 1056))
	check(screen.player().mode != mode, "The mode button cycles the mode")
	# the way out
	await _ui.press(Vector2(900, 500), MOUSE_BUTTON_RIGHT)
	await _ui.seconds(0.4) # the native 20 cs black exit precedes the title
	check(not app._screen is Extra, "A right click leaves BONUS")
	_finished = true
