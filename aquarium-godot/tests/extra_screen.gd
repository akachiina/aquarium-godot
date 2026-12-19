extends SceneTree
## BONUS' EXTRA MENU, CG MODE: what the tiles show for what the player has, the way through the grid and the
## full-screen CGs with keyboard, mouse and controller, and the way back to the title. Needs the isolated
## profile with the game installed and a display (it draws); progress is in memory, the real file is never read.

const Extra := preload("res://extra/extra_screen.gd")
const Settings := preload("res://config/settings.gd")
const Driver := preload("res://tests/ui_driver.gd")
const Catalog := preload("res://extra/extra_catalog.gd")
const Progress := preload("res://story/story_progress.gd")
const Player := preload("res://extra/extra_player.gd")
const Saves := preload("res://story/story_saves.gd")
const TitleScreen := preload("res://title/title_screen.tscn")

var _failures := 0
var _closed := 0
var _ui: Driver


func _initialize() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("(skipped: no installed game)")
		quit()
		return
	root.size = Vector2i(1920, 1080)
	_ui = Driver.new(self)
	await _check_screen()
	await _check_music()
	await _check_app()
	if _failures == 0:
		print("Extra screen checks passed")
	quit(0 if _failures == 0 else 1)


func check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: " + message)


func _check_screen() -> void:
	var catalog: RefCounted = Catalog.open("user://game", "en")
	var progress := Progress.new()
	# group 0 has the CGs 86..88; two of them are open, and one CG of group 1
	for flag: int in [86, 88, catalog.groups[1].entries[0].flag]:
		progress.apply({"kind": "cg", "index": flag, "value": 1})
	var screen := Extra.new()
	check(screen.setup("user://game", "en", progress, Settings.new("user://extra-check.cfg")), "The screen opens over the installed data")
	root.add_child(screen)
	screen.closed.connect(func() -> void: _closed += 1)
	await process_frame
	check(screen.tab() == 0 and screen.rows() == 7 and screen.max_top_row() == 4,
		"CG MODE first: 28 groups in 7 rows, three shown")
	check(screen.tile_state(0) == "open" and screen.tile_state(1) == "open" and screen.tile_state(2) == "locked",
		"A group is open with one CG of it; the others are NO DATA")
	# the keyboard: the highlight is not shown until used, moves by one and by a row, and scrolls with it
	await _ui.key(KEY_RIGHT)
	await _ui.key(KEY_DOWN)
	check(screen.cursor() == 5, "Right then Down moves a column and a row (%d)" % screen.cursor())
	for i in 4:
		await _ui.key(KEY_DOWN)
	check(screen.cursor() == 21 and screen.top_row() == 3, "The grid scrolls to keep the highlight in sight (%d, %d)" % [screen.cursor(), screen.top_row()])
	for i in 4:
		await _ui.key(KEY_DOWN)
	check(screen.cursor() == 27 and screen.top_row() == 4, "The highlight stops at the last group (%d, %d)" % [screen.cursor(), screen.top_row()])
	# the wheel goes by rows and stops at both ends
	for i in 9:
		await _ui.press(Vector2(900, 500), MOUSE_BUTTON_WHEEL_UP)
	check(screen.top_row() == 0, "The wheel up stops at the first row")
	for i in 9:
		await _ui.press(Vector2(900, 500), MOUSE_BUTTON_WHEEL_DOWN)
	check(screen.top_row() == 4, "The wheel down stops at the last row")
	screen.scroll(-9)
	var first_tile := screen.tile_rect(0).get_center()
	await _ui.move(first_tile)
	await _ui.frames(8)
	var above_grid := Rect2(75, 10, 390, 100)
	var margin := _ui.look(above_grid)
	await _ui.press(first_tile, MOUSE_BUTTON_WHEEL_DOWN)
	await _ui.frames(8)
	check(screen.top_row() == 1 and _ui.look(above_grid) == margin, "Scrolling a highlighted CG away leaves the header undrawn")
	var row := screen.top_row()
	screen.select_tab(1)
	await _ui.press(Vector2(900, 500), MOUSE_BUTTON_WHEEL_DOWN)
	await _ui.press(Vector2(1888, 20))
	await _ui.key(KEY_PAGEDOWN)
	screen.select_tab(0)
	await _ui.seconds(0.35) # let the previous thumbnails leave and the CG grid settle
	check(screen.top_row() == row, "MUSIC MODE cannot scroll the hidden CG grid")
	screen.scroll(-9)
	# a closed group does nothing
	check(not screen.open_group(2) and screen.viewing().is_empty(), "A closed group does not open")
	await _ui.press(Vector2(60 + 448 * 2 + 10, 160))
	check(screen.viewing().is_empty(), "Clicking a NO DATA tile does nothing")
	# a click on an open tile shows its CGs one by one, the grid coming back after the last
	await _ui.press(Vector2(70, 160))
	check(screen.viewing().get("group") == 0 and screen.viewing().entries.size() == 2, "Clicking an open tile shows its two open CGs")
	check([86, 88] == screen.viewing().entries.map(func(entry: Dictionary) -> int: return entry.flag), "In the group's order")
	await _ui.seconds(0.25)
	await _ui.press(Vector2(900, 500))
	check(screen.viewing().index == 1, "A click shows the next CG")
	await _ui.seconds(0.25)
	await _ui.press(Vector2(900, 500), MOUSE_BUTTON_WHEEL_UP)
	check(screen.viewing().index == 0, "The wheel up goes back one")
	await _ui.seconds(0.25)
	await _ui.key(KEY_ENTER)
	await _ui.seconds(0.25)
	await _ui.key(KEY_ENTER)
	check(screen.viewing().is_empty() and _closed == 0, "After the last CG the grid is back and the menu stays")
	await _ui.seconds(0.25)
	screen.open_group(1)
	await _ui.seconds(0.25)
	await _ui.key(KEY_ESCAPE)
	check(screen.viewing().is_empty() and _closed == 0, "Back from a CG goes to the grid, not out of the menu")
	await _ui.seconds(0.25)
	screen.open_group(0)
	await _ui.seconds(0.25)
	await _ui.press(Vector2(900, 500), MOUSE_BUTTON_RIGHT)
	check(screen.viewing().is_empty() and _closed == 0, "A right click does the same")
	# the controller: A opens, B backs out, the shoulders change tabs
	await _ui.seconds(0.25)
	await _ui.key(KEY_ENTER)
	check(not screen.viewing().is_empty(), "Accept opens the highlighted group")
	await _ui.seconds(0.25)
	await _ui.key(KEY_ESCAPE)
	await _ui.seconds(0.25)
	await _ui.joy(JOY_BUTTON_RIGHT_SHOULDER)
	check(screen.tab() == 1, "The right shoulder goes to MUSIC MODE")
	await _ui.joy(JOY_BUTTON_LEFT_SHOULDER)
	check(screen.tab() == 0, "The left shoulder comes back")
	await _ui.press(Vector2(1700, 60))
	check(screen.tab() == 1, "The MUSIC MODE tab answers the mouse")
	await _ui.press(Vector2(1450, 60))
	check(screen.tab() == 0, "And the CG MODE tab")
	# leaving: Escape, once
	await _ui.key(KEY_ESCAPE)
	await _ui.key(KEY_ESCAPE)
	check(_closed == 1, "Escape leaves the menu, once (%d)" % _closed)
	# viewing draws and the open CG is what the table says
	await process_frame
	check(screen.get("_catalog").open_entries(progress, 0).size() == 2, "The screen only reads the progress")
	check(progress.cg_unlocked(86) and not progress.cg_unlocked(87) and not progress.bgm_unlocked(14), "...and writes nothing into it")
	screen.queue_free()
	await process_frame


