extends Control

const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
const Campaigns := preload("res://mods/mod_campaigns.gd")
const ModUiLocale := preload("res://presentation/ui_locale.gd")
const ModTitleShell := preload("res://mods/ui/mod_title_shell.gd")
const ModRuntime := preload("res://mods/mod_runtime.gd")
const ModLocalePicker := preload("res://mods/ui/mod_locale_picker.gd")
const ModSettingsShell := preload("res://mods/ui/mod_settings_shell.gd")
const ModKit := preload("res://mods/ui/ui_kit.gd")
const ModMenu := preload("res://mods/ui/mod_menu.tscn")

const Feedback := preload("res://presentation/feedback_events.gd")
const FrameHost := preload("res://presentation/window_frame_host.gd")
const GameExit := preload("res://presentation/game_exit.gd")
const SystemCommands := preload("res://presentation/system_commands.gd")
const Notice := preload("res://presentation/system_notice.gd")
const SavingIndicator := preload("res://presentation/saving_indicator.gd")
const UiSounds := preload("res://presentation/ui_sounds.gd")
const PanicCover := preload("res://presentation/panic_cover.gd")
const Installer := preload("res://installation/game_installer.gd")
const StoryImporter := preload("res://installation/story_importer.gd")
const InstallScreen := preload("res://installation/install_screen.tscn")
const Movie := preload("res://presentation/movie.gd")
const BootScreen := preload("res://boot/boot_screen.tscn")
const LoadingScreen := preload("res://presentation/loading_screen.gd")
const TitleScreen := preload("res://title/title_screen.tscn")
const ConfigScreen := preload("res://config/config_screen.tscn")
const StoryScreen := preload("res://story/story_screen.tscn")
const StoryScript := preload("res://story/story_screen.gd")
const OpeningChoice := preload("res://story/story_opening_choice.gd")
const StorySaves := preload("res://story/story_saves.gd")
const Progress := preload("res://story/story_progress.gd")
const SaveMenu := preload("res://story/story_save_menu.gd")
const SaveCards := preload("res://story/story_save_cards.gd")
const SavePreviewWarmup := preload("res://story/save_preview_warmup.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const ExtraScreen := preload("res://extra/extra_screen.gd")
const StoryVisuals := preload("res://story/story_visuals.gd")
const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const BackHistory := preload("res://story/story_back_history.gd")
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
const CursorIdle := preload("res://presentation/cursor_idle.gd")
const PointerModality := preload("res://presentation/pointer_modality.gd")
const EmbeddedCursor := preload("res://presentation/embedded_cursor.gd")
const MenuTransition := preload("res://presentation/menu_transition.gd")
const LoadTransition := preload("res://presentation/load_transition.gd")
const ModUiBases := preload("res://presentation/ui_bases.gd")
const ModUiType := preload("res://presentation/ui_type.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const Stage := preload("res://story/story_stage.gd")
const GAME_ROOT := "user://game"

@onready var _diagnostics := preload("res://diagnostics/performance_tools.gd").new()
var _screen: Control
var _window_frame: FrameHost
var _window_frame_ready := false
var _mods: ModRuntime
var _mod_ui_sounds: UiSounds
var _bundled_offer := PackedStringArray()
var _mods_started := false
var _preinstall_locale_loaded := false
var _mods_boot_ok := false
var _system_notice: Notice
var _saving_marker: SavingIndicator
var _saving_sound: UiSounds
var _menu_voice: AudioStreamPlayer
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
var _cursor_idle := CursorIdle.new()
var _pointer_modality := PointerModality.new(OS.has_feature("mobile"))
var _save_menu: SaveMenu
var _checking_load_slot := false
var _save_menu_generation := 0
var _cached_save_menu: SaveMenu
var _cached_save_language := ""
var _menu_visuals: StoryVisuals
var _save_preview_warmup := SavePreviewWarmup.new()
var _save_preview_idle_since := -1
var _save_preview_next_story_tick := 0
var _overlay_had_input := false
var _overlay_had_unhandled_input := false
var _last_fullscreen := 177 # what "switch display mode" goes back to
var _shutting_down := false
var _suspended := false # the game is closing through Suspend: that save is the one that counts
var _story_task := -1 # the conversion of the story data, when one is running
var _stop_story_task := false # asked of that task when the game closes


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--fidelity-trace":
			if not FidelityTrace.start("user://fidelity-trace.ndjson"):
				push_warning("Could not write the fidelity trace.")
			break
	get_window().go_back_requested.connect(_on_go_back)
	# This is earlier than both ordinary screen input and embedded modal dispatch.
	get_window().window_input.connect(_observe_pointer)
	InputEvents.map_controller()
	_settings = Settings.new()
	_diagnostics.sample_extra = _performance_sample
	_diagnostics.pointer_uses_touch = func() -> bool: return _pointer_modality.touch
	_diagnostics.japanese = func() -> bool: return _settings.value("ui_language") == "jp"
	add_child(_diagnostics)
	_apply_window_title()
	if _saves == null:
		_saves = StorySaves.new()
	add_child(_preparation)
	_settings.apply_display(get_window())
	_apply_mouse_mode(get_window().has_focus())
	_settings.apply_screen_awake()
	_apply_cache_size()
	_settings.changed.connect(_on_setting_changed)
	get_window().focus_entered.connect(_on_focus.bind(true))
	get_window().focus_exited.connect(_on_focus.bind(false))
	if not Movie.decoder_available():
		_setup("", "VLC could not be loaded. Use a build that includes VLC.")
	elif Installer.is_installed(GAME_ROOT):
		_boot()
	else:
		_setup()


func _setup(message: String = "", blocker := "", repair_title := false) -> void:
	_stop_story_data() # a repair may replace the files the conversion reads
	if not _mods_started and not _preinstall_locale_loaded and "--safe-mods" not in OS.get_cmdline_user_args():
		_preinstall_locale_loaded = true
		var cache := ModRuntime.new("user://mods", GAME_ROOT).preinstall_locale()
		if not cache.is_empty():
			ModUiLocale.select(cache.catalog, cache.locale)
	var screen := InstallScreen.instantiate()
	screen.setup(GAME_ROOT, message, str(_settings.value("ui_language")), blocker, repair_title)
	screen.installed.connect(_boot)
	screen.language_changed.connect(func(code: String) -> void: _settings.set_value("ui_language", code))
	_show(screen)


func _boot() -> void:
	_window_frame_ready = false
	_diagnostics.mark(&"boot_begin")
	# A completed install or repair can replace atlases and fonts used by the kit.
	ModUiBases.release()
	ModUiType.release()
	if not _mods_started:
		_mods_started = true
		_mods = ModRuntime.new("user://mods", GAME_ROOT, UiFont.menu_font.bind(GAME_ROOT), _play_mod_ui_sound, _settings)
		Campaigns.clear()
		ImageSource.clear_skins()
		Campaigns.locales = _mods.locales
		var safe := "--safe-mods" in OS.get_cmdline_user_args()
		if not safe:
			_bundled_offer = _mods.seed_bundled_packages()
		_mods_boot_ok = _mods.boot(safe)
		if _mods_boot_ok and _mods.has_feedback_listeners():
			var feedback := Feedback.new()
			feedback.name = "FeedbackEvents"
			feedback.deliver = _mods.deliver_feedback
			feedback.story_gate = _allows_optional_story_feedback
			# A later Window sibling sees real input before Main's screens consume it.
			get_window().add_child.call_deferred(feedback)
			tree_exiting.connect(feedback.queue_free)
		_mods.window_frame_changed.connect(_sync_window_frame)
		_mods.story_accessibility_changed.connect(_sync_story_accessibility)
		_sync_optional_interface_locale()
	Library.invalidate_cache() # An install or repair may just have replaced the scripts.
	_mods._configure_story_source(Library.read)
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
	_diagnostics.mark(&"boot_menus_prepared")
	# A frame may derive its artwork from the same source as TITLE.
	# Let essential interface textures finish before evaluating the saved style.
	_window_frame_ready = true
	_show_publisher(true)


func _show_publisher(first_launch := false) -> void:
	if _system_notice != null:
		_system_notice.dismiss()
	var screen := BootScreen.instantiate()
	screen.setup(_assets, int(_settings.value("system_voice_enabled")) == 545)
	screen.finished.connect(func() -> void:
		var voice: Dictionary = screen.voice_handoff() if screen.skipped else {}
		if first_launch:
			_first_screen(screen.skipped, voice)
		else:
			_title("publisher_skip" if screen.skipped else "cold", voice))
	_show(screen)


## After an update that changes the story data, it is converted again while the game goes on: a scene
## reached before its turn is converted then, as before.
func _prepare_story_data() -> void:
	if _story_task >= 0:
		return
	_story_task = WorkerThreadPool.add_task(func() -> void:
		if not StoryImporter.prepared():
			var result: Dictionary = StoryImporter.ensure_all(GAME_ROOT, Callable(), [],
				func() -> bool: return _stop_story_task)
			for entry: Dictionary in result.skipped:
				push_warning("Story data not prepared: %s (%s): %s" % [entry.scene, entry.language, entry.error])
		if not _stop_story_task:
			preload("res://presentation/nmv_reader.gd").prepare_delta_movies(GAME_ROOT.path_join("movie"),
				func() -> bool: return _stop_story_task), false)


## Asks the conversion to end after its current file, then waits, instead of waiting for every script.
func _stop_story_data() -> void:
	if _story_task < 0:
		return
	_stop_story_task = true
	WorkerThreadPool.wait_for_task_completion(_story_task)
	_story_task = -1
	_stop_story_task = false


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
				Assets.decode_interface.bind(picture), func(image: Image) -> void: Assets.keep(picture, image))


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
		var cover := _screen
		var menu := _create_save_menu(language)
		if menu == null:
			return
		_cached_save_menu = menu # _exit_tree owns it even before the first draw.
		_cached_save_language = language
		await get_tree().process_frame
		if _screen != cover or is_queued_for_deletion() or not is_instance_valid(menu) or menu.get_parent() != null:
			return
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


## The first pictures of the story (when it has not just been left).
func _prepare_ahead(language: String, opening: bool) -> void:
	_preparation.cancel("lang:")
	if opening:
		_preparation.add(Preparation.Tier.SOON, "lang:opening", Library.read.bind(language, Library.FIRST_SCENE),
			_prepare_opening.bind(language))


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


func _is_title(screen: Control) -> bool:
	return is_instance_valid(screen) and (screen is ModTitleShell or screen.scene_file_path == TitleScreen.resource_path)


func _title(entry_mode := "default", publisher_voice := {}) -> void:
	_progress.flush()
	if _screen != null and _is_title(_screen) and entry_mode == "default":
		_screen.set_config_overlay(false)
		return
	var custom := _make_mod_title(entry_mode)
	if custom != null:
		_show(custom)
		_finish_title_entry()
		return
	var screen := TitleScreen.instantiate()
	screen.entry_mode = entry_mode
	screen.publisher_voice = publisher_voice
	screen.cleared = _progress.system_flag(Progress.CLEAR_FLAG) == 1
	screen.mods_available = _mods != null
	if _mods != null:
		screen.show_mods_button = _mods.title_button_visible()
		screen.mods_requested.connect(_open_mod_menu)
		screen.mod_title_actions = _mods.title_actions()
		screen.title_action_requested.connect(_open_title_action)
		screen.title_mods_restored.connect(func() -> void:
			if _mods.set_title_button_visible(true):
				screen.show_mods_button = true)
	if not screen.setup(_assets, _settings):
		screen.free()
		_setup(ModUiLocale.text("aquarium.error.title_repair", "Could not open the title assets. Select the original folder to repair them."), "", true)
		return
	screen.config_requested.connect(_config)
	screen.exit_requested.connect(_exit_game)
	screen.entrance_skip_requested.connect(func() -> void: _title("publisher_skip"))
	screen.opening_requested.connect(func(extra: bool, mouse: bool) -> void:
		_choose_opening(Library.EXTRA_SCENE if extra else Library.FIRST_SCENE, mouse))
	screen.continue_requested.connect(_continue_story)
	screen.bonus_requested.connect(_extra)
	screen.bonus_voice_requested.connect(_bonus_voice)
	_show(screen)
	if _mods != null and _mods.surfaces.has_slot_content("title/overlay"):
		_mount_native_title_slot(screen)
	_finish_title_entry()


func _finish_title_entry() -> void:
	if _mods != null and _mods_boot_ok:
		_mods.mark_boot_ready()
	var language := str(_settings.value("ui_language"))
	if not _bundled_offer.is_empty():
		_bundled_offer.clear()
		if OS.has_feature("mobile") and _mods_boot_ok and not _mods.is_safe_mode() and _mods.title_button_visible():
			_notice().present(ModUiLocale.text("aquarium.title.bundled_mods",
					"MOD メニューで同梱の MOD を有効にできます。" if language == "jp"
					else "Optional mods are available in MOD."))
	if _story_shown:
		_let_go(language)
	_prepare_ahead(language, not _story_shown)
	_story_shown = false
	Assets.prefetch(ExtraScreen.pictures(GAME_ROOT, language))


func _make_mod_title(entry_mode: String) -> Control:
	if _mods == null or not _mods.surfaces.has_replacement("title"):
		return null
	var shell := ModTitleShell.new()
	shell.name = "ModTitle"
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell._notice = func(message: String) -> void: _notice().present(message, true)
	shell.recovery_requested.connect(func() -> void:
		if not is_instance_valid(_save_menu) and _screen == shell:
			_mods.set_title_button_visible(true)
			_open_mod_menu())
	var scope: WeakRef = weakref(shell)
	var shortcuts := []
	for row: Dictionary in _mods.title_actions():
		shortcuts.append({"id": row.id, "caption": row.caption, "action": "title.shortcut:" + str(row.id)})
	var context := _mods.surfaces.context_for("title", {
		"data": {"cleared": _progress.system_flag(Progress.CLEAR_FLAG) == 1, "shortcuts": shortcuts,
			"mods_button_visible": _mods.title_button_visible(), "entry_mode": entry_mode},
		"actions": {"available": _mod_title_available.bind(scope), "invoke": _mod_title_invoke.bind(scope)},
	})
	var actions: Dictionary = context.actions.duplicate()
	context["mount_slot"] = func(target: String, parent: Control) -> int:
		var live := scope.get_ref() as Control
		if live == null or parent == null or (parent.is_inside_tree() and not live.is_ancestor_of(parent)):
			return 0
		return _mods.surfaces.mount_child("title", target, parent, {"actions": actions})
	var view := _mods.surfaces.make_replacement("title", context)
	if view == null:
		shell.free()
		return null
	shell.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return shell


func _mount_native_title_slot(screen: Control) -> void:
	var overlay := Control.new()
	overlay.name = "ModTitleOverlay"
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(overlay)
	screen.move_child(overlay, screen.get_node("Curtain").get_index())
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen._mod_overlay = overlay
	var scope: WeakRef = weakref(screen)
	_mods.surfaces.mount("title/overlay", overlay, {"actions": {
		"available": _mod_title_available.bind(scope), "invoke": _mod_title_invoke.bind(scope)}})


func _mod_title_available(action: String, scope: WeakRef) -> bool:
	var screen := scope.get_ref() as Control
	if screen == null or _screen != screen or _shutting_down or is_instance_valid(_save_menu) \
			or has_node("ModMenuTransition"):
		return false
	if not screen is ModTitleShell:
		return screen._mod_action_available(action)
	if not screen.actions_available():
		return false
	match action:
		"title.extra": return _progress.system_flag(Progress.CLEAR_FLAG) == 1
		"title.mods": return _mods.title_button_visible()
		"title.start", "title.continue", "title.config", "title.bonus", "title.exit": return true
	if action.begins_with("title.shortcut:"):
		return _mods.title_actions().any(func(row: Dictionary) -> bool: return row.id == action.trim_prefix("title.shortcut:"))
	return false


func _mod_title_invoke(action: String, scope: WeakRef) -> bool:
	if not _mod_title_available(action, scope):
		return false
	if not _screen is ModTitleShell:
		return _screen._invoke_mod_action(action)
	match action:
		"title.start": _choose_opening(Library.FIRST_SCENE, false)
		"title.extra": _choose_opening(Library.EXTRA_SCENE, false)
		"title.continue": _continue_story()
		"title.config": _config()
		"title.bonus":
			_bonus_voice()
			_extra()
		"title.mods": _open_mod_menu()
		"title.exit": _exit_game()
		_: _open_title_action(action.trim_prefix("title.shortcut:"))
	return true


func _play_mod_ui_sound(cue: String) -> void:
	if _mod_ui_sounds == null:
		_mod_ui_sounds = UiSounds.new()
		_mod_ui_sounds.setup(GAME_ROOT)
		add_child(_mod_ui_sounds)
	_mod_ui_sounds.cue(cue)


func _open_mod_menu() -> void:
	if _mods == null or not is_instance_valid(_screen) or not _is_title(_screen):
		return
	_transition_mod_menu(_show_mod_menu)


func _transition_mod_menu(swap: Callable) -> void:
	if has_node("ModMenuTransition"):
		return
	var transition := MenuTransition.new()
	transition.name = "ModMenuTransition"
	transition.z_index = 10
	transition.color = Color(0.0, 0.0, 0.0, 0.0)
	add_child(transition)
	var departing := _screen
	transition.play(float(_settings.value("menu_animation_speed", 50)), func() -> void:
		if _screen == departing:
			swap.call())


func _show_mod_menu(tab := 0) -> void:
	var menu := ModMenu.instantiate()
	menu.initial_tab = tab
	menu.help_settings = _settings
	var ui_locale := _mods.locale_preference("ui", "")
	if not ui_locale.is_empty():
		menu.translate_mod_ui = func(key: String, fallback: String) -> String:
			return ModUiLocale.template(key, fallback)
	var sounds := UiSounds.new()
	sounds.setup(GAME_ROOT)
	menu.add_child(sounds)
	menu.sound_requested.connect(sounds.cue)
	_refresh_mod_menu(menu)
	menu.back_requested.connect(func(): _transition_mod_menu(_title.bind("mods_return")))
	menu.settings_requested.connect(_open_mod_settings)
	menu.campaign_requested.connect(func(entry: String) -> void:
		_start_story({}, entry, _mods.locale_preference("story", str(_settings.value("ui_language")))))
	menu.campaign_slot_requested.connect(func(id: String, slot: int) -> void:
		_load_campaign_slot(menu, id, slot))
	menu.resolution_requested.connect(func(id: String, fingerprint: String, decision: String) -> void:
		if not _mods.resolve_story_conflict(id, fingerprint, decision):
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.resolution_failed", tr("This choice could not be applied. Check the current conflicts.")))
		_refresh_mod_menu(menu))
	menu.surface_resolution_requested.connect(func(fingerprint: String, decision: String) -> void:
		if _mods.resolve_surface_conflict(fingerprint, decision):
			_refresh_mod_menu(menu)
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.surface_restart", tr("Choice saved. Restart to apply it.")))
		else:
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.resolution_failed", tr("This choice could not be applied. Check the current conflicts."))))
	menu.operation_requested.connect(func(id: String, enabled: bool) -> void:
		if not _mods.set_story_operation_enabled(id, enabled):
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.operation_failed", tr("Could not change this operation.")))
		_refresh_mod_menu(menu))
	menu.composition_requested.connect(func() -> void:
		var language := _mods.locale_preference("story", str(_settings.value("ui_language")))
		var state: Dictionary = _mods.story_composition(language)
		if not state.get("active", false) or not state.get("ok", false) or str(state.get("entry", "")).is_empty():
			_mod_message(menu, str(state.get("error", "")))
			_refresh_mod_menu(menu)
			return
		_start_story({}, str(state.entry), language))
	menu.composition_extra_requested.connect(func() -> void:
		if _progress.system_flag(Progress.CLEAR_FLAG) != 1:
			return
		var language := _mods.locale_preference("story", str(_settings.value("ui_language")))
		var state: Dictionary = _mods.story_composition(language)
		if state.ok and state.active and not str(state.extra_entry).is_empty():
			_start_story({}, str(state.extra_entry), language))
	menu.locale_requested.connect(func(domain: String, locale: String) -> void:
		var saved := _mods.set_locale_preference(domain, locale)
		if saved and domain == "ui":
			_sync_optional_interface_locale()
			var art_requires_restart := _mods.has_localized_textures(locale) or _mods.has_localized_textures(ui_locale)
			_show_mod_menu.call_deferred(2)
			if art_requires_restart:
				_mod_locale_restart_notice.call_deferred()
		else:
			_refresh_mod_menu(menu)
			if not saved:
				_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.locale_failed", tr("Could not change the mod language."))))
	menu.activation_requested.connect(func(id: String, enabled: bool) -> void:
		if not _mods.set_enabled(id, enabled):
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.change_failed", tr("Could not change the mod. Check its package and diagnostics.")))
		_refresh_mod_menu(menu))
	menu.remove_requested.connect(func(id: String) -> void:
		if not _mods.remove_package(id):
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.disable_to_remove", tr("Disable this mod and restart before removing it.")))
		_refresh_mod_menu(menu))
	menu.title_button_visibility_requested.connect(func(visible: bool) -> void:
		if _mods.set_title_button_visible(visible) and not visible:
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.restore_title", tr("To restore MOD on the title, tap the logo three times, press Ctrl+M, or press the controller's Back/Select button.")))
		_refresh_mod_menu(menu))
	menu.safe_mode_requested.connect(func() -> void:
		if not _mods.set_safe_mode(not _mods.safe_mode_next_boot()):
			_mod_message(menu, ModUiLocale.text("aquarium.mod_menu.safe_mode_failed", tr("Could not update safe mode.")))
		_refresh_mod_menu(menu))
	menu.diagnostics_requested.connect(func(id: String) -> void:
		for row: Dictionary in _mods.list_packages():
			if row.id == id:
				_mod_message(menu, str(row.issue) if not str(row.issue).is_empty() else ModUiLocale.text("aquarium.mod_menu.no_diagnostics", tr("No package diagnostics recorded.")))
				break)
	menu.import_requested.connect(func() -> void: _pick_mod(menu))
	_show(menu)


func _sync_optional_interface_locale() -> void:
	var tag := _mods.locale_preference("ui", "")
	ModUiLocale.select(_mods.locales, tag)
	if _mods_boot_ok:
		_mods.save_installer_locale()
	UiFont.set_optional_fallback(GAME_ROOT, _mods.locale_font(tag, "ui"))


func _mod_locale_restart_notice() -> void:
	if is_instance_valid(_screen) and _screen.scene_file_path == ModMenu.resource_path:
		_mod_message(_screen, ModUiLocale.text("aquarium.mod_menu.art_restart", tr("Localized interface images change the next time you start the game.")))


func _open_mod_settings(id: String) -> void:
	var contents := _mods.create_settings_page(id)
	if contents == null:
		_mod_message(_screen, ModUiLocale.text("aquarium.mod_menu.settings_failed", tr("Could not open this mod's settings.")))
		return
	_show_mod_page(contents, _show_mod_menu)


func _open_title_action(id: String) -> void:
	if _mods == null or not is_instance_valid(_screen) or not _is_title(_screen):
		return
	_transition_mod_menu(func() -> void:
		var contents := _mods.create_title_page(id)
		if contents == null:
			_screen.show_message(ModUiLocale.text("aquarium.mod_menu.settings_failed", tr("Could not open this mod's settings.")))
			return
		_show_mod_page(contents, func(): _transition_mod_menu(_title.bind("mods_return"))))


func _show_mod_page(contents: Control, back_action: Callable) -> void:
	var page := ModSettingsShell.new()
	page.back_requested.connect(back_action)
	page.setup(contents, UiFont.menu_font(GAME_ROOT),
		ModUiLocale.text("aquarium.mod_menu.package_settings", tr("Settings")),
		ModUiLocale.text("aquarium.mod_menu.back", tr("BACK")), _play_mod_ui_sound)
	_show(page)


func _refresh_mod_menu(menu: Control) -> void:
	var rows := _mods.list_packages()
	var selected := {"ui": _mods.locale_preference("ui", ""), "story": _mods.locale_preference("story", "")}
	for row: Dictionary in rows:
		for campaign: Dictionary in row.campaigns:
			campaign.title = _mods.locales.resolve_ui(selected.ui, campaign.id + ".title", campaign.title)
	menu.configure(rows, _mods.title_button_visible(), UiFont.menu_font(GAME_ROOT), _mods.safe_mode_next_boot())
	var story_language := _mods.locale_preference("story", str(_settings.value("ui_language")))
	var composition := _mods.story_composition(story_language)
	if _progress.system_flag(Progress.CLEAR_FLAG) != 1:
		composition["extra_entry"] = ""
	var campaigns: Array = _mods.story_campaigns()
	var known := {}
	for campaign: Dictionary in campaigns:
		known[campaign.id] = true
		known[campaign.get("expanded_id", "")] = true
		campaign.title = _mods.locales.resolve_ui(selected.ui, str(campaign.id) + ".title", str(campaign.title))
	var slots := _saves.campaign_slots()
	for slot: Dictionary in slots:
		if not known.has(slot.id):
			known[slot.id] = true
			campaigns.append({"id": slot.id, "title": slot.id, "active": false})
		slot.reason = ModUiLocale.save_error(slot.reason) if not str(slot.reason).is_empty() else ""
	menu.configure_story(composition, _mods.story_conflicts(), _mods.story_operations(), campaigns, slots)
	menu.configure_locales({"ui": _mods.locales.locales("ui"), "story": _mods.locales.locales("story")}, selected)


## Re-read after the selection, rather than trusting a snapshot cached by the UI.
func _load_campaign_slot(menu: Control, id: String, slot: int) -> void:
	var entry := _saves.peek(slot)
	var saved: Dictionary = entry.get("snapshot", {})
	if saved.is_empty() or saved.get("campaign", {}).get("id") != id:
		_mod_message(menu, ModUiLocale.save_error(str(entry.reason)) if entry.has("reason") else ModUiLocale.text("aquarium.mod_menu.slot_unavailable", tr("This campaign save is unavailable.")))
		return
	_load(func() -> void: _restore_story(saved, slot))


func _mod_message(menu: Control, text: String) -> void:
	if menu.has_method("dismiss_help"):
		menu.dismiss_help()
	var popup := ModKit.notice(ModUiLocale.text("aquarium.mod_menu.title", tr("MOD MENU")), text,
		menu.get_theme_default_font())
	menu.add_child(popup)
	popup.confirmed.connect(popup.queue_free)
	popup.canceled.connect(popup.queue_free)
	popup.popup_centered(popup.min_size)


func _pick_mod(menu: Control) -> void:
	menu.dismiss_help()
	var picker := FileDialog.new()
	picker.title = ModUiLocale.text("aquarium.mod_menu.picker_title", tr("Import mod package"))
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.add_filter("*.zip", ModUiLocale.text("aquarium.mod_menu.picker_filter", tr("AQUARIUM mod package")))
	menu.add_child(picker)
	picker.canceled.connect(picker.queue_free)
	picker.file_selected.connect(func(path: String) -> void:
		var result := _mods.import_package(path)
		if not result.ok:
			_mod_message(menu, result.error)
		_refresh_mod_menu(menu)
		picker.queue_free())
	picker.popup_centered_ratio(0.75)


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


func _config(speak_on_entry: bool = true, keep_footer := false, previous_wallpaper: Texture2D = null) -> void:
	_diagnostics.mark(&"config_open_begin")
	var old_screen := _screen
	var shared_bars_visible := keep_footer
	var language := str(_settings.value("ui_language"))
	if _config_layout == null or _config_language != language:
		var layout := ConfigLayout.new()
		if not layout.load_assets(GAME_ROOT, language):
			if speak_on_entry and _is_title(_screen):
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
			var outgoing: Texture2D = old_screen.take_save_menu_wallpaper()
			if outgoing != null:
				shared_bars_visible = true
				previous_wallpaper = outgoing
				_ui_cue("select")
	var can_save := _config_parent != null and _config_parent.scene_file_path == StoryScreen.resource_path
	if is_instance_valid(_cached_config) and _cached_config_language != language:
		_cached_config.free()
		_cached_config = null
	var reuse := is_instance_valid(_cached_config)
	var screen: Control = _cached_config if reuse \
		else _create_config(language, speak_on_entry, can_save, shared_bars_visible)
	screen.set_previous_wallpaper(previous_wallpaper)
	screen.set_sample_music(_config_parent.config_sample_track() if can_save else -1)
	_stop_menu_voice()
	add_child(screen)
	if reuse:
		screen.reopen(speak_on_entry, can_save, shared_bars_visible)
	if _screen != null and _is_title(_screen):
		_screen.set_config_overlay(true)
	_screen = screen
	_diagnostics.mark(&"config_attached")


func _create_config(language: String, speak_on_entry: bool, can_save: bool, shared_bars_visible: bool) -> Control:
	var screen := ConfigScreen.instantiate()
	if _mods != null:
		screen.mod_surfaces = _mods.surfaces
		screen.mod_config_pages = _mods.config_pages()
		screen.mod_config_page_factory = _mods.create_config_page.bind(language)
	if _mods != null and not _mods.locales.locales("ui").is_empty():
		screen.mod_locale_factory = _make_mod_config_locale_picker
	screen.setup(_config_layout, _assets, _settings, speak_on_entry, can_save, shared_bars_visible, _notice())
	screen.closed.connect(_close_config)
	screen.exit_requested.connect(_exit_game)
	screen.save_menu_requested.connect(func(save: bool, play_select: bool) -> void:
		_open_save_menu(save, true, play_select))
	_cached_config = screen
	_cached_config_language = language
	return screen


func _make_mod_config_locale_picker() -> Control:
	var picker := ModLocalePicker.new()
	picker.theme = ModKit.make_theme(UiFont.menu_font(GAME_ROOT))
	picker.setup(_mods.locales.locales("ui"), _mods.locale_preference("ui", ""),
		_set_mod_interface_locale_from_config, _mods.locales.resolve_ui)
	picker.preference_failed.connect(func(): _notice().present(ModUiLocale.text("aquarium.mod_menu.locale_failed", tr("Could not change the mod language.")), true))
	return picker


func _set_mod_interface_locale_from_config(locale: String) -> bool:
	var previous := _mods.locale_preference("ui", "")
	if not _mods.set_locale_preference("ui", locale):
		return false
	_sync_optional_interface_locale()
	if _mods.has_localized_textures(previous) or _mods.has_localized_textures(locale):
		_notice().present(ModUiLocale.text("aquarium.mod_menu.art_restart", tr("Localized interface images change the next time you start the game.")))
	return true


func _notice() -> Notice:
	if _system_notice == null:
		_system_notice = Notice.new()
		_system_notice.name = "SystemNotice"
		_system_notice.z_index = 2
		_system_notice.setup(GAME_ROOT, UiFont.menu_font(GAME_ROOT), 16, _settings)
		add_child(_system_notice)
	return _system_notice


func _saving_feedback(kind: String) -> void:
	_notice().dismiss()
	if _saving_marker == null:
		_saving_marker = SavingIndicator.new()
		_saving_marker.name = "SavingIndicator"
		_saving_marker.z_index = 2
		_saving_marker.setup(GAME_ROOT)
		_saving_marker.finished.connect(_saving_finished)
		add_child(_saving_marker)
	_saving_marker.begin(kind)


func _saving_finished(kind: String) -> void:
	match kind:
		"auto":
			_notice().present_key("MSG_SAVE_AUTOSAVE")
		"quick":
			_notice().present_key("MSG_SAVE_QUICKSAVE")
			_ui_cue("save")


func _ui_cue(name: String) -> void:
	if _saving_sound == null:
		_saving_sound = UiSounds.new()
		_saving_sound.setup(GAME_ROOT)
		add_child(_saving_sound)
	_saving_sound.cue(name)


func _save_load_feedback(save: bool, play_select: bool) -> void:
	# CONFIG already owns a SystemVoice player for its entry greeting.
	if _screen.scene_file_path == ConfigScreen.resource_path:
		_screen.save_menu_feedback(save, play_select)
		return
	if play_select:
		_ui_cue("select")
	UiSounds.play_save_load_voice(_menu_voice_player(), GAME_ROOT, int(_settings.value("system_voice_enabled")) == 545, save)


func _menu_voice_player() -> AudioStreamPlayer:
	if _menu_voice == null:
		_menu_voice = AudioStreamPlayer.new()
		_menu_voice.name = "MenuVoice"
		_menu_voice.bus = &"SystemVoice"
		add_child(_menu_voice)
	return _menu_voice


func _stop_menu_voice() -> void:
	if _menu_voice != null:
		_menu_voice.stop()


func _choose_opening(first: String, mouse: bool, restoring := false, history := [],
		info := "") -> bool:
	var transition := -1
	var delay := 0
	if first == Library.EXTRA_SCENE:
		var script := Library.scene("jp", first)
		if script.ok:
			var cues: Array = script.nodes[script.entry].cues
			transition = StoryScript.extra_opening_crossfade(cues)
			if transition >= 0 and not restoring:
				var speed := roundi(clampf(float(_settings.value("option_256", 50)), 0.0, 100.0) * 32.0 / 100.0)
				delay = Stage.transition_frames(int(cues[transition].frames), speed)
	var choice := OpeningChoice.new()
	if _mods != null:
		# Keep the two original choices and their order. Additional choices
		# only exist while an opted-in mod supplies translations.
		choice.extra_languages = _mods.locales.original_story_locales(first).slice(0, 4)
	if not choice.setup(_assets, mouse, float(_settings.value("menu_animation_speed", 50)), delay, _notice()):
		choice.free()
		_show_story_error(ModUiLocale.text("aquarium.error.opening_menu", "Could not open the original story language menu."))
		return false
	# Japanese continues after the menu. English loads a new script with its own crossfade.
	choice.selected.connect(func(language: String) -> void:
		var crossed := transition if language != "en" else -1
		_start_story({}, first, language, crossed, BackHistory.answer_opening(history, first, language)))
	if not restoring:
		choice.options_opened.connect(_autosave_opening.bind(first))
	_show(choice)
	if not info.is_empty():
		choice.show_info(info)
	return true


func _autosave_opening(first: String) -> void:
	if not StorySaves.wants(_settings, "choice"):
		return
	var checkpoint := {"opening_scene": first}
	if _saves.autosave(checkpoint, Runner.opening_card(checkpoint)):
		_saving_feedback("auto")
	else:
		push_warning("Could not autosave at the story language menu.")


func _show_story_error(message: String) -> void:
	_title()
	if _is_title(_screen):
		_screen.cancel_start()
		_screen.show_message(message)


func _start_story(saved := {}, first := "", selected_language := "", opening_crossfade := -1,
		history: Variant = null, info := "") -> bool:
	var problem := Campaigns.restore_error(saved)
	if not problem.is_empty():
		_show_story_error(ModUiLocale.save_error(problem))
		return false
	var opening := Runner.opening_scene_of(saved)
	if not opening.is_empty():
		return _choose_opening(opening, false, true, [], info)
	var ui_language := str(_settings.value("ui_language"))
	var language := selected_language if not selected_language.is_empty() else Runner.language_of(saved, ui_language)
	_diagnostics.mark(&"story_setup_begin")
	var screen := StoryScreen.instantiate()
	var custom := Campaigns.is_custom(str(saved.get("scene", first)))
	screen.first_scene = str(saved.get("scene", first)) if custom else (first if not first.is_empty() else Library.FIRST_SCENE)
	screen.opening_crossfade = opening_crossfade
	screen.back_history = history
	screen.previous_info = info
	if _mods != null:
		screen.story_locale_font = _mods.locale_font(language, "story")
		screen.mod_surfaces = _mods.surfaces
	screen.set_notice(_notice())
	if not screen.setup(_assets, _settings, language, _saves, ui_language):
		screen.free()
		_diagnostics.mark(&"story_setup_failed")
		_show_story_error(ModUiLocale.text("aquarium.error.story_load", "Could not load the original story.") + "\n" + Library.last_error)
		return false
	screen.isolated_progress = custom
	var previous := _story_screen()
	if custom and previous != null and previous.isolated_progress:
		# Opening the replacement Progress before the outgoing screen flushes
		# would read stale campaign read marks on a same-campaign load.
		previous.progress.flush()
	if custom:
		var requirement := Campaigns.save_requirement(screen.first_scene)
		var folder := str(requirement.id)
		if Campaigns.is_composition(screen.first_scene):
			folder = folder.path_join(requirement.revision)
		screen.progress = Progress.open("user://mods/campaigns/".path_join(folder).path_join("progress.json"))
	else:
		screen.progress = _progress
	screen.config_requested.connect(_config)
	screen.exit_requested.connect(_exit_game)
	screen.previous_start.connect(_previous_start)
	screen.title_requested.connect(_return_to_title)
	screen.story_ended.connect(_show_publisher)
	screen.slot_requested.connect(_story_slot_action)
	screen.quick_requested.connect(_quick)
	screen.save_feedback.connect(_saving_feedback)
	screen.save_menu_feedback.connect(_save_load_feedback)
	screen.suspend_requested.connect(_suspend)
	screen.system_requested.connect(_system_command.bind(screen))
	if _config_layout != null:
		screen.key_defaults = _config_layout.keyboard_defaults
	screen.begin_on_ready = saved.is_empty()
	if _mods != null and _mods.has_active_mods():
		screen.mod_event = _mods.notify_story
		screen.apply_accessibility(_mods.story_accessibility())
		if _mods.surfaces.policy_reader("story/input").is_valid():
			screen.mod_touch_policy = _mods.story_touch_policy
		var entry_context := {"scene": str(saved.get("scene", screen.first_scene)), "locale": language}
		screen.tree_exiting.connect(func(): _mods.notify_story.call_deferred("leave", screen.mod_story_context()))
		screen.tree_entered.connect(func(): _mods.notify_story.call_deferred("enter", entry_context))
	_show(screen)
	_story_shown = true
	_diagnostics.mark(&"story_attached")
	if not saved.is_empty() and not screen.restore(saved, info):
		_show_story_error(ModUiLocale.text("aquarium.error.save_load", "セーブデータを読み込めませんでした。" if ui_language == "jp" else "Could not load the save."))
		return false
	return true


## Previous reopens an answered language selector, or replays the original script-entry marker.
## Neither the time spent on the initial selector nor its disk autosave is repeated.
func _previous_start(target: Dictionary, history: Array) -> void:
	if Campaigns.is_custom(str(target.get("scene", ""))):
		_start_story({}, target.scene, target.language)
		return
	var generic := BackHistory.previous_message(str(_settings.value("ui_language")))
	if target.kind == "opening":
		_choose_opening(target.scene, false, true, history, generic)
		return
	var repeated := BackHistory.push(history, BackHistory.entry(target.scene, target.language))
	if target.language == "jp":
		_choose_opening(target.scene, false, false, repeated, "最初に戻りました")
	else:
		_start_story({}, target.scene, target.language, -1, repeated, " Returned to the beginning.")


## BONUS: the EXTRA MENU over what the player has unlocked. Closing it is the way back to the title.
func _bonus_voice(tab := 0) -> void:
	# Native action 0x88/0x89 selects voice 7/8 (rows 27/28 of SystemVoiceFileName).
	if int(_settings.value("system_voice_enabled")) == 545:
		UiSounds.play_menu_voice(_menu_voice_player(), GAME_ROOT, "02074" if tab == 0 else "02075")


func _extra() -> void:
	var screen := ExtraScreen.new()
	if not screen.setup(GAME_ROOT, str(_settings.value("ui_language")), _progress, _settings):
		screen.free()
		_screen.cancel_start()
		_screen.show_message("Could not open the original BONUS data.")
		return
	screen.tab_changed.connect(_bonus_voice)
	screen.closed.connect(func() -> void:
		_diagnostics.mark(&"bonus_return_requested")
		_ui_cue("cancel")
		_fade_to_black("BonusReturnCurtain", 12, _title.bind("bonus_return")))
	_show(screen, true)
	_diagnostics.mark(&"bonus_attached")
	screen.enter_from_title()
	_story_shown = true # its pictures are let go of on the way back, like the story's


func _continue_story() -> void:
	_open_save_menu(false)


func _open_save_menu(save: bool, config_button := false, play_select := true) -> void:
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
	menu.key_defaults = _config_layout.keyboard_defaults if _config_layout != null else []
	if _is_title(_screen):
		_screen.set_config_overlay(true)
		# LOAD draws a full black backing here. The title movie can keep playing without being drawn.
		_screen.hide()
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
	if config_button and _screen.scene_file_path == ConfigScreen.resource_path:
		_save_load_feedback(save, play_select)


func _create_save_menu(language: String) -> SaveMenu:
	if _config_parent != null and _config_parent.scene_file_path == StoryScreen.resource_path:
		var bundle = _config_parent.save_menu_assets()
		if bundle.language == language:
			var shared_menu := SaveMenu.new()
			shared_menu.set_notice(_notice())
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
	menu.set_notice(_notice())
	var cards := SaveCards.new(atlas, _saves, font, visuals, language)
	if not menu.setup(GAME_ROOT, language, rows.rows, cards, _settings, font) \
			or not menu.setup_confirmation(GAME_ROOT, language):
		menu.free()
		return null
	_connect_save_menu(menu)
	return menu


func _connect_save_menu(menu: SaveMenu) -> void:
	if _mods != null:
		menu.mod_surfaces = _mods.surfaces
	menu.name = "SaveMenu"
	menu.hide()
	menu.standalone = true
	menu.closed.connect(_close_save_menu)
	menu.fade_started.connect(func() -> void:
		if _save_menu == menu and _is_title(_screen):
			_screen.show()) # The translucent exit fade reveals the live title.
	menu.slot_requested.connect(_overlay_slot_action)
	menu.lock_requested.connect(_saves.toggle_lock)
	menu.system_requested.connect(_save_menu_system)
	menu.mode_selected.connect(_save_load_feedback)


func _close_save_menu() -> void:
	_save_menu_generation += 1
	_save_menu.hide()
	remove_child(_save_menu)
	_save_menu = null
	_screen.show()
	if _is_title(_screen):
		_screen.set_config_overlay(false)
	else:
		if _screen.has_method("set_save_menu_overlay"):
			_screen.set_save_menu_overlay(false)
		_screen.set_process_input(_overlay_had_input)
		_screen.set_process_unhandled_input(_overlay_had_unhandled_input)


func _overlay_slot_action(slot: int, save: bool) -> void:
	if _checking_load_slot:
		return
	var menu := _save_menu
	var entry := _saves.display_source(slot)
	var snapshot: Dictionary = entry.get("snapshot", {})
	var problem := Campaigns.restore_error(snapshot)
	if not problem.is_empty():
		_mod_message(menu, ModUiLocale.save_error(problem))
		return
	if save and (not menu.can_save or _saves.catalog_write_protected(slot)):
		return
	if not entry.has("snapshot"):
		if save:
			_confirm_overlay_write(menu, slot)
		return
	var language := Runner.language_of(snapshot, str(_settings.value("ui_language")))
	var key := _saves.cards.lookup_key(snapshot, language)
	if Runner.opening_scene_of(snapshot).is_empty() and _saves.cards.get_card(snapshot, language, key).is_empty():
		var generation := _save_menu_generation
		_checking_load_slot = true
		_saves.cards.prioritize(snapshot, language, key)
		while _save_menu == menu and _save_menu_generation == generation \
				and is_same(snapshot, _saves.display_source(slot).get("snapshot")) and _saves.cards.pending(key):
			_saves.cards.pump_frame()
			await get_tree().process_frame
		_checking_load_slot = false
		if _save_menu != menu or _save_menu_generation != generation \
				or not is_same(snapshot, _saves.display_source(slot).get("snapshot")):
			return
		if _saves.cards.get_card(snapshot, language, key).is_empty():
			_report_unavailable_slot(save)
			return
	if save:
		_confirm_overlay_write(menu, slot)
	else:
		menu.confirm_slot(false, _load_overlay_slot.bind(snapshot, slot))


func _confirm_overlay_write(menu: SaveMenu, slot: int) -> void:
	menu.confirm_slot(true, func():
		_write_slot(slot, _config_parent)
		menu.queue_redraw())


func _report_unavailable_slot(save: bool) -> void:
	if save:
		_notice().present_key("MSG_SAVE_FAILED", [], true)
		return
	var message := "このセーブデータを読み込めませんでした。データは変更されていません。" \
		if _settings.value("ui_language") == "jp" else "This save could not be loaded. Its data was not changed."
	_notice().present(ModUiLocale.text("save.load_unavailable", message), true)


func _load_overlay_slot(snapshot: Dictionary, slot := 0) -> void:
	_load(func() -> void:
		var story := _story_screen()
		if story != null:
			story.autosave("load")
		_close_save_menu()
		if _screen.scene_file_path == ConfigScreen.resource_path:
			_close_config()
		_restore_story(snapshot, slot))


func _restore_story(snapshot: Dictionary, slot := 0) -> bool:
	var info := _load_message(slot) if slot > 0 else ""
	if _screen.scene_file_path == StoryScreen.resource_path and Runner.opening_scene_of(snapshot).is_empty() \
			and not snapshot.has("campaign") and not _screen.isolated_progress:
		var restored: bool = _screen.restore(snapshot, info)
		_screen.refresh_save_ui(restored)
		return restored
	return _start_story(snapshot, "", "", -1, null, info)


func _load_message(slot: int) -> String:
	var language := str(_settings.value("ui_language"))
	var text := Notice.text_for(GAME_ROOT, language, "MSG_SAVE_LOAD")
	if text.is_empty():
		text = "Loaded to slot %s." if language == "en" else "スロット%sをロードしました"
	return text % StorySaves.slot_label(slot)


## Loads behind the original's transition (see load_transition.gd). One load at a time.
func _load(apply: Callable) -> void:
	if has_node("LoadTransition"):
		return
	_diagnostics.mark(&"load_transition_begin")
	var transition := LoadTransition.new()
	var notice := _notice()
	notice.dismiss()
	transition.tree_exited.connect(func() -> void:
		_diagnostics.mark(&"load_transition_end")
		if is_instance_valid(notice):
			notice.set_blocked(false))
	add_child(transition)
	var settled := func() -> bool:
		return _screen == null or _screen.scene_file_path != StoryScreen.resource_path or _screen.settled()
	transition.run(func() -> void:
		notice.set_blocked(true)
		apply.call(), settled, _loading_cover())


func _save_menu_system(sequence: int) -> void:
	match sequence:
		2:
			if is_instance_valid(_save_menu) and _is_title(_screen):
				# The native title LOAD hands its already-active footer to CONFIG in this callback.
				_save_menu._set_operation(-1)
				_open_config_from_save_menu(true)
			elif is_instance_valid(_save_menu):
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
			_save_menu.confirm_action(13, "confirm_exit", 243, _exit_game)


func _open_config_from_save_menu(keep_footer := false) -> void:
	var wallpaper: Texture2D = _save_menu.wallpaper() if keep_footer and is_instance_valid(_save_menu) else null
	_close_save_menu()
	if _screen.scene_file_path != ConfigScreen.resource_path:
		_config(true, keep_footer, wallpaper)


func _leave_save_menu_for_title() -> void:
	_close_save_menu()
	if _screen.scene_file_path == ConfigScreen.resource_path:
		_close_config()
	if _screen.scene_file_path == StoryScreen.resource_path:
		_fade_to_publisher()
	elif not _is_title(_screen):
		_title()


func _story_slot_action(slot: int, save: bool, edge: bool) -> void:
	var entry := _saves.peek(slot)
	if entry.has("reason"):
		_notice().present(ModUiLocale.save_error(entry.reason), true)
		return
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
					_restore_story(entry.snapshot, slot)))


## Writes a save slot. The save it replaces is first copied to the newest Auto slot when CONFIG asks for that.
func _write_slot(slot: int, story: Control) -> void:
	var backup := StorySaves.wants(_settings, "overwrite") and _saves.stored(slot).has("snapshot")
	if (not backup or _saves.autosave_copy(slot)) and _saves.write(slot, story.snapshot(), story.card()):
		_saving_feedback("manual")
		_notice().present_key("MSG_SAVE_SAVE", [slot])
	else:
		_ui_cue("fail")
		_notice().present_key("MSG_SAVE_FAILED", [], true)
		push_warning("Could not write save slot %d" % slot)


## The story the player is in: the screen itself, or the one CONFIG or SAVE/LOAD lies over.
func _sync_story_accessibility() -> void:
	var story := _story_screen()
	if story != null:
		story.apply_accessibility(_mods.story_accessibility())


func _allows_optional_story_feedback() -> bool:
	var story := _story_screen()
	return story != null and story.optional_story_feedback_allowed()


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
			if _saves.quicksave(story.snapshot(), story.card()):
				_saving_feedback("quick")
			else:
				push_warning("Could not quicksave")
			story.refresh_save_ui(false))
		return
	var slot := StorySaves.QUICK_FIRST
	var entry := _saves.peek(slot)
	if entry.has("reason"):
		_notice().present(ModUiLocale.save_error(entry.reason), true)
		return
	if entry.has("snapshot"):
		story.confirm_action(3, "option_223", 223, func() -> void:
			_load(func() -> void:
				story.autosave("load")
				_restore_story(entry.snapshot, slot)))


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
			story.confirm_action(13, "confirm_exit", 243, _exit_game)
		21:
			var mode := int(_settings.value("window_mode"))
			if mode == 178:
				_settings.set_value("window_mode", _last_fullscreen)
			else:
				_last_fullscreen = mode
				_settings.set_value("window_mode", 178)
		26:
			var path := SystemCommands.screenshot(get_viewport())
			if not path.is_empty():
				_notice().present_key("MSG_SYSTEM_SAVE_SCREENSHOT", [path.get_file()])
		27:
			SystemCommands.fast_mode(pressed)


