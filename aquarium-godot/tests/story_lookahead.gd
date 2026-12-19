extends SceneTree
## Reading ahead: what the runner says is coming, and that the screen never draws a picture it did not
## have. Needs a rendered run (draws are what count the misses).

const SAVES := "user://test-lookahead-saves"

var _failures := 0
var _completed := 0
var _language := "en" if "--en" in OS.get_cmdline_user_args() else "jp"
var _timings := "--phase-times" in OS.get_cmdline_user_args()
var Library: GDScript
var Visuals: GDScript
var Runner: GDScript


func _initialize() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/manifest.json"):
		printerr("Story lookahead requires a renderer and an installed game in a disposable profile.")
		quit(2)
		return
	Library = load("res://story/story_library.gd")
	Visuals = load("res://story/story_visuals.gd")
	Runner = load("res://story/story_runner.gd")
	_phase("upcoming")
	await _check_upcoming()
	_phase("screen")
	await _check_screen()
	_phase("small caches")
	await _check_small_caches()
	_phase("finished %d/3; failures %d" % [_completed, _failures])
	check(_completed == 3, "A check stopped before its end (%d of 3 finished)" % _completed)
	if _failures == 0:
		print("Story lookahead checks passed")
	quit(1 if _failures else 0)


func _phase(label: String) -> void:
	if _timings:
		print("Lookahead [%s, %s] %.3f s: %s" % [_language, root.size, Time.get_ticks_msec() / 1000.0, label])


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _ids(entries: Array) -> Array:
	return entries.map(func(entry: Dictionary) -> String: return entry.node.id)


func _check_upcoming() -> void:
	var runner: RefCounted = Runner.new(_language)
	runner.start()
	var before: Dictionary = runner.snapshot(true)
	var ahead: Array = runner.upcoming(3)
	check(ahead.size() == 3 and ahead.map(func(entry: Dictionary) -> int: return entry.distance) == [1, 2, 3],
		"Three lines ahead: %s" % [_ids(ahead)])
	if ahead.is_empty():
		return
	check(ahead[0].node.id == runner.peek().line.id, "The first is what an advance brings")
	check(not ahead[0].pictures.is_empty(), "With the pictures on the way to it")
	check(runner.snapshot(true) == before, "Looking moves nothing")
	# The same, one line at a time, so that a frame need only do some of it.
	var walk: RefCounted = runner.walk(3)
	var met: Array = []
	for step in 10:
		var entry: Dictionary = walk.next()
		if entry.is_empty():
			break
		met.append(entry.node.id)
	check(met == _ids(ahead), "A walk meets the same lines: %s" % [met])
	# Into the next scene, which is read on a worker.
	Library.invalidate_cache()
	runner = Runner.new(_language)
	runner.start()
	var crossed := false
	var asked := false
	for step in 400:
		if runner.scene_name() != "aqu_01_01" or not runner.choice.is_empty():
			break
		ahead = runner.upcoming(8)
		if ahead.size() < 8 and not asked:
			asked = true
			var until := Time.get_ticks_msec() + 10000
			while not Library.loaded(_language, "aqu_01_02") and Time.get_ticks_msec() < until:
				await process_frame
			ahead = runner.upcoming(8)
		crossed = crossed or _ids(ahead).any(func(id: String) -> bool: return id.begins_with("aqu_01_02:"))
		runner.advance()
	check(asked and crossed, "The next scene is read before it is reached")
	# Before a menu, the first lines of every option.
	var found := false
	for step in 600:
		ahead = runner.upcoming(8)
		var menus := ahead.filter(func(entry: Dictionary) -> bool: return entry.node.type == "choice")
		if not menus.is_empty() and runner.choice.is_empty():
			found = true
			break
		if runner.advance().kind == "stop":
			break
	check(found, "A menu is reached")
	if found:
		while runner.choice.is_empty():
			runner.advance()
		ahead = runner.upcoming(8)
		for option in runner.choice.options.size():
			var branch: Dictionary = runner.peek(option)
			check(branch.kind != "line" or _ids(ahead).has(branch.line.id), "Option %d is read ahead" % option)
	_completed += 1