func _check_app() -> void:
	var app := (load("res://app/main.tscn") as PackedScene).instantiate()
	app.set("_saves", Saves.new("user://extra-app-%d" % OS.get_process_id()))
	app.set("_progress", Progress.new())
	root.add_child(app)
	await create_timer(1.0).timeout
	app.call("_title")
	await create_timer(0.5).timeout
	var title: Control = app.get("_screen")
	check(title.scene_file_path == TitleScreen.resource_path, "The title is up")
	title.bonus_requested.emit()
	await process_frame
	var extra: Control = app.get("_screen")
	await _ui.seconds(0.65)
	check(extra.get_script() == Extra, "BONUS on the title opens the EXTRA MENU")
	extra.leave()
	await create_timer(0.5).timeout
	check(app.get("_screen").scene_file_path == TitleScreen.resource_path, "Leaving comes back to the title")
	app.queue_free()
	await process_frame


func _check_music() -> void:
	var catalog: RefCounted = Catalog.open("user://game", "en")
	var progress := Progress.new()
	# the opening, three tracks of the list and the one the list puts last but one
	for bgm: int in [14, 2, 4, 0]:
		progress.apply({"kind": "bgm", "index": bgm, "value": 1})
	var screen := Extra.new()
	check(screen.setup("user://game", "en", progress, Settings.new("user://extra-check.cfg")), "The screen opens with music")
	root.add_child(screen)
	await process_frame
	var player: Player = screen.player()
	check(player.state == Player.State.STOPPED and screen.time_text() == "00:00/00:00", "The bar starts empty and stopped")
	check(player.open_tracks() == [0, 1, 3, 14], "Open tracks, in the list's order: %s" % [player.open_tracks()])
	screen.select_tab(1)
	await _ui.seconds(0.35)
	check(not screen.play_pill(2) and player.state == Player.State.STOPPED, "A blank pill plays nothing")
	await _ui.press(Vector2(100, 280))
	check(player.state == Player.State.STOPPED, "Clicking a blank pill does nothing")
	# a click on an open pill plays it; a second click on the one playing leaves it be
	await _ui.press(Vector2(100, 150))
	check(player.state == Player.State.PLAYING and player.current == 0, "A click on a pill plays the track")
	await create_timer(1.2).timeout
	var started: float = player.position()
	check(started > 0.6, "The time runs while it plays (%.2f)" % started)
	await _ui.press(Vector2(100, 150))
	await create_timer(0.2).timeout
	check(player.state == Player.State.PLAYING and player.position() >= started, "Clicking the track that plays does not restart it")
	check(screen.time_text().ends_with("/01:39"), "The bar shows the track's length (%s)" % screen.time_text())
	# pause keeps the time, resume goes on, stop keeps it on display, play starts over
	await _ui.press(Vector2(1640, 1050))
	check(player.state == Player.State.PAUSED, "The second button pauses")
	var frozen: float = player.position()
	await create_timer(0.3).timeout
	check(player.position() == frozen, "Paused, the time stands still")
	await _ui.press(Vector2(1640, 1050))
	check(player.state == Player.State.PLAYING, "...and resumes")
	await _ui.press(Vector2(1700, 1050))
	check(player.state == Player.State.STOPPED and player.position() > 0.0, "Stop stops and the time stays on the bar")
	await _ui.press(Vector2(1640, 1050))
	check(player.state == Player.State.PLAYING and player.position() < 0.5, "Play after stop starts the track over")
	# previous and next walk the open tracks round
	await _ui.press(Vector2(1760, 1050))
	check(player.current == 1, "Next goes to the next open track (%d)" % player.current)
	player.step(1)
	player.step(1)
	check(player.current == 14, "...skipping the closed ones")
	player.step(1)
	check(player.current == 0, "...and comes round after the last")
	await _ui.press(Vector2(1570, 1050))
	check(player.current == 14, "Previous goes back round the first")
	# the mode button: repeat one, all, shuffle
	check(player.mode == Player.Mode.REPEAT_ONE, "The bar starts on repeat-one")
	await _ui.press(Vector2(1830, 1050))
	check(player.mode == Player.Mode.REPEAT_ALL, "The last button goes to repeat-all")
	await _ui.press(Vector2(1830, 1050))
	check(player.mode == Player.Mode.SHUFFLE and player.shuffled().size() == 4 and player.shuffled()[0] == player.current
		and _sorted(player.shuffled()) == [0, 1, 3, 14], "...then to shuffle, a round of the open tracks: %s" % [player.shuffled()])
	var seen := {}
	for i in 8:
		player.step(1)
		seen[player.current] = true
	check(seen.size() == 4, "Shuffle reaches every open track")
	await _ui.press(Vector2(1830, 1050))
	check(player.mode == Player.Mode.REPEAT_ONE, "...and round again to repeat-one")
	# the keyboard and the cursor
	await _ui.key(KEY_SPACE)
	check(player.state == Player.State.PAUSED, "Space pauses")
	await _ui.key(KEY_SPACE)
	await _ui.key(KEY_END)
	check(player.state == Player.State.STOPPED, "End stops")
	await _ui.key(KEY_DOWN)
	await _ui.key(KEY_RIGHT)
	check(screen.music_cursor() == 3, "The arrows move over the two columns of pills (%d)" % screen.music_cursor())
	await _ui.key(KEY_ENTER)
	check(player.state == Player.State.PLAYING and player.current == 3, "Accept plays the highlighted track")
	# the music goes on across tabs and nothing is unlocked by listening
	screen.select_tab(0)
	check(player.state == Player.State.PLAYING and screen.tab() == 0, "The music goes on in CG MODE")
	var bgm_before := range(18).filter(func(i: int) -> bool: return progress.bgm_unlocked(i))
	check(bgm_before == [0, 2, 4, 14], "Playing unlocked nothing: %s" % [bgm_before])
	check(range(806).all(func(i: int) -> bool: return not progress.cg_unlocked(i)), "...nor any CG")
	await _ui.joy(JOY_BUTTON_X)
	check(player.state == Player.State.PAUSED, "The pad's X pauses")
	screen.queue_free()
	await process_frame
	check(not is_instance_valid(player), "The music goes with the screen")


func _sorted(values: Array) -> Array:
	var copy := values.duplicate()
	copy.sort()
	return copy