func _panic() -> void:
	if get_node_or_null("PanicCover") != null:
		return
	var cover := PanicCover.new()
	cover.name = "PanicCover"
	cover.setup(GAME_ROOT)
	var window := get_window()
	var title_before := window.title
	var notepad := Notice.text_for(GAME_ROOT, str(_settings.value("ui_language")), "MSG_SYSTEM_NOTEPADNAME")
	if not notepad.is_empty():
		window.title = notepad
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), true)
	cover.dismissed.connect(func() -> void:
		cover.queue_free()
		_settings.set_focused(get_window().has_focus())) # puts the master bus back as CONFIG says
	cover.tree_exited.connect(func() -> void:
		if is_instance_valid(window):
			window.title = title_before
			if is_inside_tree():
				_apply_mouse_mode(window.has_focus())
				_sync_window_frame.call_deferred())
	add_child(cover)
	_sync_window_frame()
	$GameCursor.hide()
	_apply_mouse_mode(get_window().has_focus())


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
			var problem := _saves.suspend_error(_saves.suspended()) if _saves.has_suspend() else ""
			_notice().present(tr(problem) if not problem.is_empty() else tr("Could not suspend."), true))


## The first screen after the boot movie: the title, or where the player left off. A suspended game resumes at once
## and its file is deleted; CONFIG's Autoload (row 189) loads the latest save instead.
func _first_screen(publisher_skipped := false, publisher_voice := {}) -> void:
	_title("publisher_skip" if publisher_skipped else "cold", publisher_voice)
	if _screen == null or not _is_title(_screen):
		return # Leave suspend and auto-load alone when the title could not open.
	var entry := _saves.startup_entry(int(_settings.value("option_189", 190)) == 189)
	if entry.has("reason"):
		_screen.show_message(ModUiLocale.save_error(entry.reason))
	elif entry.get("suspend", false):
		if _start_story(entry.snapshot):
			_saves.clear_suspend(entry.snapshot)
	elif entry.has("slot"):
		_restore_story(entry.snapshot, entry.slot)


