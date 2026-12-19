extends SceneTree
## Count actual atlas redraws and compare settled JP/EN SAVE/LOAD pixels.
const Menu := preload("res://story/story_save_menu.gd")
const Cards := preload("res://story/story_save_cards.gd")
const Saves := preload("res://story/story_saves.gd")
const Panels := preload("res://story/story_panels.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Settings := preload("res://config/settings.gd")
const Table := preload("res://config/button_table.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const FRAMES := 90

var tab_draws := 0
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/manifest.json"):
		printerr("Requires a renderer and installed game.")
		quit(2)
		return
	for locale: String in ["jp", "en"]:
		await _menu(locale)
	quit(int(failed))


func _menu(locale: String) -> void:
	var path := "user://save-idle-%d-%s" % [OS.get_process_id(), locale]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path))
	var prefs := Settings.new(path.path_join("settings.cfg"))
	prefs.set_values({"ui_language": locale, "menu_animation_speed": 50, "option_150": 151})
	var rows: Array = Table.new().load_table(Localized.table("user://game", locale, "button.dat")).rows
	var atlas := Panels.load_atlas("user://game", "save", locale)
	var visuals := Visuals.new()
	visuals.setup("user://game")
	var store := Saves.new(path)
	var font := ThemeDB.fallback_font
	var cards := Cards.new(atlas, store, font, visuals, locale)
	var port := SubViewport.new()
	port.size = Vector2i(1920, 1080)
	port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(port)
	var menu := Menu.new()
	port.add_child(menu)
	menu.size = Vector2(1920, 1080)
	menu.hide()
	if not menu.setup("user://game", locale, rows, cards, prefs, font):
		failed = true
		port.free()
		return
	var tabs: Array = menu.get("_tab_buttons")
	if tabs.is_empty():
		failed = true
		port.free()
		return
	for tab: Control in tabs:
		tab.draw.connect(func() -> void: tab_draws += 1)
	for save: bool in [true, false]:
		menu.hide()
		menu.open(save)
		menu._select_page(0)
		menu.set_process(false)
		for i in 70:
			menu._process(1.0 / 60)
		for i in 3:
			await _render()
		var before := port.get_texture().get_image()
		tab_draws = 0
		var elapsed_ticks: Array[int] = []
		for i in FRAMES:
			var start := Time.get_ticks_usec()
			menu._process(1.0 / 60)
			await _render()
			elapsed_ticks.append(Time.get_ticks_usec() - start)
		elapsed_ticks.sort()
		var stable := before.get_data() == port.get_texture().get_image().get_data()
		var median_ms := elapsed_ticks[FRAMES / 2] / 1000.0
		var p95_ms := elapsed_ticks[ceili(FRAMES * 0.95) - 1] / 1000.0
		print("save_idle locale=%s save=%s redraws=%d/%dframes stable_pixels=%s p50_ms=%.3f p95_ms=%.3f" %
			[locale, save, tab_draws, FRAMES, stable, median_ms, p95_ms])
		var idle_draws := tab_draws
		menu._select_page(1)
		menu._process(1.0 / 60)
		await _render()
		var page_changed := before.get_data() != port.get_texture().get_image().get_data()
		failed = failed or not stable or idle_draws != 0 or tab_draws <= idle_draws or not page_changed
	store.cards.finish()
	port.free()
	visuals.let_go()
	Visuals.release()


func _render() -> void:
	await process_frame
	await RenderingServer.frame_post_draw
