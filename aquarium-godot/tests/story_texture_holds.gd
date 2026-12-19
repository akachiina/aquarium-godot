extends SceneTree
## Open a rendered Main with a disposable, installed profile. Returning to the title must
## keep the warmed CONFIG/LOAD assets, not the destroyed story canvases' pictures.

const MAIN := preload("res://app/main.tscn")
const Visuals := preload("res://story/story_visuals.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const TITLE := "res://title/title_screen.tscn"
const STORY := "res://story/story_screen.tscn"
const CONFIG := "res://config/config_screen.tscn"

var _failures := 0


func _initialize() -> void:
	await process_frame
	var settings := Settings.new()
	settings.set_value("ui_language", "jp")
	settings.set_value("option_245", 246) # the title command need not prompt in this disposable profile
	var app := MAIN.instantiate()
	app._saves = Saves.new("user://test-story-texture-holds")
	root.add_child(app)
	var boot_skipped := false
	var limit := Time.get_ticks_msec() + 15000
	while not _can_start(app) and Time.get_ticks_msec() < limit:
		if not boot_skipped and app._screen != null and app._screen.scene_file_path == "res://boot/boot_screen.tscn":
			app._screen._leave()
			boot_skipped = true
		await process_frame
	if not _check(_can_start(app), "Main reaches the interactive title with its warmed menus"):
		await _finish(app)
		return
	var warmed: Control = app._cached_save_menu
	app._start_story()
	var story: Control = app._screen
	if not _check(story.scene_file_path == STORY, "Title actually enters story"):
		await _finish(app)
		return
	if not await _until(story.settled):
		_check(false, "Story reaches a settled line")
		await _finish(app)
		return
	story._stage.complete()
	story._finish_line()
	_check(app._saves.write(1, story.snapshot(), story.card()), "First real scene is available in the LOAD grid")
	# Keep a crossfade and two other planes on screen so all three owner lifetimes are observable.
	# The first two backgrounds are used by aqu_01_01; the other two are real installed pictures.
	story.set_process(false)
	var stage = story._stage
	var view = story._view
	var renderer: Visuals = story.save_visuals()
	stage.background = _background(797)
	var previous: Dictionary = stage.picture()
	stage.background = _background(402)
	stage.transition = {"from": previous, "frames": 60, "elapsed": 30.0}
	stage._plane_stage(1).background = _background(714)
	stage._plane_stage(2).background = _background(689)
	view.refresh(story.size)
	var stage_ids := [view._old.get_instance_id(), view._new.get_instance_id()]
	var plane_one: int = view._planes_new._views[1].content.get_instance_id()
	var plane_two: int = view._planes_new._views[2].content.get_instance_id()
	var ids := stage_ids + [plane_one, plane_two]
	if not _check(await _until(func() -> bool: return ids.all(func(id: int) -> bool: return renderer._held.has(id))),
			"Both transition canvases and both additional planes rendered real textures"):
		await _finish(app)
		return
	var textures := _textures_on(renderer, ids)
	print("Story canvases (old, new, removed plane, remaining plane): ", ids,
		"; unique texture IDs / bytes: ", _sizes(textures))
	stage._planes.erase(1)
	view.refresh(story.size)
	await process_frame
	await process_frame
	_check(not is_instance_id_valid(plane_one), "First plane was destroyed while story remains open")
	_report("After dropping a plane", renderer, [plane_one], textures)
	_check(not renderer._held.has(plane_one), "A dropped plane must forget its dead canvas immediately")
	_check(renderer._held.has(plane_two), "Dropping one plane must keep the still-visible plane's textures")
	story.config_requested.emit()
	var config: Control = app._screen
	if not _check(config.scene_file_path == CONFIG, "Story opens the genuine CONFIG screen"):
		await _finish(app)
		return
	config.get_node("Load").pressed.emit()
	_check(app._save_menu == warmed and warmed._cards._visuals == renderer,
		"CONFIG→LOAD reuses the warmed menu and adopts this renderer")
	var has_thumbnail := func() -> bool:
		var pictures := warmed.find_child("SlotPictures", true, false)
		return pictures != null and pictures.get_child_count() > 0 and 			renderer._held.has(pictures.get_child(0).ink.get_instance_id())
	_check(await _until(has_thumbnail), "The real LOAD thumbnail renders with the shared renderer")
	warmed._close()
	_check(await _until(func() -> bool: return app._save_menu == null), "Closing LOAD restores CONFIG")
	config._back()
	_check(await _until(func() -> bool: return app._screen == story), "Closing CONFIG restores story")
	story.title_requested.emit()
	await process_frame
	await process_frame
	_check(app._screen.scene_file_path == TITLE and not is_instance_valid(story), "Title replaces and destroys story")
	_check(ids.all(func(id: int) -> bool: return not is_instance_id_valid(id)),
		"All measured story CanvasItems have been destroyed")
	_report("After returning to title", renderer, ids, textures)
	_check(not ids.any(func(id: int) -> bool: return renderer._held.has(id)), "Destroyed story canvases cannot stay in the menu renderer's holds")
	_check(textures.values().all(func(entry: Array) -> bool: return entry[0].get_ref() == null),
		"The title drops the old texture objects once their dead canvases no longer hold them")
	_check(app._cached_save_menu == warmed and warmed._cards._visuals == renderer,
		"Cleanup preserves the LOAD cache and its shared renderer")
	app._screen.continue_requested.emit()
	_check(app._save_menu == warmed and await _until(has_thumbnail),
		"Reopening the same LOAD menu from the title redraws the saved scene")
	await _finish(app)


func _background(row: int) -> Dictionary:
	return {"row": row, "x": 0, "y": 0, "zoom": 100, "gray": false}


func _textures_on(renderer: Visuals, ids: Array) -> Dictionary:
	var sizes := {}
	for entry: Dictionary in Visuals.cache()._kept.values():
		sizes[entry.texture.get_instance_id()] = entry.bytes
	var result := {}
	for id: int in ids:
		for texture: Texture2D in renderer._held[id].textures:
			var key := texture.get_instance_id()
			result[key] = [weakref(texture), int(sizes.get(key, 0))]
	return result


func _sizes(textures: Dictionary, alive_only := false) -> Dictionary:
	var values := {}
	for id: int in textures:
		if not alive_only or textures[id][0].get_ref() != null:
			values[id] = textures[id][1]
	return values


func _report(label: String, renderer: Visuals, ids: Array, textures: Dictionary) -> void:
	var dead_ids := ids.filter(func(id: int) -> bool:
		return not is_instance_id_valid(id) and renderer._held.has(id))
	var alive := _sizes(textures, true)
	var bytes := 0
	for count: int in alive.values():
		bytes += count
	print("%s: dead canvas IDs still held %s; original texture IDs alive %s (%d bytes)"
		% [label, dead_ids, alive, bytes])


func _can_start(app: Control) -> bool:
	return app._screen != null and app._screen.scene_file_path == TITLE and not app._screen._buttons_by_order[0].disabled


func _until(done: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while not done.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return done.call()


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		push_error(message)
	return condition


func _finish(app: Control) -> void:
	app.queue_free()
	await process_frame
	if _failures == 0:
		print("Story texture lifetimes and cached LOAD checks passed")
	quit(1 if _failures else 0)