func _return_to_title() -> void:
	_screen.confirm_action(12, "option_245", 245, _fade_to_publisher)


## Native TITLE confirmation closes on black for 50 cs before loading bank 0.
func _fade_to_publisher() -> void:
	_fade_to_black("TitleReturnCurtain", 30, _show_publisher)


## CFade mode 2 ends on black. TITLE uses 50 cs; cancelling the BONUS grid uses 20 cs.
func _fade_to_black(curtain_name: String, frames: int, completed: Callable) -> void:
	if has_node(NodePath(curtain_name)):
		return
	var step := roundi(clampf(float(_settings.value("option_256", 50)), 0.0, 100.0) * 32.0 / 100.0)
	var duration := Stage.transition_frames(frames, step)
	if duration == 0:
		completed.call()
		return
	var departing := _screen
	departing.set_process_input(false)
	departing.set_process_unhandled_input(false)
	departing.set_process(false)
	var cover := ColorRect.new()
	cover.name = curtain_name
	cover.color = Color.BLACK
	cover.modulate.a = 0.0
	cover.z_index = 10
	cover.focus_mode = Control.FOCUS_ALL
	add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.grab_focus()
	var close := create_tween()
	close.tween_method(func(ticks: float) -> void:
		cover.modulate.a = floorf(floorf(ticks) * 256.0 / duration) / 256.0,
		0.0, float(duration), duration / 60.0)
	close.finished.connect(func() -> void:
		cover.queue_free()
		if _screen == departing:
			completed.call())


