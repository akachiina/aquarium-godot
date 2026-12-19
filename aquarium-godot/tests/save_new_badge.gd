extends SceneTree
## Render the actual SAVE and LOAD menus at native size with disposable installed game data.
const Menu := preload("res://story/story_save_menu.gd")
const Cards := preload("res://story/story_save_cards.gd")
const Saves := preload("res://story/story_saves.gd")
const Runner := preload("res://story/story_runner.gd")
const Panels := preload("res://story/story_panels.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Settings := preload("res://config/settings.gd")
const Table := preload("res://config/button_table.gd")
const Localized := preload("res://presentation/localized_paths.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", note)


func _frame(port: SubViewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return port.get_texture().get_image()


func _ink(a: Image, b: Image, rect: Rect2i) -> Rect2i:
	var found := Rect2i()
	for y in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			if a.get_pixel(x, y) != b.get_pixel(x, y):
				var pixel := Rect2i(x, y, 1, 1)
				found = found.merge(pixel) if found.has_area() else pixel
	return found


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/manifest.json"):
		printerr("Requires a renderer and original installed data in a disposable profile")
		quit(2)
		return
	for lang: String in ["jp", "en"]:
		await _locale(lang)
	print("Save NEW: %d failures" % failures)
	quit(int(failures != 0))


func _locale(lang: String) -> void:
	var dir := "user://new-%s-%s" % [lang, OS.get_process_id()]
	var store := Saves.new(dir)
	var runner := Runner.new(lang)
	runner.start()
	var snap := runner.snapshot(true)
	var card := Runner.card_of(runner)
	check(store.write(1, snap, card), "write a real save")
	runner.advance()
	var second := runner.snapshot(true)
	check(store.write(2, second, Runner.card_of(runner)), "write a later save")
	check(store.move_slot(2, 1) and Saves.new(dir).newest_slot() == 1, "marker follows swap on disk")
	check(store.delete_slot(1) and Saves.new(dir).newest_slot() == 0 and store.stored(2).has("snapshot"),
		"deleting NEW clears it even if a different save remains")
	check(store.write(2, second, Runner.card_of(runner)), "overwrite selects the target")
	store.cards._failed[store.cards._key(second, lang)] = true
	store.toggle_lock(3)
	check(store.newest_slot() == 0 and Saves.new(dir).newest_slot() == 2,
		"temporary card failure cannot remove the persistent marker")
	store.cards.forget()
	var path := dir.path_join("slots.dat")
	var old := FileAccess.open(path, FileAccess.WRITE)
	old.store_var({1: {"snapshot": snap, "saved_at": 1.0}, 2: {"snapshot": second, "saved_at": 2.0}})
	old.close()
	var legacy := Saves.new(dir)
	var untouched := FileAccess.get_file_as_bytes(path)
	legacy.cards._failed[legacy.cards._key(second, lang)] = true
	check(legacy.newest_slot() == 1 and FileAccess.get_file_as_bytes(path) == untouched,
		"Legacy catalogue uses date order without rewriting saves")
	check(store.write(1, snap, card) and store.newest_slot() == 1, "save selected for display")
	var settings := Settings.new(dir.path_join("ui.cfg"))
	settings.set_values({"ui_language": lang, "menu_animation_speed": 50, "option_150": 150})
	var atlas := Panels.load_atlas("user://game", "save", lang)
	var rows: Array = Table.new().load_table(Localized.table("user://game", lang, "button.dat")).rows
	var font := ThemeDB.fallback_font
	var visuals := Visuals.new()
	visuals.setup("user://game")
	var cards := Cards.new(atlas, store, font, visuals, lang)
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var menu := Menu.new()
	viewport.add_child(menu)
	menu.size = viewport.size
	menu.hide()
	check(menu.setup("user://game", lang, rows, cards, settings, font), "menu adopts locale atlases")
	for save: bool in [true, false]:
		menu.hide()
		menu.open(save)
		menu.set_process(false)
		menu._select_page(0)
		for i in 48:
			menu._process(1.0/60.0)
		# Let the first saved thumbnail reach its drawable form before comparing badge pixels.
		for i in 12:
			await process_frame
		var top := await _frame(viewport)
		for i in 24:
			menu._process(1.0/60.0)
		var bottom := await _frame(viewport)
		settings.set_value("option_150", 151)
		for i in 8:
			menu._process(1.0/60.0)
		var off := await _frame(viewport)
		var grid := Rect2i(34, 186, 79, 55)
		var tab := Rect2i(350, 0, 165, 90)
		for rect: Rect2i in [grid, tab]:
			var hi := _ink(top, off, rect)
			var lo := _ink(bottom, off, rect)
			check(hi.size.x >= 55 and hi.size.y >= 16 and lo.position == hi.position + Vector2i(0, 8)
				and lo.size == hi.size, "%s/%s %s: two rendered badge extremes are 8 px apart: %s, %s" %
				[lang, save, rect, hi, lo])
		settings.set_value("option_150", 150)
		menu._select_page(1)
		for i in 12:
			menu._process(1.0/60.0)
		var away := await _frame(viewport)
		var clean := await _frame_without_overlay(menu, viewport)
		check(not _ink(away, clean, grid).has_area() and _ink(away, clean, tab).has_area(),
			"switching page hides the slot badge, not its tab")
		menu._select_page(0)
	store.cards.finish()
	viewport.free()
	visuals.let_go()
	Visuals.release()


func _frame_without_overlay(menu: Menu, viewport: SubViewport) -> Image:
	menu._tab_overlay.hide()
	var image := await _frame(viewport)
	menu._tab_overlay.show()
	return image
