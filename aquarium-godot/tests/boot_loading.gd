extends SceneTree
## Start-up and loading as the player meets them: the screens are ready when the title accepts, and
## NOW LOADING follows CONFIG's "Loading Indicator" (button.dat rows 158 Show and 159 Hide).
## Rendered run with the installed test profile.

const SAVES := "user://test-boot-saves"
const TITLE := "res://title/title_screen.tscn"

class BootMenuProbe extends "res://app/main.gd":
	var on_menu_built: Callable

	func _create_save_menu(language: String) -> SaveMenu:
		var menu := super._create_save_menu(language)
		if menu != null:
			on_menu_built.call_deferred(weakref(menu))
		return menu

var _failures := 0
var _completed := 0
var _settings: RefCounted
var Assets: GDScript
var Visuals: GDScript


func _initialize() -> void:
	await process_frame
	Assets = load("res://presentation/game_assets.gd")
	Visuals = load("res://story/story_visuals.gd")
	_settings = load("res://config/settings.gd").new()
	_settings.set_value("ui_language", "jp")
	var before: Variant = _settings.value("option_158", 158)
	for file: String in ["slots.dat", "cards.dat"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVES).path_join(file))
	await _check_exit_before_save_menu_draw()
	await _check_start(159)
	await _check_start(158)
	_settings.set_value("option_158", before)
	check(_completed == 2, "A check stopped before its end (%d of 2 finished)" % _completed)
	if _failures == 0:
		print("Boot and loading checks passed")
	quit(1 if _failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _until(done: Callable, seconds := 20.0) -> void:
	var limit := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < limit:
		await process_frame


## What covers the screen while the game loads: "screen" for NOW LOADING, "black", or "".
func _cover(node: Node) -> String:
	if node.find_child("LoadingScreen", true, false) != null:
		return "screen"
	return "black" if node.find_child("LoadingBlank", true, false) != null else ""


func _check_exit_before_save_menu_draw() -> void:
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var menus: Array[WeakRef] = []
	var app: Control = load("res://app/main.tscn").instantiate()
	# Replacing the script also replaces its still-unparented Preparation node.
	app.get("_preparation").free()
	app.set_script(BootMenuProbe)
	app.set("on_menu_built", func(reference: WeakRef) -> void:
		var menu: Control = reference.get_ref()
		check(menu.get_parent() == null, "Closing while the SAVE/LOAD screen is between creation and drawing")
		menus.append(reference)
		app.free())
	root.add_child(app)
	await _until(func() -> bool: return not menus.is_empty())
	check(not menus.is_empty(), "Reached SAVE/LOAD warm-up")
	if menus.is_empty():
		app.queue_free()
		await process_frame
		return
	# Let queued deletion of controls from the boot screens finish before measuring.
	await process_frame
	await process_frame
	var menu: Control = menus[0].get_ref()
	var orphan_delta := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans
	check(menu == null and orphan_delta == 0, "Closing during SAVE/LOAD construction leaves %d orphan nodes" % orphan_delta)
	print("Closing before the first SAVE/LOAD draw: %d orphan nodes" % orphan_delta)
	if menu != null:
		menu.free()


func _check_start(option: int) -> void:
	var shown := option == 158
	var word := "Show" if shown else "Hide"
	_settings.set_value("option_158", option)
	Visuals.release()
	Assets.release()
	var app: Control = load("res://app/main.tscn").instantiate()
	app._saves = load("res://story/story_saves.gd").new(SAVES)
	root.add_child(app)
	var covers := {}
	var skipped := false
	var limit := Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < limit:
		var screen: Control = app._screen
		if screen != null and screen.scene_file_path == TITLE and not screen._buttons_by_order[0].disabled:
			break
		if not _cover(app).is_empty():
			covers[_cover(app)] = true
		if not skipped and screen != null and screen.scene_file_path == "res://boot/boot_screen.tscn":
			screen._leave()
			skipped = true
		await process_frame
	check(covers.keys() == (["screen"] if shown else ["black"]), "%s: start-up covered by %s" % [word, covers.keys()])

	# The title accepts: CONFIG, LOAD and the history are ready, with nothing left to build.
	var built: int = Assets.built
	var misses: int = Visuals.cache().misses
	app._config()
	await process_frame
	await process_frame
	check(app._screen.scene_file_path == "res://config/config_screen.tscn" and Assets.built == built,
		"%s: CONFIG was ready: %d pictures made on opening it" % [word, Assets.built - built])
	app._close_config()
	var warmed_menu: Control = app._cached_save_menu
	app._open_save_menu(false)
	await process_frame
	await process_frame
	check(warmed_menu != null and app._save_menu == warmed_menu and Assets.built == built,
		"%s: LOAD was ready: %d pictures made on opening it" % [word, Assets.built - built])
	app._close_save_menu()
	app._start_story()
	var story: Control = app._screen
	await _until(story.settled)
	built = Assets.built
	story._open_backlog()
	await process_frame
	await process_frame
	check(Assets.built == built and Visuals.cache().misses == misses,
		"%s: the history was ready: %d pictures made" % [word, Assets.built - built])
	story.get_node("Backlog").hide()

	# Loading a save: the screen darkens, NOW LOADING shows a moment (or black), the save comes out of black.
	story._stage.complete()
	story._finish_line()
	var saved: Dictionary = story.snapshot()
	var line: String = story.current_text()
	check(app._saves.write(1, saved, story.card()), "A save to load")
	for index in 3:
		await _until(story.settled)
		story._stage.complete()
		story._finish_line()
		story._advance()
		await process_frame
	await _until(story.settled)
	check(story.current_text() != line, "The story moved on")
	app._open_save_menu(false)
	await process_frame
	check(app._save_menu == warmed_menu, "%s: reuses the same prewarmed LOAD screen" % word)
	app._load_overlay_slot(saved)
	var seen: Array = []
	var darkest := [0.0] # an array, as a lambda keeps its own copy of a number
	var began := Time.get_ticks_msec()
	await _until(func() -> bool:
		var transition: Node = app.find_child("LoadTransition", false, false)
		if transition == null:
			return not seen.is_empty()
		var step: String = _cover(transition)
		if step.is_empty():
			step = "dark" if transition.darkness() >= 1.0 else ("darkening" if not seen.has("screen")
				and not seen.has("black") else "revealing")
		if seen.is_empty() or seen.back() != step:
			seen.append(step)
		darkest[0] = maxf(darkest[0], transition.darkness())
		return false)
	var seconds := (Time.get_ticks_msec() - began) / 1000.0
	var middle := "screen" if shown else "black"
	check(seen.has(middle) and seen.find("darkening") >= 0 and seen.find("darkening") < seen.find(middle)
		and seen.back() == "revealing", "%s: darkens, %s, comes back: %s" % [word, middle, seen])
	check(shown or not seen.has("screen"), "Hide never shows NOW LOADING")
	check(darkest[0] >= 1.0 and seconds >= 0.7 and seconds < 3.0, "%s: in about the original's time: %.2f s" % [word, seconds])
	check(app._screen == story and story.current_text() == line and story.settled(), "%s: the save is on screen" % word)
	check(story.is_processing_input(), "%s: and takes input again" % word)
	app.queue_free()
	await process_frame
	_completed += 1