func _close_config() -> void:
	remove_child(_screen)
	_screen = _config_parent
	_config_parent = null
	if _screen != null and _is_title(_screen):
		_screen.set_config_overlay(false)
	elif _screen != null and _screen.scene_file_path == StoryScreen.resource_path:
		_screen.reload_interface_language(str(_settings.value("ui_language")))
		_screen.set_config_overlay(false)
		_screen.set_process_input(true)
	else:
		_title()


func _on_setting_changed(key: String, _value: Variant) -> void:
	if key == "option_201":
		_settings.apply_screen_awake()
	if key == "image_cache_mb":
		_apply_cache_size()
	if key in ["window_size", "window_mode", "lock_window"]:
		var window := get_window()
		_settings.apply_display(window)
		if is_instance_valid(_window_frame):
			_window_frame.display_changed(_window_frame.effective_style(), window.content_scale_aspect)
	if key in ["window_mode", "confine_mouse_fullscreen"]:
		_apply_mouse_mode(get_window().has_focus())
	elif key == "mouse_cursor":
		_apply_cursor()
	elif key == "ui_language":
		_apply_window_title()
		if _screen != null and _screen.scene_file_path == ConfigScreen.resource_path:
			_config.call_deferred(false)


func _apply_window_title() -> void:
	if OS.has_feature("pc"):
		var names: Dictionary = ProjectSettings.get_setting("application/config/name_localized", {})
		var locale := "ja" if _settings.value("ui_language") == "jp" else "en"
		get_window().title = names.get(locale, "#AQUARIUM")


