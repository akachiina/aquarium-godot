extends Control

const SystemCommands := preload("res://presentation/system_commands.gd")
const PanicCover := preload("res://presentation/panic_cover.gd")
const Installer := preload("res://installation/game_installer.gd")
const StoryImporter := preload("res://installation/story_importer.gd")
const InstallScreen := preload("res://installation/install_screen.tscn")
const BootScreen := preload("res://boot/boot_screen.tscn")
const LoadingScreen := preload("res://presentation/loading_screen.gd")
const TitleScreen := preload("res://title/title_screen.tscn")
const ConfigScreen := preload("res://config/config_screen.tscn")
const StoryScreen := preload("res://story/story_screen.tscn")
const StoryScript := preload("res://story/story_screen.gd")
const StorySaves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")
const SaveMenu := preload("res://story/story_save_menu.gd")
const SaveCards := preload("res://story/story_save_cards.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const ExtraScreen := preload("res://extra/extra_screen.gd")
const StoryVisuals := preload("res://story/story_visuals.gd")
const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const ButtonTable := preload("res://config/button_table.gd")
const Panels := preload("res://story/story_panels.gd")
const ConfigLayout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const SpritePages := preload("res://presentation/sprite_pages.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const Preparation := preload("res://presentation/preparation.gd")
const Limits := preload("res://presentation/resource_limits.gd")
const LoadTransition := preload("res://presentation/load_transition.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const Stage := preload("res://story/story_stage.gd")
const GAME_ROOT := "user://game"

var _screen: Control
var _config_parent: Control
var _assets := Assets.new(GAME_ROOT)
var _settings: Settings
var _saves: StorySaves
var _progress := Progress.open() # unlocks and read text, apart from the saves
var _config_layout: ConfigLayout
var _config_language := ""
var _cached_config: Control
var _cached_config_language := ""
var _preparation := Preparation.new()
var _story_shown := false # coming back to the title from the story drops what it showed
var _cursor_atlas: SpritePages
var _save_menu: SaveMenu
var _cached_save_menu: SaveMenu
var _cached_save_language := ""
var _menu_visuals: StoryVisuals
var _overlay_had_input := false
var _overlay_had_unhandled_input := false
var _last_fullscreen := 177 # what "switch display mode" goes back to
var _suspended := false # the game is closing through Suspend: that save is the one that counts
var _story_task := -1 # the conversion of the story data, when one is running
var _stop_story_task := false # asked of that task when the game closes


func _ready() -> void:
	InputEvents.map_controller()
	_settings = Settings.new()
	if _saves == null:
		_saves = StorySaves.new()
	add_child(_preparation)
	_settings.apply_display(get_window())
	_apply_cache_size()
	_settings.changed.connect(_on_setting_changed)
	get_window().focus_entered.connect(_on_focus.bind(true))
	get_window().focus_exited.connect(_on_focus.bind(false))
	if Installer.is_installed(GAME_ROOT):
		_boot()
	else:
		_setup()


func _setup(message: String = "") -> void:
	if not FileAccess.file_exists("user://settings.cfg") and OS.get_locale_language() == "ja":
		_settings.set_value("ui_language", "jp") # first run: the system's language
	var screen := InstallScreen.instantiate()
	screen.setup(GAME_ROOT, message, str(_settings.value("ui_language")))
	screen.installed.connect(_boot)
	screen.language_changed.connect(func(code: String) -> void: _settings.set_value("ui_language", code))
	_show(screen)


func _boot() -> void:
	Library.invalidate_cache() # An install or repair may just have replaced the scripts.
	_apply_cursor()
	_prepare_story_data()
	var cover := _loading_cover()
	_show(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var language := str(_settings.value("ui_language"))
	_prepare_interface(language)
	while not _preparation.done(Preparation.Tier.ESSENTIAL):
		await get_tree().process_frame
		if _screen != cover:
			return
	await _build_menus(language)
	if _screen != cover:
		return
	var screen := BootScreen.instantiate()
	screen.setup(_assets, int(_settings.value("system_voice_enabled")) == 545)
	screen.finished.connect(_first_screen)
	_show(screen)


## After an update that changes the story data, it is converted again while the game goes on: a scene
## reached before its turn is converted then, as before.
func _prepare_story_data() -> void:
	if _story_task >= 0 or StoryImporter.prepared():
		return
	_story_task = WorkerThreadPool.add_task(func() -> void:
		var result: Dictionary = StoryImporter.ensure_all(GAME_ROOT, Callable(), [],
			func() -> bool: return _stop_story_task)
		for entry: Dictionary in result.skipped:
			push_warning("Story data not prepared: %s (%s): %s" % [entry.scene, entry.language, entry.error]), false)


## NOW LOADING, or plain black when CONFIG's "Loading Indicator" is on Hide (button.dat rows 158 and 159).
func _loading_cover() -> Control:
	if int(_settings.value("option_158", 158)) != 159:
		var loading := LoadingScreen.new()
		if loading.setup(GAME_ROOT):
			return loading
		loading.free()
	var black := ColorRect.new()
	black.name = "LoadingBlank"
	black.color = Color.BLACK
	return black


## What the title, CONFIG, SAVE/LOAD and the story's interface draw, and the first script: ready before
## the title accepts.
func _prepare_interface(language: String) -> void:
	_preparation.add(Preparation.Tier.ESSENTIAL, "script", Library.read.bind(language, Library.FIRST_SCENE),
		func(opening: Dictionary) -> void: Library.adopt(language, opening))
	var names: Array = []
	for id: String in ["boot.publisher", "title.overlay", "title.logo", "title.buttons.normal",
			"title.buttons.highlighted"]:
		names.append(Assets.PATHS[id])
	names.append_array(ConfigLayout.pictures(GAME_ROOT, language))
	names.append_array(StoryScript.pictures(GAME_ROOT, language))
	for picture: String in names:
		if not Assets.holds(picture) and ImageSource.has(picture):
			_preparation.add(Preparation.Tier.ESSENTIAL, "picture:" + picture,
				ImageSource.image.bind(picture), func(image: Image) -> void: Assets.keep(picture, image))


## Builds CONFIG and SAVE/LOAD and draws each once behind the loading cover, so that opening them
## later costs no more than showing them. One step a frame.
func _build_menus(language: String) -> void:
	var layout := ConfigLayout.new()
	if _config_layout == null and layout.load_assets(GAME_ROOT, language):
		_config_layout = layout
		_config_language = language
	await get_tree().process_frame
	if _config_layout != null and not is_instance_valid(_cached_config):
		var config := _create_config(language, false, false, false)
		config.silent = true
		await _draw_once(config)
		var warming := WorkerThreadPool.add_task(config.warm_text())
		while not WorkerThreadPool.is_task_completed(warming):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_task_completion(warming)
		config.show_font_name(true)
		await _draw_once(config)
		config.show_font_name(false)
	if not is_instance_valid(_cached_save_menu):
		var menu := _create_save_menu(language)
		await get_tree().process_frame
		if menu != null:
			_cached_save_menu = menu
			_cached_save_language = language
			menu.open(false)
			await _draw_once(menu)
			if is_instance_valid(menu):
				menu.hide()


func _draw_once(screen: Control) -> void:
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.set_process_input(false)
	move_child(screen, 0)
	await get_tree().process_frame
	screen.set_process_input(true)
	remove_child(screen)


## What is likely to come next: the first pictures of the story (when it has not just been left), then
## the cards of saves that have none.
func _prepare_ahead(language: String, opening: bool) -> void:
	_preparation.cancel("lang:")
	if opening:
		_preparation.add(Preparation.Tier.SOON, "lang:opening", Library.read.bind(language, Library.FIRST_SCENE),
			_prepare_opening.bind(language))
	for slot in range(1, StorySaves.TOTAL_SLOTS + 1):
		var snapshot: Dictionary = _saves.stored(slot).get("snapshot", {})
		if not snapshot.is_empty() and _saves.cards.get_card(snapshot, language).is_empty():
			_saves.cards.request(snapshot, language)


func _prepare_opening(opening: Dictionary, language: String) -> void:
	Library.adopt(language, opening)
	if not opening.get("ok", false):
		return
	var step := Runner.new(language).start()
	if _menu_visuals == null:
		_menu_visuals = StoryVisuals.new()
	if step.kind != "line" or not _menu_visuals.setup(GAME_ROOT):
		return
	for picture: Dictionary in Runner.pictures_of(Stage.new().state(), step.cues + step.line.after):
		_menu_visuals.request(picture)


func _title() -> void:
	_progress.flush()
	if _screen != null and _screen.scene_file_path == TitleScreen.resource_path:
		_screen.set_config_overlay(false)
		return
	var screen := TitleScreen.instantiate()
	screen.cleared = _progress.system_flag(Progress.CLEAR_FLAG) == 1
	if not screen.setup(_assets, _settings):
		screen.free()
		_setup("Could not open the title assets. Select the original folder to repair them.")
		return
	screen.config_requested.connect(_config)
	screen.start_requested.connect(_start_story)
	screen.extra_requested.connect(func() -> void: _start_story({}, Library.EXTRA_SCENE))
	screen.continue_requested.connect(_continue_story)
	screen.bonus_requested.connect(_extra)
	_show(screen)
	var language := str(_settings.value("ui_language"))
	if _story_shown:
		_let_go(language)
	_prepare_ahead(language, not _story_shown)
	_story_shown = false
	Assets.prefetch(ExtraScreen.pictures(GAME_ROOT, language))


## Back at the title, what only the story and its menus were showing is dropped.
func _let_go(language: String) -> void:
	if _menu_visuals != null:
		_menu_visuals.let_go()
	StoryVisuals.cache().pin([])
	StoryVisuals.cache().release_unpinned()
	# The menus stay built with their pictures. The story's own are only decoded again, for the next time.
	var kept: Array = ConfigLayout.pictures(GAME_ROOT, language) + ["system/loadbase", "system/savebase",
		"system/helpchip"]
	for id: String in Assets.PATHS:
		kept.append(Assets.PATHS[id])
	Assets.release(kept)
	Assets.prefetch(StoryScript.pictures(GAME_ROOT, language))


func _config(speak_on_entry: bool = true) -> void:
	var old_screen := _screen
	var shared_bars_visible: bool = old_screen != null and old_screen.scene_file_path == StoryScreen.resource_path \
		and old_screen.save_menu_visible()
	var language := str(_settings.value("ui_language"))
	if _config_layout == null or _config_language != language:
		var layout := ConfigLayout.new()
		if not layout.load_assets(GAME_ROOT, language):
			if speak_on_entry and _screen.scene_file_path == TitleScreen.resource_path:
				_screen.show_message("Could not load the original CONFIG files.")
			else:
				push_warning("Could not load the selected CONFIG language: " + language)
			return
		_config_layout = layout
		_config_language = language
	if old_screen != null and old_screen.scene_file_path == ConfigScreen.resource_path:
		remove_child(old_screen)
		old_screen.queue_free()
		if _cached_config == old_screen:
			_cached_config = null
		_screen = null
	elif old_screen != null:
		_config_parent = old_screen
		if old_screen.scene_file_path == StoryScreen.resource_path:
			old_screen.set_process_input(false)
			old_screen.set_config_overlay(true)
	var can_save := _config_parent != null and _config_parent.scene_file_path == StoryScreen.resource_path
	if is_instance_valid(_cached_config) and _cached_config_language != language:
		_cached_config.free()
		_cached_config = null
	var reuse := is_instance_valid(_cached_config)
	var screen: Control = _cached_config if reuse \
		else _create_config(language, speak_on_entry, can_save, shared_bars_visible)
	add_child(screen)
	if reuse:
		screen.reopen(speak_on_entry, can_save, shared_bars_visible)
	if _screen != null and _screen.scene_file_path == TitleScreen.resource_path:
		_screen.set_config_overlay(true)
	_screen = screen


func _create_config(language: String, speak_on_entry: bool, can_save: bool, shared_bars_visible: bool) -> Control:
	var screen := ConfigScreen.instantiate()
	screen.setup(_config_layout, _assets, _settings, speak_on_entry, can_save, shared_bars_visible)
	screen.closed.connect(_close_config)
	screen.save_menu_requested.connect(_open_save_menu)
	_cached_config = screen
	_cached_config_language = language
	return screen


func _start_story(saved := {}, first := "") -> void:
	var language := str(_settings.value("ui_language"))
	var screen := StoryScreen.instantiate()
	screen.first_scene = first if not first.is_empty() else Library.FIRST_SCENE
	if not screen.setup(_assets, _settings, language, _saves):
		screen.free()
		_screen.cancel_start()
		_screen.show_message("Could not load the original story.\n" + Library.last_error)
		return
	screen.progress = _progress
	screen.config_requested.connect(_config)
	screen.title_requested.connect(_return_to_title)
	screen.story_ended.connect(_title)
	screen.slot_requested.connect(_story_slot_action)
	screen.quick_requested.connect(_quick)
	screen.suspend_requested.connect(_suspend)
	screen.system_requested.connect(_system_command.bind(screen))
	if _config_layout != null:
		screen.key_defaults = _config_layout.keyboard_defaults
	_show(screen)
	_story_shown = true
	if not saved.is_empty():
		screen.restore(saved)


## BONUS: the EXTRA MENU over what the player has unlocked. Closing it is the way back to the title.
func _extra() -> void:
	var screen := ExtraScreen.new()
	if not screen.setup(GAME_ROOT, str(_settings.value("ui_language")), _progress, _settings):
		screen.free()
		_screen.show_message("Could not open the original BONUS data.")
		return
	screen.closed.connect(_title)
	_show(screen)
	_story_shown = true # its pictures are let go of on the way back, like the story's


func _continue_story() -> void:
	_open_save_menu(false)


func _open_save_menu(save: bool) -> void:
	if is_instance_valid(_save_menu):
		return
	var language := str(_settings.value("ui_language"))
	if is_instance_valid(_cached_save_menu) and _cached_save_language != language:
		_cached_save_menu.free()
		_cached_save_menu = null
	var menu := _cached_save_menu
	if menu == null:
		menu = _create_save_menu(language)
		if menu == null:
			return
		_cached_save_menu = menu
		_cached_save_language = language
	if _config_parent != null and _config_parent.scene_file_path == StoryScreen.resource_path:
		var bundle = _config_parent.save_menu_assets()
		if bundle.language == language:
			if not menu.adopt_shared_assets(bundle):
				push_warning("Could not reuse the story SAVE/LOAD assets.")
				return
		else:
			menu.set_visuals(_config_parent.save_visuals())
	_save_menu = menu
	menu.can_save = _config_parent != null and _config_parent.scene_file_path == StoryScreen.resource_path
	if _screen.scene_file_path == TitleScreen.resource_path:
		_screen.set_config_overlay(true)
	else:
		_overlay_had_input = _screen.is_processing_input()
		_overlay_had_unhandled_input = _screen.is_processing_unhandled_input()
		if _screen.has_method("set_save_menu_overlay"):
			_screen.set_save_menu_overlay(true)
		_screen.set_process_input(false)
		_screen.set_process_unhandled_input(false)
	add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.open(save, _screen.scene_file_path == ConfigScreen.resource_path)


func _create_save_menu(language: String) -> SaveMenu:
	if _config_parent != null and _config_parent.scene_file_path == StoryScreen.resource_path:
		var bundle = _config_parent.save_menu_assets()
		if bundle.language == language:
			var shared_menu := SaveMenu.new()
			if not shared_menu.setup_from_assets(bundle):
				shared_menu.free()
				return null
			_connect_save_menu(shared_menu)
			return shared_menu
	var rows := ButtonTable.new().load_table(Localized.table(GAME_ROOT, language, "button.dat"))
	var atlas := Panels.load_atlas(GAME_ROOT, "save", language)
	if _menu_visuals == null:
		_menu_visuals = StoryVisuals.new()
	var visuals := _menu_visuals
	if _config_parent != null and _config_parent.scene_file_path == StoryScreen.resource_path:
		visuals = _config_parent.save_visuals()
	var font := UiFont.menu_font(GAME_ROOT)
	if not rows.ok or atlas == null or not Library.scene(language, Library.FIRST_SCENE).ok \
			or (visuals == _menu_visuals and not visuals.setup(GAME_ROOT)) or font == null:
		push_warning("Could not open the original SAVE/LOAD assets.")
		return null
	var menu := SaveMenu.new()
	var cards := SaveCards.new(atlas, _saves, font, visuals, language)
	if not menu.setup(GAME_ROOT, language, rows.rows, cards, _settings, font) \
			or not menu.setup_confirmation(GAME_ROOT, language):
		menu.free()
		return null
	_connect_save_menu(menu)
	return menu


func _connect_save_menu(menu: SaveMenu) -> void:
	menu.name = "SaveMenu"
	menu.hide()
	menu.standalone = true
	menu.closed.connect(_close_save_menu)
	menu.slot_requested.connect(_overlay_slot_action)
	menu.lock_requested.connect(_saves.toggle_lock)
	menu.system_requested.connect(_save_menu_system)


func _close_save_menu() -> void:
	_save_menu.hide()
	remove_child(_save_menu)
	_save_menu = null
	if _screen.scene_file_path == TitleScreen.resource_path:
		_screen.set_config_overlay(false)
	else:
		_screen.show()
		if _screen.has_method("set_save_menu_overlay"):
			_screen.set_save_menu_overlay(false)
		_screen.set_process_input(_overlay_had_input)
		_screen.set_process_unhandled_input(_overlay_had_unhandled_input)


func _overlay_slot_action(slot: int, save: bool) -> void:
	var entry := _saves.peek(slot)
	if save and _save_menu.can_save and not entry.get("locked", false):
		_save_menu.confirm_slot(true, func():
			_write_slot(slot, _config_parent)
			_save_menu.queue_redraw())
	elif not save and entry.has("snapshot"):
		_save_menu.confirm_slot(false, _load_overlay_slot.bind(entry.snapshot))


func _load_overlay_slot(snapshot: Dictionary) -> void:
	_load(func() -> void:
		var story := _story_screen()
		if story != null:
			story.autosave("load")
		_close_save_menu()
		if _screen.scene_file_path == ConfigScreen.resource_path:
			_close_config()
		if _screen.scene_file_path == StoryScreen.resource_path:
			_screen.refresh_save_ui(_screen.restore(snapshot))
		else:
			_start_story(snapshot))


## Loads behind the original's transition (see load_transition.gd). One load at a time.
func _load(apply: Callable) -> void:
	if has_node("LoadTransition"):
		return
	var transition := LoadTransition.new()
	add_child(transition)
	var settled := func() -> bool:
		return _screen == null or _screen.scene_file_path != StoryScreen.resource_path or _screen.settled()
	transition.run(apply, settled, _loading_cover())


func _save_menu_system(sequence: int) -> void:
	match sequence:
		2:
			if is_instance_valid(_save_menu):
				_save_menu.fade_out(_open_config_from_save_menu)
			else:
				_open_config_from_save_menu()
		3:
			var leave := _save_menu.leave.bind(_leave_save_menu_for_title)
			if _save_menu.can_save:
				_save_menu.confirm_action(12, "option_245", 245, leave)
			else:
				leave.call()
		4:
			_save_menu.confirm_action(13, "confirm_exit", 243, get_tree().quit)


func _open_config_from_save_menu() -> void:
	_close_save_menu()
	if _screen.scene_file_path != ConfigScreen.resource_path:
		_config()


func _leave_save_menu_for_title() -> void:
	_close_save_menu()
	if _screen.scene_file_path == ConfigScreen.resource_path:
		_close_config()
	if _screen.scene_file_path != TitleScreen.resource_path:
		_title()


func _story_slot_action(slot: int, save: bool, edge: bool) -> void:
	var entry := _saves.peek(slot)
	if save:
		if entry.get("locked", false):
			return
		var option := 225 if edge else 217
		_screen.confirm_action(0, "option_%d" % option, option, func():
			_write_slot(slot, _screen)
			_screen.refresh_save_ui(false))
	else:
		if entry.has("snapshot"):
			var option := 227 if edge else 219
			_screen.confirm_action(1, "option_%d" % option, option, func():
				_load(func():
					_screen.autosave("load")
					_screen.refresh_save_ui(_screen.restore(entry.snapshot))))


## Writes a save slot. The save it replaces is first copied to the newest Auto slot when CONFIG asks for that.
func _write_slot(slot: int, story: Control) -> void:
	if StorySaves.wants(_settings, "overwrite") and _saves.stored(slot).has("snapshot"):
		_saves.autosave_copy(slot)
	if not _saves.write(slot, story.snapshot(), story.card()):
		push_warning("Could not write save slot %d" % slot)


## The story the player is in: the screen itself, or the one CONFIG or SAVE/LOAD lies over.
func _story_screen() -> Control:
	for candidate: Control in [_screen, _config_parent]:
		if is_instance_valid(candidate) and candidate.scene_file_path == StoryScreen.resource_path:
			return candidate
	return null


## Quicksave and Quickload, asked by their shortcuts: the 12 slots of the Quicksave tab, newest first.
func _quick(save: bool) -> void:
	var story := _story_screen()
	if story == null or story != _screen:
		return
	if save:
		story.confirm_action(2, "option_221", 221, func() -> void:
			if not _saves.quicksave(story.snapshot(), story.card()):
				push_warning("Could not quicksave")
			story.refresh_save_ui(false))
		return
	var slot := _saves.newest_in(StorySaves.QUICK_FIRST, StorySaves.QUICK_COUNT)
	var entry := _saves.peek(slot) if slot > 0 else {}
	if entry.has("snapshot"):
		story.confirm_action(3, "option_223", 223, func() -> void:
			_load(func() -> void:
				story.autosave("load")
				story.refresh_save_ui(story.restore(entry.snapshot))))


## The commands about the window and the machine (CONFIG's list): 17 minimise, 18 Panic Mode, 20 exit,
## 21 switch display mode, 26 screenshot, 27 Fast Mode (held).
func _system_command(command: int, pressed: bool, story: Control) -> void:
	match command:
		17:
			if DisplayServer.get_name() != "headless":
				get_window().mode = Window.MODE_MINIMIZED
		18:
			_panic()
		20:
			story.confirm_action(13, "confirm_exit", 243, get_tree().quit)
		21:
			var mode := int(_settings.value("window_mode"))
			if mode == 178:
				_settings.set_value("window_mode", _last_fullscreen)
			else:
				_last_fullscreen = mode
				_settings.set_value("window_mode", 178)
		26:
			SystemCommands.screenshot(get_viewport())
		27:
			SystemCommands.fast_mode(pressed)


func _panic() -> void:
	if get_node_or_null("PanicCover") != null:
		return
	var cover := PanicCover.new()
	cover.name = "PanicCover"
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	cover.dismissed.connect(func() -> void:
		cover.queue_free()
		_settings.set_focused(get_window().has_focus())) # puts the master bus back as CONFIG says
	add_child(cover)


## Suspend: saves where the story is and exits; the next launch resumes from it.
func _suspend() -> void:
	var story := _story_screen()
	if story == null or story != _screen:
		return
	story.confirm_action(14, "option_241", 241, func() -> void:
		if _saves.suspend(story.snapshot()):
			_suspended = true
			get_tree().quit()
		else:
			push_warning("Could not suspend"))


## The first screen after the boot movie: the title, or where the player left off. A suspended game resumes at once
## and its file is deleted; CONFIG's Autoload (row 189) loads the latest save instead.
func _first_screen() -> void:
	_title()
	var saved := _saves.suspended()
	if not saved.is_empty() and not Runner.describe("", saved).is_empty():
		_saves.clear_suspend()
		_start_story(saved)
	elif int(_settings.value("option_189", 190)) == 189:
		var entry := _saves.peek(_saves.newest_slot())
		if entry.has("snapshot"):
			_start_story(entry.snapshot)


func _return_to_title() -> void:
	_screen.confirm_action(12, "option_245", 245, _title)


func _close_config() -> void:
	remove_child(_screen)
	_screen = _config_parent
	_config_parent = null
	if _screen != null and _screen.scene_file_path == TitleScreen.resource_path:
		_screen.set_config_overlay(false)
	elif _screen != null and _screen.scene_file_path == StoryScreen.resource_path:
		_screen.reload_language(str(_settings.value("ui_language")))
		_screen.set_config_overlay(false)
		_screen.set_process_input(true)
	else:
		_title()


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "image_cache_mb":
		_apply_cache_size()
	if key in ["window_size", "window_mode", "lock_window"]:
		_settings.apply_display(get_window())
	if key in ["window_mode", "confine_mouse_fullscreen"]:
		_apply_mouse_mode(get_window().has_focus())
	elif key == "mouse_cursor":
		_apply_cursor()
	elif key == "ui_language" and _screen != null and _screen.scene_file_path == ConfigScreen.resource_path:
		_config.call_deferred(false)


func _on_focus(focused: bool) -> void:
	_settings.set_focused(focused)
	_apply_mouse_mode(focused)


func _apply_mouse_mode(focused: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var confined := focused and get_window().mode == Window.MODE_FULLSCREEN and \
		bool(_settings.value("confine_mouse_fullscreen"))
	if focused and $GameCursor.texture != null:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN if confined else Input.MOUSE_MODE_HIDDEN
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED if confined else Input.MOUSE_MODE_VISIBLE


## "Image Cache Size": only in settings.cfg or on the command line, not in CONFIG.
func _apply_cache_size() -> void:
	StoryVisuals.cache().set_budget(Limits.image_bytes(OS.get_cmdline_user_args(), OS.has_feature("mobile"),
		_settings.value("image_cache_mb")))


func _apply_cursor() -> void:
	if _cursor_atlas == null:
		var atlas := SpritePages.new()
		if not atlas.open(_assets.root.path_join("system/mousecursor.spm")):
			return
		atlas.set_texture("mouse.png", Assets.load_image("system/mouse"))
		_cursor_atlas = atlas
	var choice := int(_settings.value("mouse_cursor"))
	var cursor: TextureRect = $GameCursor
	cursor.texture = null
	if choice in [478, 479]:
		var page := _cursor_atlas.first_page(choice - 478)
		cursor.texture = _cursor_atlas.region_texture(page)
		cursor.size = _cursor_atlas.bounds(page).size
	_apply_mouse_mode(get_window().has_focus())


func _process(_delta: float) -> void:
	var cursor: TextureRect = $GameCursor
	var pointer := get_local_mouse_position()
	cursor.visible = cursor.texture != null and get_window().has_focus() and Rect2(Vector2.ZERO, size).has_point(pointer)
	if cursor.visible:
		cursor.position = pointer
	# At the title and in the menus nothing else drives what was prepared ahead.
	if _screen != null and _screen.scene_file_path != StoryScreen.resource_path:
		_saves.cards.pump()
		StoryVisuals.cache().pump(2000)


## "Autosave when exiting the game": not when it closes through Suspend, whose own save is the one that counts.
func _autosave_on_exit() -> bool:
	var story := _story_screen()
	return not _suspended and story != null and story.autosave("exit")


func _exit_tree() -> void:
	_autosave_on_exit()
	_progress.flush()
	if _story_task >= 0:
		_stop_story_task = true # not to freeze the closing window until every script is done
		WorkerThreadPool.wait_for_task_completion(_story_task)
		_story_task = -1
	_preparation.shutdown()
	StoryVisuals.release()
	Assets.release()
	_saves.cards.finish()
	preload("res://story/story_library.gd").finish_prefetches()
	if is_instance_valid(_cached_config) and _cached_config.get_parent() == null:
		_cached_config.free()
		_cached_config = null
	if is_instance_valid(_cached_save_menu) and _cached_save_menu.get_parent() == null:
		_cached_save_menu.free()
		_cached_save_menu = null
	if _cursor_atlas != null and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _show(screen: Control) -> void:
	if _screen != null:
		remove_child(_screen)
		_screen.queue_free()
	_screen = screen
	add_child(screen)