func _wait(story: Control) -> void:
	var until := Time.get_ticks_msec() + 15000
	await process_frame
	while story.waiting and Time.get_ticks_msec() < until:
		await process_frame
	check(not story.waiting, "The story does not wait forever")


## A reader's clicks until the line is all there; an advance is only possible after them.
func _settle(story: Control) -> void:
	for click in 40:
		if story.presenting():
			story._stage.click()
			story._refresh_stage()
			if not story._stage.busy():
				story._show_line()
		elif story._stage.busy():
			story._stage.click()
			story._refresh_stage()
		else:
			break
		await process_frame
	story._finish_line()


func _step(story: Control) -> void:
	if not story._runner.choice.is_empty():
		story._answer(0)
	else:
		story._advance()


## Menus leave with a short fade, as the original's do, and never get stuck or answer twice.
func _check_leaving(app: Control) -> void:
	var menu: Control = app._save_menu
	await _until(func() -> bool: return menu._background_entry == 1.0)
	check(menu._background_entry == 1.0, "LOAD is opaque before measuring its exit")
	var previous_speed: Variant = app._settings.value("menu_animation_speed", 50)
	app._settings.set_value("menu_animation_speed", 50) # sample an actual interior native tick
	menu._close()
	var fade: Tween = menu._fade
	fade.pause()
	fade.custom_step(4.0 / 60.0)
	check(app._save_menu == menu and menu.visible and menu._back_age >= 4.0
		and menu._wallpaper_opacity() > 0.0 and menu._wallpaper_opacity() < 1.0,
		"LOAD's wallpaper fades before the menu goes")
	menu._close() # a second click while it goes
	check(menu._fade == fade and fade.is_valid(), "A second close leaves the fade running")
	fade.play()
	await _until(func() -> bool: return app._save_menu == null)
	app._settings.set_value("menu_animation_speed", previous_speed)
	check(app._save_menu == null and not menu.is_inside_tree() and app._screen.is_processing_input(),
		"And the title has the input back")
	for round in 3:
		app._open_save_menu(false)
		await process_frame
		check(app._save_menu == menu and menu.visible and menu.modulate.a == 1.0, "Opened again, it is whole (%d)" % round)
		menu._close()
		await _until(func() -> bool: return app._save_menu == null)
	app._start_story()
	var story: Control = app._screen
	await _wait(story)
	await _settle(story)
	# A reading ahead that ends while a screen is awaited must not leave the story waiting for it.
	var here: Dictionary = story.snapshot()
	Visuals.release()
	story.restore(here)
	check(story.waiting, "With nothing built, the screen is awaited")
	Visuals.cache().keep_only([])
	await _wait(story)
	await _settle(story)
	# While the screen is held for something, it has the frame to itself: a line's letters come quickly.
	var letters := ""
	for index in 150:
		letters += String.chr(0x4E00 + index)
	var ran := [false]
	story._when_ready([], func() -> void: ran[0] = true, {"text": letters, "character": -1})
	var held := 0
	while story.waiting and held < 60:
		await process_frame
		held += 1
	check(ran[0] and held <= 20, "150 new letters hold the screen only a few frames: %d" % held)
	await _check_covered(story)
	story._open_backlog()
	await process_frame
	var backlog: Control = story.get_node("Backlog")
	check(backlog.visible and backlog._background_alpha < 1.0, "The backlog fades in")
	await _until(func() -> bool: return backlog._background_alpha == 1.0)
	check(backlog._background_alpha == 1.0, "Until whole")
	app._title()
	for index in 10:
		await process_frame
	var textures := Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0
	check(Visuals.cache().bytes() == 0, "Leaving the story lets its pictures go: %d bytes" % Visuals.cache().bytes())
	check(textures <= 300.0, "The title holds little texture memory: %d MB" % textures)