## Mobile Back is a cancel press, not a window close or a remappable mouse click.
func _on_go_back() -> void:
	if _shutting_down:
		return
	var window := get_window()
	var popup := window.get_last_exclusive_window()
	if popup != null and popup != window and popup is AcceptDialog:
		popup.notification(NOTIFICATION_WM_CLOSE_REQUEST)
		return
	if (popup == null or popup == window) and _screen is ModTitleShell and _screen.actions_available() \
			and not has_node("PanicCover") and not has_node("ModMenuTransition"):
		_screen.recovery_requested.emit()
		return
	var cancel := InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	(popup if popup != null else window).push_input(cancel, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED:
		_cursor_idle.reset()


func _on_focus(focused: bool) -> void:
	_cursor_idle.reset()
	# The cover owns the master mute until it is dismissed, even through a focus change.
	if not has_node("PanicCover"):
		_settings.set_focused(focused)
	_apply_mouse_mode(focused)


func _observe_pointer(event: InputEvent) -> void:
	if not _pointer_modality.observe(event):
		return
	var cursor: TextureRect = $GameCursor
	_cursor_idle.reset()
	if _pointer_modality.touch:
		cursor.hide()
		EmbeddedCursor.sync(get_window(), cursor)
	_apply_mouse_mode(get_window().has_focus())


func _apply_mouse_mode(focused: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if focused and _pointer_modality.touch:
		# No OS cursor (even without a loaded custom atlas), and no confinement for touch.
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		return
	var confined := focused and get_window().mode == Window.MODE_FULLSCREEN and \
		bool(_settings.value("confine_mouse_fullscreen"))
	if focused and $GameCursor.texture != null and not has_node("PanicCover"):
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN if confined else Input.MOUSE_MODE_HIDDEN
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CONFINED if confined else Input.MOUSE_MODE_VISIBLE


## "Image Cache Size": only in settings.cfg or on the command line, not in CONFIG.
func _apply_cache_size() -> void:
	StoryVisuals.cache().set_budget(Limits.image_bytes(OS.get_cmdline_user_args(), OS.has_feature("mobile"),
		_settings.value("image_cache_mb")))


func _apply_cursor() -> void:
	_cursor_idle.reset()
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


func _update_game_cursor(pointer: Vector2, focused: bool, now_usec: int) -> void:
	var cursor: TextureRect = $GameCursor
	var eligible := not _pointer_modality.touch and cursor.texture != null and focused and not has_node("PanicCover") \
		and Rect2(Vector2.ZERO, size).has_point(pointer)
	var opacity := _cursor_idle.opacity(pointer, now_usec, eligible)
	cursor.visible = opacity > 0.0
	if cursor.visible:
		cursor.self_modulate.a = opacity
		cursor.position = pointer
	EmbeddedCursor.sync(get_window(), cursor)


func _process(_delta: float) -> void:
	# Follow wall time, not the narrative's fast-forward clock. Sampling the
	# existing pointer also covers motion routed to an embedded modal window.
	_update_game_cursor(get_local_mouse_position(), get_window().has_focus(), Time.get_ticks_usec())
	if _saves != null:
		_pump_save_preview_warmup()
	# At the title and in the menus nothing else drives what was prepared ahead.
	if _screen != null and _screen.scene_file_path != StoryScreen.resource_path:
		_saves.cards.pump_frame()
		StoryVisuals.cache().pump_frame(2000)


func _pump_save_preview_warmup() -> void:
	if not is_instance_valid(_cached_save_menu):
		return
	if _screen != null and _screen.scene_file_path == StoryScreen.resource_path:
		if is_instance_valid(_save_menu) or not _screen.save_preview_idle():
			_save_preview_idle_since = -1
			_save_preview_warmup.reset(_saves)
			return
		var now := Time.get_ticks_msec()
		if _save_preview_idle_since < 0:
			_save_preview_idle_since = now
		elif now - _save_preview_idle_since >= 1200 and now >= _save_preview_next_story_tick:
			_save_preview_next_story_tick = now + 32
			# Main processes before the story. Verify the pause again after
			# the frame's story work, rather than stealing its cache pump.
			_warm_save_preview_after_story.call_deferred(_screen)
		return
	_save_preview_idle_since = -1
	if _screen == null or (not _is_title(_screen) and _screen.scene_file_path != ConfigScreen.resource_path):
		_save_preview_warmup.reset(_saves)
		return
	if not is_instance_valid(_save_menu): # A real grid promotes its own requests.
		_warm_save_preview_page(Time.get_ticks_msec())


func _warm_save_preview_after_story(story: Control) -> void:
	if _screen != story or not is_instance_valid(_cached_save_menu) or is_instance_valid(_save_menu) \
			or not story.save_preview_idle():
		_save_preview_idle_since = -1
		_save_preview_warmup.reset(_saves)
		return
	_warm_save_preview_page(Time.get_ticks_msec())
	_saves.cards.pump_frame(false) # defer the derived catalogue write to non-story UI
	StoryVisuals.cache().pump_frame(500)


func _warm_save_preview_page(now: int) -> void:
	_save_preview_warmup.prepare(_saves, _cached_save_language, _cached_save_menu.current_page())
	_save_preview_warmup.pump(_saves, _menu_visuals, now)


## "Autosave when exiting the game": not when it closes through Suspend, whose own save is the one that counts.
func _autosave_on_exit() -> bool:
	var story := _story_screen()
	return not _suspended and story != null and story.autosave("exit")


func _exit_game() -> void:
	if _shutting_down:
		return
	_shutting_down = true
	SystemCommands.fast_mode(false) # The farewell takes input, including Fast Mode key releases.
	# Save the moment the player accepted EXIT, not a later AUTO line under the farewell.
	_autosave_on_exit()
	if int(_settings.value("exit_message")) == 0:
		get_tree().quit()
		return
	_stop_menu_voice()
	var speed := roundi(clampf(float(_settings.value("option_256", 50)), 0.0, 100.0) * 32.0 / 100.0)
	for screen: Control in [_screen, _config_parent]:
		if is_instance_valid(screen) and _is_title(screen):
			screen.prepare_for_exit()
	var story := _story_screen()
	if story != null:
		story.get_node("Audio").fade_for_exit(GameExit.audio_seconds(speed))
		story.process_mode = Node.PROCESS_MODE_DISABLED
	var farewell := GameExit.new()
	farewell.name = "GameExit"
	add_child(farewell)
	farewell.start(GAME_ROOT, int(_settings.value("system_voice_enabled")) == 545, speed)


func _exit_tree() -> void:
	ModUiLocale.select(null, "")
	UiFont.set_optional_fallback(GAME_ROOT, null)
	if FidelityTrace.enabled:
		FidelityTrace.stop()
	if not _shutting_down:
		_autosave_on_exit()
	_progress.flush()
	_stop_story_data()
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
	if (_cursor_atlas != null or _pointer_modality.touch) and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _show(screen: Control, keep_menu_voice := false) -> void:
	Feedback.publish("lifecycle", "cancel_story")
	if FidelityTrace.enabled:
		FidelityTrace.context(screen.scene_file_path)
		FidelityTrace.record("screen", screen.scene_file_path)
	if not keep_menu_voice:
		_stop_menu_voice()
	if _screen != null:
		remove_child(_screen)
		_screen.queue_free()
	_screen = screen
	if _window_frame != null and screen.scene_file_path == InstallScreen.resource_path:
		_window_frame.apply({})
	add_child(screen)
	_sync_window_frame()
	if _is_title(screen) or screen.scene_file_path == InstallScreen.resource_path:
		_diagnostics.attach_surface(screen)
		if _is_title(screen):
			_diagnostics.mark(&"title_attached")


func _sync_window_frame() -> void:
	var style := _mods.window_frame_style() if _window_frame_ready and _mods != null and is_instance_valid(_screen) \
		and not has_node("PanicCover") and _screen.scene_file_path != InstallScreen.resource_path else {}
	if _window_frame == null and not style.is_empty():
		_window_frame = FrameHost.new()
		_window_frame.name = "WindowFrame"
		_window_frame.attach(get_window(), self)
	if _window_frame != null:
		_window_frame.apply(style)


## Sample counts and screen state only while recording is active.
func _performance_sample() -> Dictionary:
	var data := StoryVisuals.cache().diagnostics()
	data["game_cursor_visible"] = $GameCursor.is_visible_in_tree()
	data["cursor_inside"] = Rect2(Vector2.ZERO, size).has_point(get_local_mouse_position())
	data["ui_textures_built"] = Assets.built
	data["preparation_workers"] = _preparation.running()
	if is_instance_valid(_save_menu):
		data["screen"] = "title_save_load" if _is_title(_screen) else "config_save_load"
	elif _screen is ExtraScreen:
		data["screen"] = "bonus"
	elif _screen is ModTitleShell:
		data["screen"] = "title"
	elif is_instance_valid(_screen):
		match _screen.scene_file_path:
			"res://story/story_screen.tscn":
				var menu := _screen.get_node_or_null("SaveMenu") as Control
				data["screen"] = "story_save_load" if menu != null and menu.is_visible_in_tree() else "story"
			"res://config/config_screen.tscn": data["screen"] = "config"
			"res://title/title_screen.tscn": data["screen"] = "title"
			"res://installation/install_screen.tscn": data["screen"] = "installer"
			"res://boot/boot_screen.tscn": data["screen"] = "publisher"
			_: data["screen"] = "other"
	return data