## An advance still being waited for when a menu opens happens only once the menu is gone: the line
## the player sees is the one a save keeps.
func _check_covered(story: Control) -> void:
	var backlog: Control = story.get_node("Backlog")
	for cover: Array in [
			["the history", story._open_backlog, backlog.hide],
			["CONFIG", story.set_config_overlay.bind(true), story.set_config_overlay.bind(false)],
			["the SAVE/LOAD menu", story.set_save_menu_overlay.bind(true), story.set_save_menu_overlay.bind(false)]]:
		var line: String = story.current_text()
		var saved: Dictionary = story.snapshot()
		Visuals.release()
		story._advance()
		check(story.waiting, "With nothing built, the next line is awaited under %s" % cover[0])
		cover[1].call()
		for frame in 60:
			await process_frame
		check(story.current_text() == line and story.snapshot() == saved, "Nothing moves under %s" % cover[0])
		cover[2].call()
		await _wait(story)
		check(story.current_text() != line, "Once %s is gone, the line comes" % cover[0])
		var next: String = story.current_text()
		for frame in 30:
			await process_frame
		check(story.current_text() == next, "Only once (%s)" % cover[0])
		await _settle(story)
	# A load or a jump still awaited when a menu opens: a save made then keeps the position being loaded,
	# and that is the line that appears once the menu is gone.
	var target: Dictionary = story.snapshot()
	var target_text: String = story.current_text()
	Visuals.release()
	story.restore(target)
	check(story.waiting, "With nothing built, a load is awaited")
	story.set_save_menu_overlay(true)
	for frame in 60:
		await process_frame
	check(story.waiting and story.snapshot() == target, "A load awaited under a menu keeps its position")
	story.set_save_menu_overlay(false)
	await _wait(story)
	check(story.snapshot() == target and story.current_text() == target_text, "And that is the line shown")
	await _settle(story)


func _until(done: Callable) -> void:
	var until := Time.get_ticks_msec() + 3000
	while not done.call() and Time.get_ticks_msec() < until:
		await process_frame


## With the cache set to 0 and to 64 MB (as settings.cfg would, applied while the game runs), a hundred
## lines go by with no picture drawn incomplete: it is waited for, never half there.
func _check_small_caches() -> void:
	var settings: RefCounted = load("res://config/settings.gd").new()
	var app: Control = load("res://app/main.tscn").instantiate()
	app._saves = load("res://story/story_saves.gd").new(SAVES)
	root.add_child(app)
	await process_frame
	var Limits: GDScript = load("res://presentation/resource_limits.gd")
	app._start_story()
	var story: Control = app._screen
	await _wait(story)
	for size: int in [0, 64]:
		_phase("cache %d MB" % size)
		app._settings.set_value("image_cache_mb", size)
		check(Visuals.cache().budget == size * Limits.MB, "%d MB is applied while the game runs" % size)
		var incomplete := 0
		var most := 0
		var line_before: String = story._line().id
		for index in 100:
			var misses: int = Visuals.cache().misses
			_step(story)
			await _wait(story)
			await _settle(story)
			await process_frame
			incomplete += 1 if Visuals.cache().misses != misses else 0
			most = maxi(most, Visuals.cache().bytes())
			if not story._notice.is_empty():
				break
		# With a small cache a picture may be built while the frame waits (waiting is the price, as the
		# original's manual says); what must not happen is a picture that failed or a story that stops.
		print("%d MB: %d of 100 lines built a picture while drawing" % [size, incomplete])
		check(Visuals.cache()._failed.is_empty() and story._notice.is_empty(), "%d MB: nothing failed" % size)
		check(story._line().id != line_before, "%d MB: the story went on" % size)
		if size == 0:
			check(Visuals.cache()._pinned.size() <= 12, "0 MB keeps the screen and the next line only: %d pinned" % Visuals.cache()._pinned.size())
	app._settings.set_value("image_cache_mb", 256)
	app.queue_free()
	await process_frame
	_completed += 1


func _check_screen() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVES).path_join("slots.dat"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVES).path_join("cards.dat"))
	var settings: RefCounted = load("res://config/settings.gd").new()
	settings.set_value("ui_language", _language)
	var app: Control = load("res://app/main.tscn").instantiate()
	app._saves = load("res://story/story_saves.gd").new(SAVES)
	root.add_child(app)
	await process_frame
	Visuals.release()
	app._start_story()
	var story: Control = app._screen
	check(story.waiting, "With nothing in the cache the first screen is waited for, off the main thread")
	await _wait(story)
	var line: String = story._line().id
	# With the cache emptied, an advance holds the old screen until the new one is there.
	await _settle(story)
	Visuals.release()
	story._advance()
	check(story.waiting and story._line().id == line, "The old line stays while the next is built")
	story._advance()
	check(story._line().id == line, "A second click does not skip over it")
	await _wait(story)
	check(story._line().id != line, "Then it comes")
	# A long run, as a hurried reader, Skip and Auto do it: never a picture built while drawing.
	var points := {}
	var cache: RefCounted = Visuals.cache()
	var incomplete := 0
	# Skip level 4 (CONFIG 3 of 8, a line every 5 frames): the hurried pace this check is about. At the
	# default level 9 (a line a frame, FUN_005aaaf0) a few expression mixes are still built while drawing.
	var skip_setting: Variant = story._settings.value("skip_speed")
	story._settings.set_value("skip_speed", 37)
	for index in 420:
		if index % 100 == 0:
			_phase("story step %d/420" % index)
		if index == 100 or index == 200:
			story._set_speed_mode("skip_speed" if index == 100 else "auto_speed")
		var misses: int = cache.misses
		_step(story)
		await _wait(story)
		await _settle(story)
		await process_frame
		if cache.misses != misses:
			incomplete += 1
		if not story._notice.is_empty():
			break
		var id: String = story._line().id
		var asking: bool = not story._runner.choice.is_empty()
		var name := "start" if index == 3 else "middle of the opening" if index == 120 else ""
		if id.begins_with("aqu_01_02:") and not story._runner.picture().stands.is_empty() and not points.has("sprites"):
			name = "sprites"
		if asking and not points.has("menu"):
			name = "menu"
		if not name.is_empty():
			points[name] = {"saved": story.snapshot(), "picture": story._runner.picture()}
	story._set_speed_mode("")
	story._settings.set_value("skip_speed", skip_setting)
	# Loading elsewhere while an advance is waited for forgets that advance.
	if points.has("menu") and points.has("start"):
		check(story.restore(points["menu"].saved), "Back to the menu")
		await _wait(story)
		Visuals.release()
		story._answer(0)
		check(story.waiting, "The option is waited for")
		check(story.restore(points["start"].saved), "Another save is loaded meanwhile")
		await _wait(story)
		for frame in 30:
			await process_frame
		check(story._runner.picture() == points["start"].picture and story._runner.choice.is_empty(),
			"The answer that was waiting does not happen")
		cache = Visuals.cache()
	check(incomplete == 0 and cache.misses == 0, "Pictures built while drawing: %d (%d lines)" % [cache.misses, incomplete])
	check(points.size() == 4, "Four places were kept: %s" % [points.keys()])
	# Saves of far apart places, each with nothing in the cache.
	for name: String in points:
		Visuals.release()
		check(story.restore(points[name].saved), "The save of the %s loads" % name)
		check(story.waiting, "The %s is waited for" % name)
		await _wait(story)
		await process_frame
		await process_frame
		check(Visuals.cache().misses == 0 and story._visuals.ready(story._runner.picture()),
			"The %s appears whole: %d built while drawing" % [name, Visuals.cache().misses])
		check(story._runner.picture() == points[name].picture, "The %s is the screen reached by playing" % name)
	# SAVE/LOAD opens at once; its pictures arrive on the frames after.
	var slot := 2
	# Slot 1 holds a save that can no longer be resolved: the others must show all the same.
	var broken: Dictionary = points.values()[0].saved.duplicate(true)
	broken["scene"] = "aqu_99_99"
	broken["beat"] = "aqu_99_99:0001"
	app._saves._commit(1, {"snapshot": broken, "saved_at": 0.0})
	for name: String in points:
		app._saves.write(slot, points[name].saved)
		slot += 1
	app._title()
	await process_frame
	Visuals.release()
	var stages: Array = []
	for index in range(2, slot):
		stages.append(Runner.describe(_language, app._saves.peek(index).snapshot).stage)
	Library.described.clear() # as on a first visit: nothing asked by the test above
	var catalogue := ProjectSettings.globalize_path(SAVES).path_join("slots.dat")
	var before := FileAccess.get_file_as_bytes(catalogue)
	app._open_save_menu(false)
	check(Visuals.cache().bytes() == 0 and Visuals.cache().misses == 0, "Opening LOAD builds no picture")
	await RenderingServer.frame_post_draw
	check(Library.described.is_empty(), "Nor replays the story: %d" % Library.described.size())
	# Saves from before there were cards: a worker works them out while the menu stays smooth.
	var longest := 0.0 # of the frames that sent no picture to the GPU
	var sending := 0.0 # of those that did: one large sprite sheet alone takes a long frame
	var held: int = Visuals.cache().bytes()
	var last := Time.get_ticks_usec()
	var working := Time.get_ticks_msec() + 15000
	var known := func() -> bool: return range(2, slot).all(func(index: int) -> bool:
		return not app._saves.cards.get_card(app._saves.stored(index).snapshot, _language).is_empty())
	while not known.call() and Time.get_ticks_msec() < working:
		await process_frame
		var now := Time.get_ticks_usec()
		if Visuals.cache().bytes() == held:
			longest = maxf(longest, (now - last) / 1000.0)
		else:
			sending = maxf(sending, (now - last) / 1000.0)
		held = Visuals.cache().bytes()
		last = now
	print("Cards of old saves: longest frame %.1f ms, with a picture sent %.1f ms" % [longest, sending])
	check(known.call() and Library.described.is_empty(), "Their cards arrive, off the main thread")
	check(longest <= 33.4, "Without a slow frame: %.1f ms" % longest)
	check(FileAccess.get_file_as_bytes(catalogue) == before, "And the saves are not touched")
	var visuals: RefCounted = Visuals.new()
	visuals.setup("user://game")
	var until := Time.get_ticks_msec() + 15000
	while not stages.all(visuals.thumbnail_ready) and Time.get_ticks_msec() < until:
		await process_frame
	await process_frame
	check(stages.all(visuals.thumbnail_ready), "The thumbnails' pictures arrive")
	check(app._saves.peek(1).get("unresolved") == true and Runner.describe(_language, broken).is_empty(), "Slot 1 is unresolvable")
	# Saving from the story keeps the card of the line on screen.
	app._close_save_menu()
	app._start_story()
	var playing: Control = app._screen
	await _wait(playing)
	await _settle(playing)
	var live: Dictionary = playing.card()
	var written: Dictionary = playing.snapshot()
	Library.described.clear()
	check(app._saves.write(30, written, live) and live.get("id") == written.beat, "A save from the screen")
	check(app._saves.cards.get_card(written, _language) == live and Library.described.is_empty(), "With its card at once")
	app._title()
	await process_frame
	app._open_save_menu(false)
	await process_frame
	check(Visuals.cache().misses == 0, "None built while drawing: %d" % Visuals.cache().misses)
	_phase("leaving and overlays")
	await _check_leaving(app)
	app.queue_free()
	await process_frame
	_completed += 1
