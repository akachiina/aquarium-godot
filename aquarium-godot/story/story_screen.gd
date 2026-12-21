extends Control
## The story, drawn with the installed game's presentation assets. The runner says where it is.

signal exit_requested
signal config_requested
signal title_requested
## The script itself went back to the title (LoadScript "Title.bin"): no question to the player.
signal story_ended
signal previous_start(target: Dictionary, history: Array)
## Quicksave (true) or Quickload (false), asked by a shortcut; the app owns the slots' confirmation and the load.
signal quick_requested(save: bool)
signal save_feedback(kind: String)
signal save_menu_feedback(save: bool, play_select: bool)
signal system_requested(command: int, pressed: bool)
signal suspend_requested
signal slot_requested(slot: int, save: bool, edge: bool)

const Feedback := preload("res://presentation/feedback_events.gd")
const PerfCapture := preload("res://diagnostics/performance_capture.gd")

const Assets := preload("res://presentation/game_assets.gd")
const Table := preload("res://config/button_table.gd")
const TouchGestures := preload("res://story/touch_gestures.gd")
const Settings := preload("res://config/settings.gd")
const Library := preload("res://story/story_library.gd")
const ModSurfaces := preload("res://mods/mod_surfaces.gd")
const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
const Runner := preload("res://story/story_runner.gd")
const BackHistory := preload("res://story/story_back_history.gd")
const InfoMessage := preload("res://presentation/system_notice.gd")
const UiSounds := preload("res://presentation/ui_sounds.gd")
const Lookahead := preload("res://story/story_lookahead.gd")
const RUSH_MSEC := 500 # advances closer than this are a reader in a hurry
const SpritePages := preload("res://presentation/sprite_pages.gd")
const StoryPanels := preload("res://story/story_panels.gd")
const SaveCards := preload("res://story/story_save_cards.gd")
const MenuAssets := preload("res://story/save_menu_assets.gd")
const Saves := preload("res://story/story_saves.gd")
const ModUiLocale := preload("res://presentation/ui_locale.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const AssignmentPanel := preload("res://config/assignment_panel.gd")
const Progress := preload("res://story/story_progress.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Stage := preload("res://story/story_stage.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Message := preload("res://story/story_message.gd")
const TimeGauge := preload("res://story/story_time_gauge.gd")
const BgmName := preload("res://story/story_bgm_name.gd")
const MessageIcons := preload("res://story/message_icons.gd")
const SequentialFade := preload("res://presentation/sequential_fade.gd")
const DialogueView := preload("res://story/dialogue_view.gd")
const Choice := preload("res://story/story_choice.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const SCREEN := Vector2(1920, 1080)
const HOLD_RING_DIAMETER_DP := 72.0
const HOLD_RING_FALLBACK_RADIUS := 96.0
const HOLD_RING_MAX_RADIUS := 170.0
const HOLD_RING_ONSET_MS := 120
const WORK_USEC := 4000 # a frame's share of preparing what comes, while the story plays
const HELD_WORK_USEC := 12000

var _settings: Settings
var _asset_root := ""
var _ui_language := ""
var _save_cards: SaveCards
var _font: Font
var story_locale_font: Font
var _bgm_name: BgmName
var _bgm_menu_open := false
var _message_icons: MessageIcons
var _dialogue := DialogueView.new()
var _visuals := Visuals.new()
var _message_window := SpritePages.new()
var _runner: Runner
var _upcoming := {} # what the next advance would bring
## What the player has read and unlocked, shared by every screen and kept apart from the saves.
var progress := Progress.new()
var isolated_progress := false
var mod_event := Callable()
var mod_surfaces: ModSurfaces
var _mod_shortcuts: HBoxContainer
var _mod_touch_index := -1
var _mod_mouse_down := false
## Where a new story begins: the opening, or the additional episode.
var first_scene := Library.FIRST_SCENE
## Null keeps the pre-existing behavior for saves without a native checkpoint history.
var back_history: Variant = null
var previous_info := ""
var _info: InfoMessage
var _failure_sounds: UiSounds
var opening_crossfade := -1 # the opening menu has already waited for this cue
## Loading an existing slot restores its beat without running the first beat of a new game.
var begin_on_ready := true
## The keyboard commands of CONFIG's assignment page, as the original ships them (keycommand.dat).
var key_defaults: Array = []
## True while the story is an event replayed from BONUS: it writes nothing to the global progress and takes no
## autosave (the original's `DisableSave`), so replaying can unlock nothing and costs no slot.
var replay := false
## A bound for "Jump to next choice": a scene that never asks stops the jump rather than hangs it.
const JUMP_LIMIT := 5000
var _event_autosave := false # AutoSave(0) was reached: it is taken once the first message of the event is up
var _marked := {} # the line ids already given to the progress
var _read_check := true # 0x88 / 0x89: lines shown while it is off are not marked as read
var _viewed_line := false
var _rule_page := -1
var _rule_origin := Vector2.ZERO
var _rule_alpha: Dictionary[int, float] = {}
var _rule_fading := false
var _rule_snap := false
## True while the screen asked for is still being built: nothing advances until it can be whole.
var waiting := false
var _under_config := false # CONFIG is open over the story
var _under_menu := false # the app's SAVE/LOAD is open over the story
var _after_wait := Callable()
var _unshown := false # the runner has moved to a line the screen does not show yet
var _lookahead: Lookahead
var _last_advance_msec := -100000
var _notice := "" # why the story cannot go on, while it is shown
var _confirm_action: Callable
var _confirm_preference := ""
var _confirm_option := 0
var _interface_hidden := false
const GESTURE_DISTANCE := 60.0 # pixels the right button must travel to be a gesture (not measured in the original)
var _gesture_from := Vector2(-1e9, -1e9)
var _touch := TouchGestures.new()
## Optional effective policy from the host. Empty leaves native input untouched.
var mod_touch_policy := Callable()
var _touch_policy := preload("res://story/touch_policy.gd").new()
var _hold_ms := 450
var _hold_indicator: Node2D
var _hold_ring_radius := HOLD_RING_FALLBACK_RADIUS
## HideMenu / ShowMenu (the engine variable メニュー表示): while hidden the system bar is gone and only the keys and
## clicks that go on with the story answer.
var _menu_hidden := false
var _message := Message.new()
var _reading_palette := "original"
var _message_instant := true # the next drawing shows the window without animating it
var _speed_mode := ""
var _skip_scope := "" # "", "viewed" or "all": what a command forced on skipping
var _hold_fast := false
var _hold_skip := false # skipping lasts while the command's key or button is held
var _speed_bar := "" # the mode whose bar the panels show: none while a menu waits
var _stick := 0 # the direction the controller stick is held in
var _wait_seconds := 0.0
var _stage := Stage.new()
var _view: StageView
var _choice := Choice.new()
var _saves: Saves
var _voice_gauge: TimeGauge
var _auto_gauge: TimeGauge
var _auto_wait_limit := 1.0
var _voice_pending := false
var _voice_epoch := 0
var _backlog_voice_epoch := -1
var _line_voice_started := false # belongs to this beat, even after the clip finishes
var _title_pending := false # the story's last cues are playing; the title screen follows
var _after_pending := false # the held line's trailing cues have not started
var _trailing := false # cues run while the line stays on screen

# The reveal lives in the DialogueView; these keep the screen's (and the tests') names for it.
var _reveal_ticks: float:
	get: return _dialogue.reveal_ticks
	set(value): _dialogue.reveal_ticks = value
var _reveal_end: int:
	get: return _dialogue.reveal_end
	set(value): _dialogue.reveal_end = value
var _glyphs: Object:
	get: return _dialogue.glyphs
var _segment: int:
	get: return _dialogue.segment
	set(value): _dialogue.segment = value


## The interface pictures the story, its menus and the history draw, for preparing them beforehand.
static func pictures(root: String, language: String) -> Array:
	var names: Array = []
	for atlas: String in ["checkwindow", "controlbar", "quickconfigbar", "slider", "speedcontrolbar", "save",
			"tabbar", "systembar", "newicon", "backlog"]:
		names.append_array(StoryPanels.atlas_pictures(root, atlas, language))
	return names + ["messagewindow", "loadbase", "savebase", "backlog", "advselectbase", "helpchip"].map(
		func(picture: String) -> String: return "system/" + picture)


func setup(assets: Assets, settings: Settings, language: String, saves: Saves, ui_language := "") -> bool:
	_settings = settings
	_asset_root = assets.root
	_ui_language = language if ui_language.is_empty() else ui_language
	if not _load_font(assets.root):
		return false
	if not _visuals.setup(assets.root) or not _message_window.open(assets.root.path_join("system/messagewindow.spm")):
		return false
	var message_texture := Assets.ui_image("system/messagewindow")
	if message_texture == null:
		return false
	_message_window.set_texture("messagewindow.png", message_texture)

	_runner = Runner.new(language)
	var opening := Library.scene(language, first_scene)
	if not opening.ok:
		push_error(opening.error)
		return false
	var inks := Table.new().load_table(assets.root.path_join("config/fontcolor.dat"))
	if not inks.ok or inks.rows.size() < 6:
		return false
	if story_locale_font != null:
		_dialogue.locale_font = story_locale_font
		_dialogue.locale_base = UiFont.stock_font(assets.root)
	_dialogue.setup(_font, inks.rows, settings, self, _line)
	# An @t mark follows the line's own voice only (FUN_00686470 compares the playing voice with the line's).
	_dialogue.voice_clock = func() -> int:
		return $Audio.voice_position_ms() if not str(_line().get("voice", "")).is_empty() else -1
	_dialogue.voice_seek = func(milliseconds: int) -> void: $Audio.seek_voice(milliseconds)
	var confirmation_atlas := StoryPanels.load_atlas(assets.root, "checkwindow", _ui_language)
	var table := _load_buttons(_ui_language)
	if confirmation_atlas == null or not table.ok or table.rows.size() < 145:
		return false
	$Confirmation.setup(confirmation_atlas, table.rows.slice(142, 145))
	$Confirmation.answered.connect(_answer_confirmation)
	$Confirmation.visibility_changed.connect(_sync_panel_coverage)
	$Audio.setup(assets.root, settings)
	_lookahead = Lookahead.new(_visuals, $Audio, _dialogue.glyphs, ink_of)
	_stage.sound_requested.connect($Audio.play_effect)
	_stage.authored_feedback.connect(_authored_feedback)
	_stage.script_voice_requested.connect($Audio.play_voice)
	_stage.loop_requested.connect($Audio.play_loop)
	_stage.fade_out_requested.connect($Audio.fade_out)
	_stage.music_volume_requested.connect($Audio.fade_music_volume)
	_stage.music_fade_play_requested.connect(_play_music_fade)
	_view = StageView.new()
	_view.setup(_stage, _visuals)
	add_child(_view)
	move_child(_view, 0)
	add_child(_message)
	move_child(_message, 1)
	_message.setup(_paint_box, _paint_text, _paint_box_marks)
	_saves = saves
	if not _choice.setup(assets.root, _font):
		return false
	_choice.name = "Choice"
	_choice.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice.hide()
	add_child(_choice)
	move_child(_choice, 1)
	if not $Panels.setup(assets.root, _ui_language, settings, _font):
		return false
	_save_cards = SaveCards.new($Panels.save_atlas(), saves, _font, _visuals, _ui_language)
	$Panels.save_cards = _save_cards
	$SaveMenu.lock_requested.connect(saves.toggle_lock)
	$Panels.slot_lock_requested.connect(saves.toggle_lock)
	$Panels.slot_failed.connect(_panel_failure)
	if not $SaveMenu.setup(assets.root, _ui_language, table.rows, _save_cards, _settings, _font):
		return false
	$Panels.new_icon = $SaveMenu.shared_assets().new_icon
	return $SaveMenu.setup_confirmation(assets.root, _ui_language) \
		and $Backlog.setup(assets.root, _ui_language, _font, _dialogue, table.rows, _settings)


func _load_buttons(language: String) -> Dictionary:
	return Table.new().load_table(Localized.table(_asset_root, language, "button.dat"))


## CONFIG's language changes the menus, not the installed script chosen at START/EXTRA.
func reload_interface_language(language: String) -> void:
	if language == _ui_language:
		return
	var table := _load_buttons(language)
	var atlas := StoryPanels.load_atlas(_asset_root, "checkwindow", language)
	if not table.ok or atlas == null:
		push_warning("Could not change the story interface language to " + language)
		return
	if not $Panels.setup(_asset_root, language, _settings, _font) \
			or not $SaveMenu.setup(_asset_root, language, table.rows, _save_cards, _settings, _font) \
			or not $SaveMenu.setup_confirmation(_asset_root, language) \
			or not $Backlog.setup(_asset_root, language, _font, _dialogue, table.rows, _settings):
		push_warning("Could not change the story interface language to " + language)
		return
	$Panels.new_icon = $SaveMenu.shared_assets().new_icon
	_ui_language = language
	$Confirmation.set_message_atlas(atlas)
	_save_cards.set_language(language)
	if _bgm_name != null:
		_bgm_name.set_language(language)

func _ready() -> void:
	_stage.audit_presentation = true
	get_window().focus_exited.connect(_interrupt_input)
	tree_exiting.connect(func() -> void:
		if _hold_fast:
			release_command(27)) # Engine time outlives this screen.
	_settings.changed.connect(_on_story_setting_changed)
	_apply_stand_speed()
	_apply_message_speed()
	_apply_effect_speed()
	$Panels.control_pressed.connect(_on_control_pressed)
	$Panels.speed_closed.connect(_set_speed_mode.bind(""))
	$Panels.slot_requested.connect(func(slot: int, save: bool): slot_requested.emit(slot, save, true))
	$SaveMenu.slot_requested.connect(func(slot: int, save: bool): slot_requested.emit(slot, save, false))
	$SaveMenu.system_requested.connect(_on_save_menu_system)
	$SaveMenu.mode_selected.connect(save_menu_feedback.emit)
	$SaveMenu.visibility_changed.connect(_save_menu_visibility_changed)
	$Audio.voice_started.connect(_on_voice_started)
	$Backlog.voice_requested.connect(_backlog_voice)
	$Backlog.visibility_changed.connect(_backlog_visibility_changed)
	$Backlog.jump_requested.connect(_backlog_jump)
	$Backlog.system_requested.connect(_on_backlog_system)
	if mod_surfaces != null:
		$SaveMenu.mod_surfaces = mod_surfaces
		$Backlog.mod_surfaces = mod_surfaces
		_choice.configure_mod_view(mod_surfaces)
		_message.configure_mod_backdrop(mod_surfaces)
		_refresh_reading_palette()
		$Backlog.mod_action_gate = func() -> bool: return not _stage.input_locked
		_mount_mod_shortcuts()
	_sync_message_icons()
	_sync_line_rules()
	if (OS.has_feature("android") or OS.has_feature("ios")) and mod_touch_policy.is_valid():
		$Panels.set_touch_layout(mod_touch_policy.call())
	if begin_on_ready and _runner.lines.is_empty():
		_begin()


func _mount_mod_shortcuts() -> void:
	var target := "story.hud/quick_actions"
	if not mod_surfaces.has_slot_content(target):
		return
	var rail := HBoxContainer.new()
	rail.name = "ModQuickActions"
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var factor: float = mod_surfaces.property_value("story.hud", "shortcuts_scale")
	rail.scale = Vector2(factor, factor)
	rail.position = Vector2(32, 32)
	var mounted := mod_surfaces.mount(target, rail, {"actions": {
		"available": _mod_story_action_available, "invoke": _invoke_mod_story_action}})
	if mounted == 0:
		rail.free()
		return
	_mod_shortcuts = rail
	add_child(rail)
	_sync_mod_shortcuts()


func _mod_story_controls_available() -> bool:
	return is_inside_tree() and is_visible_in_tree() and not is_queued_for_deletion() \
		and not covered() and not _menu_hidden and not _interface_hidden and not waiting and not _stage.input_locked \
		and not _stage.full_movie_takes_input()


func _mod_story_action_available(action: String) -> bool:
	return _mod_shortcuts != null and _runner != null and _mod_story_controls_available() and not _unshown and not presenting() \
		and action in ["story.quick_save", "story.quick_load"]


func _invoke_mod_story_action(action: String) -> bool:
	if not _mod_story_action_available(action):
		return false
	return run_command(13 if action == "story.quick_save" else 14)


func _sync_mod_shortcuts() -> void:
	if _mod_shortcuts != null:
		_mod_shortcuts.visible = _mod_story_controls_available()


func _route_mod_shortcuts(event: InputEvent) -> bool:
	_sync_mod_shortcuts()
	if not _mod_shortcuts.visible:
		return false
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		var local: Vector2 = _mod_shortcuts.get_global_transform_with_canvas().affine_inverse() * event.position
		var inside := Rect2(Vector2.ZERO, _mod_shortcuts.size).has_point(local)
		if event is InputEventScreenTouch:
			if event.pressed and inside and _mod_touch_index == -1:
				_mod_touch_index = event.index
				_touch.cancel()
				_choice.cancel_contact()
			if _mod_touch_index != event.index:
				return false
			if not event.pressed:
				_mod_touch_index = -1
			return true
		if event is InputEventScreenDrag:
			return event.index == _mod_touch_index
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var captured := _mod_mouse_down
			_mod_mouse_down = event.pressed and inside
			if captured or _mod_mouse_down:
				return true
		return inside or _mod_mouse_down
	var focus := get_viewport().gui_get_focus_owner()
	return focus != null and _mod_shortcuts.is_ancestor_of(focus) and (event.is_action("ui_accept") \
		or event.is_action("ui_up") or event.is_action("ui_down") or event.is_action("ui_left") \
		or event.is_action("ui_right") or event.is_action("ui_focus_next") or event.is_action("ui_focus_prev"))


func _on_voice_started(player: AudioStreamPlayer) -> void:
	_voice_epoch += 1
	if int(_settings.value("option_152")) != 152:
		return
	if _time_gauge_covered() and (_voice_gauge == null or not _voice_gauge.is_processing()):
		return # A voice played from a covered screen does not create a gauge.
	if _voice_gauge == null:
		_voice_gauge = _mount_time_gauge("VoiceGauge", TimeGauge.VOICE_FIELDS, 152, $Audio.voice_fraction)
	if _voice_gauge != null:
		_voice_gauge.watch_voice(player)


func _mount_time_gauge(gauge_name: String, fields: int, option: int, clock: Callable) -> TimeGauge:
	var gauge := TimeGauge.new()
	if not gauge.setup(_asset_root, _ui_language, _settings, fields, option, clock, _time_gauge_covered):
		gauge.free()
		return null
	gauge.name = gauge_name
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge.hide()
	add_child(gauge)
	move_child(gauge, $Panels.get_index())
	gauge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return gauge


func _time_gauge_covered() -> bool:
	return covered() or _interface_hidden


func _auto_wait_fraction() -> float:
	if _speed_mode != "auto_speed" or _wait_seconds <= 0.0 or not _runner.choice.is_empty():
		return -1.0
	return _wait_seconds * 60.0 / _auto_wait_limit


## The original append prefix: black row, no standing sprite, then B4(20, 0).
## Only recognize that first black transition, never a later fade or a different prefix.
static func extra_opening_crossfade(cues: Array) -> int:
	const BLACK_PREFIX := [
		{"c": "background", "gray": false, "row": 797, "x": 0, "y": 0, "zoom": 100},
		{"c": "zoom", "zoom": 100},
		{"c": "pan", "ease": 0, "frames": 0, "wait": false, "x": 0, "y": 0},
		{"c": "stand_erase", "ease": 0, "frames": 12, "place": -1, "to": 0, "wait": true},
		{"c": "crossfade", "frames": 12, "wait": true},
	]
	for index in cues.size():
		if cues[index].c in ["read_check", "autosave", "cancel_jump", "progress"]:
			continue
		var prefix := cues.slice(index, index + BLACK_PREFIX.size())
		# Provenance is diagnostic metadata, not part of the authored cue.
		for i in prefix.size():
			if prefix[i].has("audit_origin"):
				prefix[i] = prefix[i].duplicate()
				prefix[i].erase("audit_origin")
		return index + BLACK_PREFIX.size() - 1 if prefix == BLACK_PREFIX else -1
	return -1


func _begin() -> void:
	var fresh := Stage.new().state()
	var step := _runner.start(first_scene)
	if step.kind != "line":
		_present(step)
		return
	if opening_crossfade >= 0 and opening_crossfade == extra_opening_crossfade(step.cues):
		# Commit the new picture without waiting for the same transition again.
		var spent: Dictionary = step.cues[opening_crossfade].duplicate()
		spent.frames = 0
		step.cues[opening_crossfade] = spent
	_unshown = true
	_when_ready(Runner.pictures_of(fresh, step.cues + step.line.after), func() -> void:
		_unshown = false
		_present(step), step.line)


## Runs `then` once `pictures` and the text of `line` can be drawn; until then the screen stays as it is. Only the latest
## request counts: loading or jumping elsewhere forgets what was being waited for.
func _when_ready(pictures: Array, then: Callable, line := {}) -> void:
	waiting = false
	_after_wait = Callable()
	_lookahead.prepare_turn(pictures, line.get("text", ""), ink_of(line.get("character", -1)),
		str(line.get("portrait", "")))
	if _lookahead.turn_ready():
		then.call()
		_lookahead.finish_turn()
		return
	waiting = true
	_after_wait = then
	set_process(true)


## Whether the story is going by too fast for reading ahead a little.
func _rushing() -> bool:
	return _speed_mode == "skip_speed" or _speed_mode == "auto_speed" \
		or Time.get_ticks_msec() - _last_advance_msec < RUSH_MSEC


func _read_ahead() -> void:
	_lookahead.update(_runner, _rushing())
	set_process(true)


func _on_story_setting_changed(key: String, _value: Variant) -> void:
	if key in ["textbox_opacity", "option_297"] or key.begins_with("text_red_") \
			or key.begins_with("text_green_") or key.begins_with("text_blue_"):
		queue_redraw()
	elif key == "option_154" and _auto_gauge != null and int(_value) != 154:
		_auto_gauge.stop()
	elif key in ["option_167", "option_169"]:
		_sync_message_icons()
		queue_redraw()
	elif key == "option_171":
		_sync_line_rules(true)
	elif key == "option_156":
		if int(_value) == 156:
			_present_bgm_name($Audio.playing_music_track(), false)
		elif _bgm_name != null:
			_bgm_name.clear()
	elif _bgm_name != null and key == "ui_language":
		_bgm_name.set_language(str(_value))
	elif _bgm_name != null and _bgm_name.visible and key in ["text_bold", "text_gradient", "text_outline",
			"text_shadow", "text_font", "text_font_family"]:
		_bgm_name.refresh_style()
	elif key == "option_258":
		_apply_message_speed()
	elif key == "option_257":
		_apply_stand_speed()
	elif key == "option_256":
		_apply_effect_speed()
	elif key == "text_speed" and _reveal_ticks < _reveal_end:
		var fraction := _reveal_ticks / float(_reveal_end)
		_begin_reveal()
		_reveal_ticks = fraction * _reveal_end


func _sync_message_icons() -> void:
	var standby := int(_settings.value("option_169")) == 169 and not _interface_hidden
	var viewed := int(_settings.value("option_167")) == 167
	if (standby or viewed) and _message_icons == null:
		var mark := MessageIcons.new()
		if not mark.setup(_asset_root, Assets.ui_image("system/messagewindow"), _standby_waiting):
			mark.free()
			return
		mark.name = "MessageIcons"
		add_child(mark)
		move_child(mark, _message.get_index() + 1)
		mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_message_icons = mark
	if _message_icons != null:
		_message_icons.set_enabled(standby)


func _standby_waiting() -> bool:
	return _stage.window and not covered() and not waiting and not _unshown and not _interface_hidden \
		and not presenting() and not _stage.busy() and not _message.holding() and _runner.choice.is_empty() \
		and not _dialogue.current_text().strip_edges().is_empty() and _dialogue.complete()


func _sync_line_rules(snap := false) -> void:
	if int(_settings.value("option_171")) != 171:
		_rule_alpha.clear()
		_rule_fading = false
		queue_redraw()
		return
	if _rule_page < 0:
		var data := Table.new().load_table(_asset_root.path_join("config/system.dat"))
		if not data.ok or data.rows.is_empty() or data.rows[0].size() <= 907:
			return
		var row: Array = data.rows[0]
		_rule_page = _message_window.first_page(int(row[339]))
		_rule_origin = Vector2(int(row[340]) + int(row[344]), int(row[341]) + int(row[345])
			+ maxi(int(row[350]), int(row[907])) + int(row[863]) + 2)
	_rule_snap = snap
	set_process(true)
	queue_redraw()


func _line_rules_visible() -> bool:
	return _rule_page >= 0 and int(_settings.value("option_171")) == 171 and _stage.window \
		and not covered() and not waiting and not _unshown and not _message.holding() \
		and not presenting() and _notice.is_empty() and _runner.choice.is_empty() and _message.alpha > 0.0 and _message_wanted()


func _tick_line_rules(ticks: float) -> void:
	_rule_fading = false
	if not _line_rules_visible():
		return
	var duration := maxi(1, (32 - _message.speed) / 2)
	var snap := _rule_snap or _speed_mode == "skip_speed"
	var changed := false
	for row: int in _dialogue.underline_rows():
		var old: float = _rule_alpha.get(row, 0.0)
		var next := 1.0 if snap else move_toward(old, 1.0, ticks / float(duration))
		_rule_alpha[row] = next
		changed = changed or next != old
		_rule_fading = _rule_fading or next < 1.0
	_rule_snap = false
	if changed:
		queue_redraw()


## CONFIG's "Textbox" speed (button.dat row 258), 0 to 100.
func _apply_message_speed() -> void:
	_message.speed = roundi(clampf(float(_settings.value("option_258", 50)), 0.0, 100.0) * 32.0 / 100.0)


## CONFIG's "Screen" speed (button.dat row 256, DAT_009b15cc), 0 to 100. Row 255 only writes all four.
func _apply_effect_speed() -> void:
	_stage.effect_speed = roundi(clampf(float(_settings.value("option_256", 50)), 0.0, 100.0) * 32.0 / 100.0)


## CONFIG's speed for standing sprite effects (button.dat row 257), 0 to 100.
func _apply_stand_speed() -> void:
	_stage.stand_speed = roundi(clampf(float(_settings.value("option_257", 50)), 0.0, 100.0) * 32.0 / 100.0)


func _begin_reveal() -> void:
	_dialogue.begin_reveal()
	_update_processing()
	queue_redraw()


func _update_processing() -> void:
	set_process(_touch_policy.pending() or _stage.animating() or _stage.pulsing() or _message.moving() or _dialogue.moving() \
		or (_rule_fading and _line_rules_visible()) \
		or not _speed_mode.is_empty() or _line_advances_itself() or waiting or _voice_pending or _lookahead.busy() \
		or _title_pending or not previous_info.is_empty())


## A line marked @a goes on by itself the way Auto mode does (see StoryLibrary._markup).
func _line_advances_itself() -> bool:
	return bool(_dialogue.line().get("auto_advance", false))


## Whether what was last asked for is on the screen.
func settled() -> bool:
	return not waiting and not _unshown


## Optional background work may use a fully settled reading pause.
## Ordinary story processing already covers effects, holds, auto/skip,
## glyphs, voice preparation and the next line's lookahead.
func save_preview_idle() -> bool:
	return is_node_ready() and is_visible_in_tree() and settled() and not covered() \
		and not is_processing() and not replay and not $Audio.voice_playing() and not $Audio/Effect.playing


## True while the picture is still changing before the line may appear.
func presenting() -> bool:
	return (_stage.busy() and not _trailing) or _waiting_for_voice()


## The line on screen; {} before the story starts.
func _line() -> Dictionary:
	return {} if _runner == null or _runner.lines.is_empty() else _runner.lines.back()


func _stops() -> Array:
	return _dialogue.stops()


## Shows the whole line at once, past all its pauses.
func _finish_line() -> void:
	_segment = _stops().size()
	_begin_reveal()
	_finish_reveal()


func _process(delta: float) -> void:
	_tick_touch_hold()
	# A screen held for something has nothing else to do with its frame.
	_lookahead.work(HELD_WORK_USEC if waiting else WORK_USEC)
	if waiting:
		if _lookahead.turn_ready():
			if covered(): # what was asked for happens where the player can see it
				return
			waiting = false
			var continuation := _after_wait
			_after_wait = Callable()
			continuation.call()
			_lookahead.finish_turn()
		return
	if $SaveMenu.visible or $Confirmation.visible or $Backlog.visible:
		return
	if _title_pending and not _stage.busy() and not _stage.animating():
		_title_pending = false
		story_ended.emit()
		return
	if _stage.animating() or _stage.pulsing():
		var held := _stage.busy()
		_stage.advance(minf(delta, 1.0 / 30.0) * 60.0)
		_refresh_stage()
		if held and not _stage.busy() and not _trailing:
			_show_line()
	if _voice_pending and not _stage.busy():
		if covered():
			return
		_show_line()
	if _message.moving():
		var holding := _message.holding()
		_message.advance(minf(delta, 1.0 / 30.0) * 60.0)
		if holding and not _message.holding():
			queue_redraw()
	if presenting():
		return
	if not previous_info.is_empty():
		_show_info(previous_info)
		previous_info = ""
	if _message.holding():
		return
	var revealing := _dialogue.moving()
	var ticks := minf(delta, 1.0 / 30.0) * 60.0
	if revealing:
		_dialogue.advance(ticks)
	_tick_line_rules(ticks)
	if revealing:
		queue_redraw()
		return
	var mode := _speed_mode
	if mode.is_empty() and _line_advances_itself():
		mode = "auto_speed"
	if mode.is_empty():
		_update_processing()
		return
	if not _runner.choice.is_empty(): # the mode waits for the player and goes on afterwards
		return
	if not is_processing_input() or _interface_hidden or $SaveMenu.visible \
			or $Confirmation.visible or $Backlog.visible:
		return
	var paused := _segment < _stops().size()
	# Auto and skip end where the story cannot go on, and skip also before unread text.
	var coming: String = _upcoming.get("kind", "")
	if not paused and (coming not in ["line", "choice"] or (coming == "line" and mode == "skip_speed" \
			and _skips_viewed_only() and not progress.is_read(_upcoming.line.id, _runner.language))):
		_set_speed_mode("")
		return
	_wait_seconds += delta
	# The count runs from the end of the reveal, voice or not; Auto then also waits for the voice to end
	# (FUN_005b3ee0).
	var wait_frames := mode_wait_frames(mode)
	# A scripted @a can advance on the Auto clock without showing its gauge (FUN_005b3ee0).
	if _speed_mode == "auto_speed" and int(_settings.value("option_154")) == 154:
		_auto_wait_limit = wait_frames
		if _auto_gauge == null:
			_auto_gauge = _mount_time_gauge("AutoGauge", TimeGauge.AUTO_FIELDS, 154, _auto_wait_fraction)
		if _auto_gauge != null and not _auto_gauge.is_processing():
			_auto_gauge.wake()
	if _wait_seconds * 60.0 < wait_frames or (mode == "auto_speed" and $Audio.voice_playing()):
		return
	if paused:
		_next_segment()
	else:
		_advance()


## Engine frames Auto or Skip waits on a shown line. Auto: (N + 100) * (32 - speed) / 20 + 1, N the half glyphs
## shown so far (the message counts 2 for a full glyph, FUN_00682cd0) and speed CONFIG's 0 to 32 (FUN_005b3ee0).
## Skip goes on every 9 - level frames, level 1 + CONFIG's speed (FUN_005aaaf0); the slider's range (taken as
## 0 to 8 here) is not confirmed.
func mode_wait_frames(mode: String) -> float:
	var setting := float(_settings.value(mode, 50))
	if mode != "auto_speed":
		return skip_wait_frames(setting)
	var shown := current_text()
	var stops := _stops()
	if _segment < stops.size():
		shown = _shown_part(shown, int(stops[_segment]))
	return auto_wait_frames(shown, setting)


static func auto_wait_frames(shown: String, setting: float) -> float:
	return float(SequentialFade.auto_hold_ticks(shown, setting))


static func skip_wait_frames(setting: float) -> float:
	return float(maxi(9 - (1 + roundi(clampf(setting, 0.0, 100.0) * 8.0 / 100.0)), 1))


## The text up to the `glyphs`-th drawn glyph (spaces and breaks draw none).
static func _shown_part(text: String, glyphs: int) -> String:
	var count := 0
	for index in text.length():
		if count >= glyphs:
			return text.left(index)
		if text[index] != " " and text[index] != "\n":
			count += 1
	return text


func current_text() -> String:
	return _dialogue.current_text()


## Snapshot the authored music selection for the CONFIG preview, even during an audio fade.
func config_sample_track() -> int:
	return _stage.music


func save_visuals() -> Visuals:
	return _visuals


func save_menu_assets() -> MenuAssets:
	return $SaveMenu.shared_assets()


## The live footer passes from the embedded menu to CONFIG; its body must not keep taking input.
func take_save_menu_wallpaper() -> Texture2D:
	if not $SaveMenu.visible:
		return null
	var wallpaper: Texture2D = $SaveMenu.wallpaper()
	$SaveMenu.hide_for_config()
	return wallpaper


func current_speaker() -> String:
	return _dialogue.current_speaker()


func current_ink() -> Color:
	return _dialogue.current_ink()


func ink_of(swatch: int) -> Color:
	return _dialogue.ink_of(swatch)


func snapshot() -> Dictionary:
	var result := _runner.snapshot(not _runner.choice.is_empty() \
		or (_segment >= _stops().size() and _reveal_ticks >= _reveal_end))
	if back_history is Array:
		result[BackHistory.SAVE_KEY] = back_history.duplicate(true)
	return result


## What a save made now would show in SAVE/LOAD.
func card() -> Dictionary:
	return Runner.card_of(_runner)


## A value snapshot, never give a mod a handle to the running StoryRunner.
func mod_story_context() -> Dictionary:
	if _runner == null:
		return {"scene": first_scene, "locale": ""}
	var current := _runner.scene_name()
	return {"scene": current if not current.is_empty() else first_scene, "locale": _runner.language}


func restore(saved: Dictionary, info := "") -> bool:
	var language := Runner.language_of(saved, _ui_language)
	if language == _runner.language:
		if not _runner.restore(saved):
			return false
	else:
		var restored := Runner.new(language)
		if not restored.restore(saved):
			return false
		_runner = restored
		_marked.clear() # Equal IDs can refer to different read flags in the two scripts.
	back_history = BackHistory.from_save(saved)
	previous_info = ""
	if _info != null:
		_info.dismiss()
	_set_menu_shown(true)
	if not _speed_mode.is_empty():
		_set_speed_mode("")
	_show_current(saved.text_complete, true, info)
	if mod_event.is_valid():
		mod_event.call_deferred("restore", {"scene": _runner.scene_name(), "beat": str(saved.beat), "locale": _runner.language})
	return true


static func indent_of(text: String) -> String:
	return DialogueView.indent_of(text)


func rendered_text_lines() -> Array[String]:
	return _dialogue.rendered_lines()


func _input(event: InputEvent) -> void:
	var viewport := get_viewport()
	if $Confirmation.visible:
		if InputEvents.is_cancel(event):
			$Confirmation.answer(false)
			viewport.set_input_as_handled()
		return
	if _mod_shortcuts != null and not _touch_policy.reserved and _route_mod_shortcuts(event):
		return # Let ordinary Godot GUI input reach the slot, not the story.
	if event.device == InputEvent.DEVICE_ID_EMULATION and not (event is InputEventMouseMotion and $SaveMenu.visible):
		viewport.set_input_as_handled()
		return
	if event is InputEventScreenTouch and event.canceled:
		_choice.cancel_contact(event.index)
		_clear_touch_policy()
		_touch.cancel()
		if not covered():
			$Panels.handle_event(event)
		viewport.set_input_as_handled()
		return
	if not covered() and _stage.full_movie_takes_input() and (
			(event is InputEventScreenTouch and event.pressed)
			or (event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT])
			or event.is_action_pressed("ui_accept")):
		_clear_touch_policy()
		_stage.click()
		_refresh_stage()
		if not _stage.busy() and not _trailing:
			_show_line()
		viewport.set_input_as_handled()
		return
	# DisableInput: the original ignores clicks, Esc, right-click and the panel keys until EnableInput.
	var cancel_action := event is InputEventAction and InputEvents.is_cancel(event)
	if _stage.input_locked and (cancel_action or event is InputEventKey
			or event is InputEventMouseButton or event is InputEventScreenTouch or event is InputEventScreenDrag
			or event is InputEventJoypadButton):
		_choice.cancel_contact()
		_clear_touch_policy()
		_touch.cancel()
		viewport.set_input_as_handled()
		return
	var touch_event := event is InputEventScreenTouch or event is InputEventScreenDrag
	var panels = $Panels
	if panels.adapted_touch() and (event is InputEventMouse or event is InputEventKey \
			or event is InputEventJoypadButton or event is InputEventJoypadMotion):
		# A real device change cancels the pending touch; emulated mouse is filtered above.
		if not (event is InputEventJoypadMotion and absf(event.axis_value) < 0.25):
			panels.set_touch_layout({})
			if _touch_policy.reserved:
				_touch_policy.finger = -1
				if is_instance_valid(_hold_indicator):
					_hold_indicator.hide()
	var hold_to_reveal := false
	var dialogue_only := false
	var logical := Vector2.ZERO
	var now := 0
	var hold_ms := 450
	var captured := false
	if touch_event and not covered() and (mod_touch_policy.is_valid() or panels.adapted_touch() or not _touch_policy.contacts.is_empty()):
		var policy: Dictionary = mod_touch_policy.call() if mod_touch_policy.is_valid() else {}
		if event is InputEventScreenTouch and event.pressed:
			panels.set_touch_layout(policy)
		hold_to_reveal = policy.get("panel_reveal", "native") == "hold"
		dialogue_only = policy.get("advance", "native") == "dialogue_only"
		hold_ms = clampi(int(policy.get("hold_ms", 450)), 200, 2000)
		if hold_to_reveal or dialogue_only or panels.adapted_touch() or not _touch_policy.contacts.is_empty():
			logical = make_input_local(event).position * SCREEN / size
			now = Time.get_ticks_msec()
			captured = _touch_policy.feed(event, logical, now, HOLD_RING_ONSET_MS)
			if captured and _touch_policy.pending() and (not hold_to_reveal or \
					$Panels.closed_touch_rail(logical) != _touch_policy.rail):
				_touch_policy.finger = -1
			if captured and not _touch_policy.pending() and is_instance_valid(_hold_indicator):
				_hold_indicator.hide()
	# An open panel owns its full touch sequence before native gestures or
	# dialogue can interpret it. Even overlapping launch bands dismiss first.
	if not captured and touch_event and not covered() and not _interface_hidden and not _menu_hidden \
			and panels.touch_panel_owns_input() and not (_choice.visible and _choice.owns_contact()) \
			and panels.handle_event(event, hold_to_reveal):
		_touch.feed(event, Time.get_ticks_msec() / 1000.0, panels.shorter_flicks())
		_touch.claim()
		viewport.set_input_as_handled()
		return
	var slot := -1 if covered() else _touch.feed(event, Time.get_ticks_msec() / 1000.0, panels.shorter_flicks())
	if slot >= 0 and not _interface_hidden and not bool(_settings.value("disable_touch_gestures", false)):
		run_command(touch_command(slot))
	if captured:
		# Release the short edge tap to the regular dialogue policy only.
		# It still cannot trigger a choice, another gesture, or a panel.
		if hold_to_reveal and _touch_policy.released_tap and slot < 0 and not _choice.visible \
				and not covered() and not _interface_hidden and not _menu_hidden \
				and not panels.touch_panel_owns_input() \
				and (not dialogue_only or (_touch_dialogue_allows(_touch_policy.start) and _touch_dialogue_allows(logical))):
			_advance_from_input(event)
		viewport.set_input_as_handled()
		return
	if _interface_hidden:
		if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel") \
				or (event is InputEventScreenTouch and event.pressed) \
				or (event is InputEventMouseButton and event.pressed \
					and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
			_interface_hidden = false
			_sync_message_icons()
			$Panels.show()
			_update_menu()
			queue_redraw()
			viewport.set_input_as_handled()
		return
	if _menu_hidden and not _advances(event) and not (dialogue_only and _touch_policy.released_tap) and (cancel_action or event is InputEventKey or event is InputEventMouseButton \
			or event is InputEventScreenTouch or event is InputEventJoypadButton):
		viewport.set_input_as_handled()
		return
	if $SaveMenu.visible:
		if $SaveMenu.confirmation_visible():
			if InputEvents.is_cancel(event):
				$SaveMenu.cancel_confirmation()
				viewport.set_input_as_handled()
			return
		if $SaveMenu.comment_editing():
			$SaveMenu.handle_event(event)
			return
		if _stage.input_locked or not $SaveMenu.handle_save_load_shortcut(event, key_defaults):
			$SaveMenu.handle_event(event)
		viewport.set_input_as_handled()
		return
	if $Backlog.visible:
		var command := 0
		if not _stage.input_locked and $Backlog.is_ready_for_input():
			command = AssignmentPanel.save_load_command(event, _settings, key_defaults)
		if command == 0:
			$Backlog.handle_event(event)
		else:
			_on_backlog_system(0 if command == 11 else 1, false)
		viewport.set_input_as_handled()
		return
	if _pad_command(event):
		viewport.set_input_as_handled()
		return
	if _command_key(event):
		viewport.set_input_as_handled()
		return
	if _choice.visible and event is InputEventMouseMotion:
		_choice.point_at(make_input_local(event).position * SCREEN / size)
	if _choice.visible and not $Panels.has_key_focus() and _move_in_menu(event):
		viewport.set_input_as_handled()
		return
	if _choice.visible and _choice.owns_contact() and _choice_contact(event):
		viewport.set_input_as_handled()
		return
	if hold_to_reveal and event is InputEventScreenTouch and event.pressed and not _menu_hidden:
		var rail: int = $Panels.closed_touch_rail(logical)
		if rail != 0:
			# An edge in a multi-finger sequence must not open the rail or advance a line.
			_touch_policy.begin(event.index, logical, now, rail)
			if _touch_policy.reserved:
				_touch.claim()
			if _touch_policy.pending():
				_hold_ms = hold_ms
				_tick_touch_hold(now)
				_update_processing()
			viewport.set_input_as_handled()
			return
	if $Panels.handle_event(event, hold_to_reveal):
		if event is InputEventScreenTouch and event.pressed:
			_touch.claim()
		viewport.set_input_as_handled()
		return
	if _choice.visible and _choice_contact(event):
		_touch.claim()
		viewport.set_input_as_handled()
		return
	if not _speed_mode.is_empty() and InputEvents.is_cancel(event):
		_set_speed_mode("")
		viewport.set_input_as_handled()
		return
	if cancel_action and not _choice.visible:
		run_command(1) # Close the message window; the next cancel or advance restores it.
		viewport.set_input_as_handled()
		return
	if _mouse_command(event):
		viewport.set_input_as_handled()
		return
	if event.is_action_pressed("ui_up") or (event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_WHEEL_UP):
		_open_backlog()
		viewport.set_input_as_handled()
		return
	# Give a gesture time to become a drag before treating it as a request to advance.
	if (dialogue_only or panels.adapted_touch()) and touch_event and not _choice.visible:
		if event is InputEventScreenTouch:
			var allowed := not dialogue_only or _touch_dialogue_allows(logical)
			if event.pressed and allowed:
				_touch_policy.begin(event.index, logical, now)
			elif not event.pressed and slot < 0 and _touch_policy.released_tap and allowed:
				_advance_from_input(event)
			viewport.set_input_as_handled()
		return
	if _advances(event):
		_advance_from_input(event)
		viewport.set_input_as_handled()


func _touch_dialogue_allows(point: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, SCREEN).has_point(point):
		return false
	# Boxless lines/transition waits must remain reachable when there is no box to tap.
	return not _stage.window or _message.alpha <= 0.0 or Message.BACKDROP_RECT.has_point(point)


## Android reports density in dpi; the viewport transform projects our logical
## geometry to surface pixels, including the 16:9 frame's actual scale.
static func _hold_radius_for_density(dpi: float, pixel_scale: float) -> float:
	if dpi <= 0.0 or pixel_scale <= 0.0:
		return HOLD_RING_FALLBACK_RADIUS
	return clampf(HOLD_RING_DIAMETER_DP * (dpi / 160.0) / (2.0 * pixel_scale),
		HOLD_RING_FALLBACK_RADIUS, HOLD_RING_MAX_RADIUS)


func _measure_hold_ring() -> float:
	if not OS.has_feature("android"):
		return HOLD_RING_FALLBACK_RADIUS
	var to_screen := get_viewport().get_final_transform() * get_global_transform_with_canvas()
	var scale_to_local := size / SCREEN
	var pixel_scale := minf(to_screen.x.length() * scale_to_local.x, to_screen.y.length() * scale_to_local.y)
	return _hold_radius_for_density(float(DisplayServer.screen_get_dpi()), pixel_scale)


func _draw_hold_indicator() -> void:
	var radius := _hold_ring_radius
	var width := maxf(10.0, radius * 0.15)
	var track := radius - width * 0.72
	_hold_indicator.draw_circle(Vector2.ZERO, radius, Color("#342332"), true, -1.0, true)
	_hold_indicator.draw_arc(Vector2.ZERO, track, 0.0, TAU, 64, Color("#fff2f7"), width * 0.39, true)
	var progress := _touch_policy.progress(Time.get_ticks_msec(), _hold_ms)
	if progress > 0.0:
		var end := -PI / 2.0 + TAU * progress
		_hold_indicator.draw_arc(Vector2.ZERO, track, -PI / 2.0, end, 64, Color("#ff9fbf"), width, true)


func _tick_touch_hold(now := -1) -> void:
	if not _touch_policy.pending():
		return
	if covered() or _stage.input_locked or _interface_hidden or _menu_hidden \
			or $Panels.closed_touch_rail(_touch_policy.point) != _touch_policy.rail:
		_touch_policy.finger = -1
		if is_instance_valid(_hold_indicator):
			_hold_indicator.hide()
		return
	if now < 0:
		now = Time.get_ticks_msec()
	if _touch_policy.progress(now, _hold_ms) >= 1.0:
		$Panels.reveal_touch_rail(_touch_policy.rail, _touch_policy.point)
		Feedback.publish("interface", "panel_reveal")
		_touch.claim()
		_touch_policy.finger = -1 # retain capture until release
		if is_instance_valid(_hold_indicator):
			_hold_indicator.hide()
		return
	# Fast taps should not flash the hold affordance. This only delays
	# drawing, never the gesture threshold or the reserved contact.
	if now - _touch_policy.since < HOLD_RING_ONSET_MS:
		return
	if not is_instance_valid(_hold_indicator):
		_hold_indicator = Node2D.new()
		_hold_indicator.z_index = 10
		_hold_indicator.hide()
		_hold_indicator.draw.connect(_draw_hold_indicator)
		add_child(_hold_indicator)
	if not _hold_indicator.visible:
		_hold_ring_radius = _measure_hold_ring()
	# Center the ring under the contact, including at the game frame edges.
	_hold_indicator.position = _touch_policy.point * size / SCREEN
	_hold_indicator.scale = size / SCREEN
	_hold_indicator.show()
	_hold_indicator.queue_redraw()


func _clear_touch_policy() -> void:
	_touch_policy.clear()
	if is_instance_valid(_hold_indicator):
		_hold_indicator.hide()


func _advance_from_input(event: InputEvent) -> void:
	if PerfCapture.current != null:
		PerfCapture.current.accept_input(Time.get_ticks_usec())
	if presenting():
		_stage.click()
		_refresh_stage()
		if not _stage.busy():
			_show_line()
		return
	if _reveal_ticks < _reveal_end and _runner.choice.is_empty():
		_finish_reveal(bool(_settings.value("wait_for_voice", false)))
		# FUN_00681420 completes the text first. Row 283 lets the same press proceed unless a voice mark still holds it.
		if not bool(_settings.value("option_283", false)) or not _dialogue.complete():
			return
	if _stage.busy(): # what follows a held line, under its text
		_stage.click()
		_refresh_stage()
	elif not _runner.choice.is_empty():
		_click_menu(event)
	elif _segment < _stops().size():
		_next_segment()
	elif not _notice.is_empty():
		_notice = ""
		queue_redraw()
	else:
		_advance(Time.get_ticks_usec() if PerfCapture.current != null else -1)


## An @p segment starts its own wait, whether the player or Auto advanced to it.
func _next_segment() -> void:
	_wait_seconds = 0.0
	_segment += 1
	_begin_reveal()


func _advances(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_accept") or (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_WHEEL_DOWN])


func _set_menu_shown(shown: bool) -> void:
	_menu_hidden = not shown
	if _menu_hidden:
		$Panels.hide()
	elif not _interface_hidden:
		$Panels.show()
	_sync_mod_shortcuts()


func confirm_action(sequence: int, preference: String, option: int, action: Callable) -> void:
	if $Confirmation.visible:
		return
	if _settings.value(preference, option) != option:
		action.call()
		return
	_confirm_action = action
	_confirm_preference = preference
	_confirm_option = option
	$Confirmation.ask(sequence, float(_settings.value("menu_animation_speed", 50)))


func _answer_confirmation(yes: bool, skip: bool) -> void:
	Feedback.publish("interface", "confirm" if yes else "back")
	var action := _confirm_action
	_confirm_action = Callable()
	if yes:
		if skip:
			_settings.set_value(_confirm_preference, _confirm_option + 1)
		action.call()


func _finish_reveal(wait_for_mark := false) -> void:
	_message.hurry()
	_dialogue.finish_reveal(wait_for_mark)
	_update_processing()
	queue_redraw()


func _advance(accepted_at := -1) -> void:
	if waiting:
		return
	var recorder := PerfCapture.current
	var step := _runner.peek()
	if recorder != null:
		recorder.story_step(step.get("line", {}).get("id", ""), step.get("cues", []))
	var coming: Array = [] if step.kind == "stop" else \
		Runner.pictures_of(_runner.picture(), step.cues + step.get("line", {}).get("after", []))
	_when_ready(coming, func() -> void:
		_present(_runner.advance())
		if accepted_at >= 0 and recorder != null and recorder == PerfCapture.current:
			recorder.advance_applied(accepted_at)
		_last_advance_msec = Time.get_ticks_msec(), step.get("line", {}))


## The port's own addition, since no key of the original answers: up and down move the pointer's
## light. Past the first option up still opens the backlog, past the last down the control panel.
func _move_in_menu(event: InputEvent) -> bool:
	var step := int(event.is_action_pressed("ui_down")) - int(event.is_action_pressed("ui_up"))
	if event is InputEventJoypadMotion and event.axis == JOY_AXIS_LEFT_Y:
		var held := step == _stick
		_stick = step
		if held:
			return step != 0
	if step == 0:
		return false
	var count: int = _runner.choice.options.size()
	var next: int = _choice.lit() + step if _choice.lit() >= 0 else (0 if step > 0 else count - 1)
	if next < 0 or next >= count:
		_choice.light(-1)
		return false
	_choice.light(next)
	return true


func _choice_contact(event: InputEvent) -> bool:
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return false
	return _choice.contact(event, make_input_local(event).position * SCREEN / size, _answer)


## A click or touch takes the box under it; accept takes the lit one, or lights the first.
func _click_menu(event: InputEvent) -> void:
	if not _notice.is_empty():
		_notice = ""
		_update_menu()
		queue_redraw()
		return
	var option := -1
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		option = _choice.option_at(make_input_local(event).position * SCREEN / size)
	elif event.is_action_pressed("ui_accept"):
		option = _choice.lit()
		if option < 0:
			_choice.light(0)
	_answer(option)


## Answers the menu, once what the option leads to can be drawn.
func _answer(option: int) -> void:
	if waiting or option < 0: # a click beside the boxes, or accept before one is lit
		return
	var step := _runner.peek(option)
	if step.is_empty():
		return
	var coming: Array = [] if step.kind == "stop" else \
		Runner.pictures_of(_runner.picture(), step.cues + step.get("line", {}).get("after", []))
	Feedback.publish("interface", "confirm")
	_when_ready(coming, func() -> void:
		var asked: String = _runner.choice.id
		var scene := _runner.scene_name()
		var taken := _runner.choose(option)
		if taken.kind != "stop":
			_saves.mark_chosen(asked, option)
			if back_history is Array:
				back_history = BackHistory.push(back_history, {"kind": "choice", "scene": scene, "id": asked})
		_present(taken), step.get("line", {}))


func _ask() -> void:
	if not _runner.choice.is_empty():
		var options: Array = _runner.choice.options
		_choice.ask(options.map(func(option: Dictionary) -> String: return option.text.strip_edges()),
			range(options.size()).map(func(option: int) -> bool: return _saves.was_chosen(_runner.choice.id, option)))
	_update_menu()


## The menu stands once the picture is ready, unless a notice or a hidden interface covers it.
func _update_menu() -> void:
	_choice.visible = not _runner.choice.is_empty() and not presenting() and _notice.is_empty() \
		and not _interface_hidden
	_sync_mod_shortcuts()
	_show_speed_bar()


func _show_speed_bar() -> void:
	var shown := _speed_mode if _runner.choice.is_empty() else ""
	if shown != _speed_bar:
		_speed_bar = shown
		$Panels.set_speed_mode(shown)


## Plays the way to the runner's new line. Skipping shows the final screen instead.
func _present(step: Dictionary) -> void:
	if step.get("kind") == "line" and optional_story_feedback_allowed():
		Feedback.publish("lifecycle", "story_live")
	if mod_event.is_valid() and step.kind in ["line", "choice"]:
		var record: Dictionary = step.get(step.kind, {})
		mod_event.call_deferred(step.kind, {"scene": _runner.scene_name(), "beat": str(record.get("id", "")), "locale": _runner.language})
	if FidelityTrace.enabled:
		var beat := str(step.get("line", step.get("choice", {})).get("id", "title"))
		FidelityTrace.context(_runner.language + "/" + beat)
	if PerfCapture.current != null:
		PerfCapture.current.story_step(step.get("line", {}).get("id", ""), step.get("cues", []))
	if step.kind == "stop":
		_stop_at(step)
		return
	if step.kind == "choice":
		_open_menu(step.cues)
		return
	# CancelSkipMode (0x92) in the way to the line: skipping stops here. A full-screen video (PlayMovie) is
	# played in skip mode too (FUN_0065c020 only skips it with a flag no script sets), so it ends skipping as well.
	if _speed_mode == "skip_speed" and (step.cues + step.line.after).any(
			func(cue: Dictionary) -> bool: return cue.c == "cancel_skip" or (cue.c == "movie" and cue.get("full", false))):
		_set_speed_mode("")
	# CancelAutoMode (0x91) in the way to the line ends auto mode the same way.
	if _speed_mode == "auto_speed" and (step.cues + step.line.after).any(
			func(cue: Dictionary) -> bool: return cue.c == "cancel_auto"):
		_set_speed_mode("")
	_record(step.cues + step.line.after)
	var animate := _speed_mode != "skip_speed"
	# When the way to the new line closes the window, the old text leaves with it.
	if animate and not step.cues.any(func(cue: Dictionary) -> bool: return cue.c == "window" and not cue.open):
		_message.leave_text()
	_message_instant = not animate
	$Audio.prepare([{"voice": step.line.voice, "cues": step.cues, "after": step.line.after}])
	_enter_line()
	_rule_snap = not animate
	_ask()
	_voice_pending = true
	_after_pending = animate and not step.line.after.is_empty()
	if animate:
		_stage.play(step.cues)
	else:
		$Audio.stop_effects()
		_stage.restore(_runner.picture())
	_refresh_stage()
	_begin_reveal()
	if _speed_mode == "skip_speed":
		_finish_line()
	if not _stage.busy():
		_show_line()
	_take_event_autosave()


func _open_menu(cues: Array) -> void:
	_record(cues)
	var skipping := _speed_mode == "skip_speed"
	# Unless the player asked otherwise, the mode survives the menu.
	if not _speed_mode.is_empty() and bool(_settings.value("option_300" if skipping else "option_295", false)):
		_set_speed_mode("")
	$Audio.prepare([{"cues": cues}])
	_enter_line()
	_voice_pending = false
	_after_pending = false
	_reveal_end = 0
	_reveal_ticks = 0.0
	if skipping:
		$Audio.stop_effects()
		_stage.restore(_runner.picture())
	else:
		_stage.play(cues)
	_refresh_stage()
	_ask()
	_update_processing()
	# Only play makes this autosave: loading or jumping back to a menu does not.
	autosave("choice")


## Loading and backlog jumps show the final screen: no cue, effect or voice runs again.
## `complete` shows the whole text.
func _show_current(complete := false, loaded := false, info := "") -> void:
	_unshown = true
	queue_redraw()
	_when_ready([_runner.picture()], func() -> void:
		_unshown = false
		_show_now(loaded)
		if complete:
			_finish_line()
		if not info.is_empty():
			_show_info(info), _line())


func _show_now(loaded: bool) -> void:
	Feedback.publish("lifecycle", "cancel_story")
	$Audio.prepare([{"voice": _line().get("voice", ""), "cues": []}, _loops_of(_runner.picture())])
	_enter_line()
	$Audio.stop_voice() # a load or a jump cuts whatever was kept
	_voice_pending = false
	_after_pending = false
	$Audio.stop_effects()
	_stage.restore(_runner.picture())
	_message_instant = true
	_rule_snap = true
	_refresh_stage(true)
	if loaded:
		if _bgm_name != null:
			_bgm_name.clear()
		_present_bgm_name($Audio.playing_music_track(), true)
	_begin_reveal()
	_ask()
	_show_line()


## The loops a screen is playing, as a node for the audio to load.
func _loops_of(screen: Dictionary) -> Dictionary:
	return {"cues": screen.get("loops", {}).values().map(
		func(name: String) -> Dictionary: return {"c": "loop", "name": name})}


## Applies what the script wrote to the global progress on the way to a line. It reads the step, not the stage,
## so skipping, which only restores the picture, records the same flags.
func _record(cues: Array) -> void:
	if replay:
		return
	for cue: Dictionary in cues:
		if cue.c == "progress":
			progress.apply(cue)
		elif cue.c == "read_check":
			_read_check = cue.on
		elif cue.c == "menu":
			_set_menu_shown(cue.on)
		elif cue.c == "autosave" and int(_settings.value("autosave_at_events", 1)) != 0:
			_event_autosave = true


func _mark_read() -> void:
	if _read_check and not replay:
		for line: Dictionary in _runner.lines:
			if not _marked.has(line.id):
				_marked[line.id] = true
				progress.mark_read(line.id, _runner.language)


func _enter_line() -> void:
	if _read_check and not _line().is_empty() and _runner.choice.is_empty():
		_viewed_line = progress.is_read(_line().id, _runner.language)
	_mark_read()
	_rule_alpha.clear()
	_rule_fading = false
	_rule_snap = false
	_upcoming = _runner.advance(false)
	_notice = ""
	_wait_seconds = 0.0
	_trailing = false
	_segment = 0
	_line_voice_started = false
	$Audio.end_line_voice()
	_read_ahead()


## The port's own notice, not part of the original: it names what is missing instead of guessing.
func _stop_at(step: Dictionary) -> void:
	if step.get("title", false):
		# The script's last act (LoadScript "Title.bin"): its closing cues play, then the title comes back.
		_record(step.get("cues", []))
		progress.flush()
		_stage.play(step.get("cues", []))
		_refresh_stage()
		_title_pending = true
		_update_menu()
		queue_redraw()
		return
	_notice = "The story stops here in this version of the port.\n" + str(step.reason) \
		+ "\nThe programmer has a nap. Hold out! Programmer!"
	push_warning(_notice)
	if not _speed_mode.is_empty():
		_set_speed_mode("")
	_update_menu()
	queue_redraw()


## Wait for voice holds the next voiced message, not silent narration or a muted speaker.
func _waiting_for_voice() -> bool:
	return _voice_pending and _speed_mode != "skip_speed" and bool(_settings.value("wait_for_voice", false)) \
		and $Audio.voice_playing() and $Audio.can_play_voice(_line().voice, int(_line().get("character", -1)))


## The line's voice starts together with its text.
func _show_line() -> void:
	if _waiting_for_voice():
		return
	if FidelityTrace.enabled:
		var beat := str(_line().get("id", ""))
		FidelityTrace.context(_runner.language + "/" + beat)
		FidelityTrace.record("message_ready", beat)
	if _voice_pending and _speed_mode != "skip_speed":
		$Audio.voice_percent = _stage.voice_volume
		_play_line_voice()
	_voice_pending = false
	if _after_pending:
		_after_pending = false
		_trailing = true
		_stage.play(_line().after)
		_refresh_stage()
	_update_menu()
	_update_processing()
	queue_redraw()


func _play_line_voice() -> void:
	if $Audio.play_voice(_line().voice, int(_line().get("character", -1))):
		_line_voice_started = true
		queue_redraw()


func _refresh_stage(settled_loops := false) -> void:
	var started := Time.get_ticks_usec() if PerfCapture.current != null else -1
	_view.refresh(size)
	if started >= 0:
		PerfCapture.current.span(&"view_refresh_call", Time.get_ticks_usec() - started)
	$Audio.set_loops(_stage.loops, _stage.loop_levels, settled_loops)
	if $Audio.set_music(_stage.music, -1, _stage.music_volume, 0.0, _stage.music_asset) and not settled_loops:
		_present_bgm_name(_stage.music, not _bgm_menu_open)
	$Audio.set_music_volume(_stage.music_volume)
	$Audio.voice_percent = _stage.voice_volume
	queue_redraw()


func _play_music_fade(track: int, initial: int, target: int, seconds: float) -> void:
	if $Audio.set_music(track, initial, target, seconds):
		_present_bgm_name(track, not _bgm_menu_open)


func _present_bgm_name(track: int, transient: bool, keep_current := false) -> void:
	if track < 0 or int(_settings.value("option_156")) != 156:
		return
	if _bgm_name == null:
		var display := BgmName.new()
		var language := str(_settings.value("ui_language", _ui_language))
		if not display.setup(_asset_root, language, _font as FontFile, _settings):
			display.free()
			return
		_bgm_name = display
		display.name = "BgmName"
		add_child(display)
		display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bgm_name.present(track, transient, keep_current)


func _sync_bgm_menu() -> void:
	var opened: bool = _under_menu or _under_config or $SaveMenu.visible
	if opened == _bgm_menu_open:
		return
	_bgm_menu_open = opened
	if opened:
		var track: int = $Audio.playing_music_track()
		if track >= 0:
			_present_bgm_name(track, false, true)
		elif _bgm_name != null:
			_bgm_name.clear()
	elif _bgm_name != null:
		_bgm_name.close_menu()


## Whether skipping stops before unread text: the CONFIG choice, unless a command forced one scope ("Skip Viewed"
## and "Skip All", held or as a mode).
func _skips_viewed_only() -> bool:
	match _skip_scope:
		"viewed":
			return true
		"all":
			return false
	return _settings.value("skip_mode") == 279


func optional_story_feedback_allowed() -> bool:
	return not replay and _speed_mode != "skip_speed" and not covered() and not _unshown \
		and is_inside_tree() and is_visible_in_tree()


func apply_accessibility(options: Dictionary) -> void:
	_dialogue.reading_scale = options.get("text_scale", 1.0)
	_reading_palette = options.get("reading_palette", "dark" if options.get("reading_plate", false) else "original")
	_refresh_reading_palette()
	if _view != null:
		_view.reduce_motion = options.get("reduce_motion", false)
		_view.reduce_flashes = options.get("reduce_flashes", false)
		_view.refresh(size)
	_rule_alpha.clear()
	queue_redraw()


func _authored_feedback(action: String, detail: Dictionary) -> void:
	if action == "sound_effect" and not $Audio.has_prepared_effect(detail.get("id", "")):
		return
	if optional_story_feedback_allowed():
		Feedback.publish("story", action, detail)


func _set_speed_mode(key: String) -> void:
	_speed_mode = key
	if key == "skip_speed":
		Feedback.publish("lifecycle", "cancel_story")
	if key != "skip_speed":
		_skip_scope = ""
		_hold_skip = false
	if _runner != null and not _runner.lines.is_empty() and not _unshown:
		_read_ahead()
	_wait_seconds = 0.0
	_show_speed_bar()
	if key == "skip_speed":
		_show_line()
		_stage.complete()
		_refresh_stage()
		_finish_line()
	_update_processing()
	queue_redraw()


func _on_control_pressed(sequence: int) -> void:
	Feedback.publish("interface", "activate")
	match sequence:
		3:
			_interface_hidden = true
			_sync_mod_shortcuts()
			_sync_message_icons()
			$Panels.hide()
			_update_menu()
			queue_redraw()
		5:
			_play_line_voice()
		6:
			_request_previous()
		7:
			_open_backlog(true)
		10:
			confirm_action(9, "option_239", 239, jump_next)
		8, 9:
			_skip_scope = ""
			if _runner.choice.is_empty(): # the original starts no mode on a menu
				_set_speed_mode("auto_speed" if sequence == 8 else "skip_speed")
		11, 12:
			_open_save_menu(sequence == 11, true)
		15:
			config_requested.emit()
		16:
			title_requested.emit()


## Takes the autosave of a kind CONFIG has on ("choice", "load", "overwrite", "exit"). Where the original calls
## FUN_005bc600; with nothing to save, or CONFIG's row off, nothing happens.
func autosave(kind: String) -> bool:
	if replay or not Saves.wants(_settings, kind) or _runner == null or _runner.scene_name().is_empty():
		return false
	if not _saves.autosave(snapshot(), card()):
		push_warning("Could not autosave (%s)" % kind)
		return false
	# The outgoing position on LOAD is a synchronous backup; it has no CSaving or notice.
	if kind == "choice":
		save_feedback.emit("auto")
	return true


## AutoSave(0) only raises a flag in the original; the frame saves once a message is up (wait mode 4).
func _take_event_autosave() -> void:
	if not _event_autosave:
		return
	_event_autosave = false
	if _runner.choice.is_empty():
		if _saves.autosave(snapshot(), card()):
			save_feedback.emit("auto")
		else:
			push_warning("Could not autosave at the start of the event")


## Whether CancelNextJump(…) in the way holds "Jump to next choice": unconditionally, or when the player has
## the stop for events (flag 1, off by default) or for the opening and ending (flag 2, on) on.
func _jump_stopped_by(cues: Array) -> bool:
	for cue: Dictionary in cues:
		if cue.c != "cancel_jump":
			continue
		match int(cue.get("pref", 0)):
			1:
				if int(_settings.value("jump_events", 0)) != 0:
					return true
			2:
				if int(_settings.value("jump_movies", 1)) != 0:
					return true
			_:
				return true
	return false


## "Jump to next choice": the story runs on without being shown until the next menu. It stops before that at
## text the player has not read (CONFIG 214; 215 skips it), where the script's CancelNextJump holds it and where
## the story cannot go on. Its progress and read marks are the ones playing would make; nothing is replayed.
func jump_next() -> bool:
	if not _runner.choice.is_empty() or waiting or covered():
		return false
	var stop_at_new: bool = _settings.value("option_214", 214) == 214
	var moved := false
	var notice_key := ""
	for _step in JUMP_LIMIT:
		if _runner.peek().kind == "stop":
			break
		_event_autosave = false
		var step := _runner.advance()
		moved = true
		_record(step.cues + (step.line.after if step.kind == "line" else []))
		if step.kind == "choice":
			notice_key = "MSG_SYSTEM_CHOICE_NEXT"
			break
		var unread: bool = not progress.is_read(step.line.id, _runner.language)
		_mark_read()
		if _jump_stopped_by(step.cues + step.line.after):
			break
		if stop_at_new and unread:
			notice_key = "MSG_SYSTEM_STOP_NOREAD"
			break
	if not moved:
		return false
	if _speed_mode != "":
		_set_speed_mode("")
	_show_current(true, false, InfoMessage.text_for(_asset_root, _ui_language, notice_key))
	if not _runner.choice.is_empty():
		autosave("choice")
	_take_event_autosave()
	return true


## "Jump to previous choice": back to the latest answered menu (the original keeps three; see the spec). Leaves no autosave, as no jump back does.
func jump_previous() -> bool:
	if waiting or covered():
		return false
	var target: Dictionary = back_history.back() if back_history is Array and not back_history.is_empty() else {}
	if not target.is_empty() and target.kind in ["entry", "opening"]:
		var remaining: Array = back_history.duplicate()
		if target.kind == "opening":
			remaining.pop_back()
		previous_start.emit(target, remaining)
		return true
	var row := _previous_menu(target)
	if row.is_empty():
		_no_previous()
		return false
	if not _runner.jump_menu(row.line, row.menu):
		return false
	if back_history is Array:
		back_history.pop_back()
	if _speed_mode != "":
		_set_speed_mode("")
	_show_current(true, false, BackHistory.previous_message(_ui_language))
	return true


func _previous_menu(target: Dictionary) -> Dictionary:
	if back_history is Array and target.is_empty():
		return {}
	var rows := _backlog_rows()
	for index in range(rows.size() - 1, -1, -1):
		var row := rows[index]
		if row.has("options") and (target.is_empty() or (row.choice_id == target.id and row.choice_scene == target.scene)):
			return row
	return {}


func _request_previous() -> void:
	if waiting or covered():
		return
	var target: Dictionary = back_history.back() if back_history is Array and not back_history.is_empty() else {}
	if (target.is_empty() or target.kind == "choice") and _previous_menu(target).is_empty():
		_no_previous()
		return
	confirm_action(8, "option_237", 237, jump_previous)


func _no_previous() -> void:
	_show_failure(ModUiLocale.text("story.no_previous", "Cannot go back any further." if _ui_language == "en" else "これ以上戻れません"))


func _panel_failure(key: String, slot: int) -> void:
	var message := InfoMessage.text_for(_asset_root, _ui_language, key)
	_show_failure(message % Saves.slot_label(slot) if slot > 0 and not message.is_empty() else message)


func _show_failure(message: String) -> void:
	if _failure_sounds == null:
		_failure_sounds = UiSounds.new()
		_failure_sounds.setup(_asset_root)
		add_child(_failure_sounds)
	_failure_sounds.cue("fail")
	_show_info(message, true)


func set_notice(notice: InfoMessage) -> void:
	_info = notice
	$SaveMenu.set_notice(notice)


func _show_info(message: String, failed := false) -> void:
	var speed := roundi(clampf(float(_settings.value("menu_animation_speed", 50)), 0.0, 100.0) * 0.32)
	if _info == null:
		_info = InfoMessage.new()
		_info.setup(_asset_root, _font, speed, _settings)
		add_child(_info)
	_info.present(message, failed, speed)


## The keyboard command a key stands for in CONFIG's assignment page (`input_5_N`, else keycommand.dat's default).
func _command_of(event: InputEventKey) -> int:
	return AssignmentPanel.keyboard_command(event, _settings, key_defaults)


## The commands the story answers from the keyboard.
func _command_key(event: InputEvent) -> bool:
	if not event is InputEventKey:
		return false
	if not event.pressed:
		var released := _command_of(event)
		if released in HELD_COMMANDS:
			release_command(released)
			return true
		return false
	if event.echo:
		return false
	return run_command(_command_of(event))


## The commands that last while their key or button is held: Skip Viewed (6), Skip All (8), Fast Mode (27).
const HELD_COMMANDS := [6, 8, 27]


func release_command(command: int) -> void:
	match command:
		6, 8:
			if _hold_skip:
				_set_speed_mode("")
		27:
			_hold_fast = false
			system_requested.emit(27, false)


## What a CONFIG command (button.dat column 3) does in the story; false when the story has nothing for it. The
## keyboard, the mouse buttons and the mouse gestures of CONFIG's assignment pages all end here. Not covered:
## the target switch (22), which has no meaning here (nothing in the story takes keyboard focus).
func run_command(command: int) -> bool:
	match command:
		1: # "Closes the window": the message window and bars go until the next click
			_on_control_pressed(3)
		2:
			_on_control_pressed(5)
		3:
			_request_previous()
		4:
			_on_control_pressed(7)
		5:
			_on_control_pressed(8)
		6, 8: # held: skipping lasts while the key is down
			if _runner.choice.is_empty() and _speed_mode != "skip_speed":
				_skip_scope = "viewed" if command == 6 else "all"
				_set_speed_mode("skip_speed")
				_hold_skip = true
		7:
			_on_control_pressed(9)
		9: # Skip All Mode
			if _runner.choice.is_empty():
				_skip_scope = "all"
				_set_speed_mode("skip_speed")
		10:
			confirm_action(9, "option_239", 239, jump_next)
		11, 12:
			_open_save_menu(command == 11, false)
		13:
			quick_requested.emit(true)
		14:
			quick_requested.emit(false)
		15:
			_on_control_pressed(15)
		16:
			_on_control_pressed(16)
		19:
			suspend_requested.emit()
		27:
			_hold_fast = true
			system_requested.emit(command, true)
		18: # The Panic cover takes input until dismissed.
			release_held_commands()
			system_requested.emit(command, true)
		17, 20, 21, 26: # the window and screenshot belong to the app
			system_requested.emit(command, true)
		23: # the same as a left click
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = true
			click.position = get_viewport().get_mouse_position()
			_input(click)
		24, 25: # the same as the middle or right button: what the mouse page assigns to it
			var assigned := mouse_command(1 if command == 24 else 0)
			return assigned not in [24, 25] and run_command(assigned)
		_:
			return false
	return true


## The command assigned to a slot of CONFIG's mouse page: 0 right button, 1 middle, 2 and 3 side buttons, then the
## gestures up, down, left, right.
func mouse_command(slot: int) -> int:
	var defaults: Array = AssignmentPanel.DEFAULTS[6]
	return int(_settings.value("input_6_%d" % slot, defaults[slot]))


## The command assigned to a slot of CONFIG's touch page (flick up, down, left, right, press and tap, pinch in,
## pinch out, rotate right, rotate left, multi-tap).
func touch_command(slot: int) -> int:
	var defaults: Array = AssignmentPanel.DEFAULTS[7]
	return int(_settings.value("input_7_%d" % slot, defaults[slot]))


## The command of a controller button on CONFIG's controller page (the slot is the button's index).
func pad_command(button: int) -> int:
	return AssignmentPanel.controller_command(button, _settings)


## Controller buttons run the command CONFIG assigns them (held ones last while down); "Disable controller
## support" makes the story ignore them. A button with no command left falls through to the story's own keys.
func _pad_command(event: InputEvent) -> bool:
	if not event is InputEventJoypadButton:
		return false
	if bool(_settings.value("disable_controller", false)):
		return true
	var command := pad_command(event.button_index)
	if not event.pressed:
		if command in HELD_COMMANDS:
			release_command(command)
			return true
		return false
	# "Left click" from a controller takes what is lit, as the confirm button does: there is no pointer to click at.
	if command == 23:
		if event.is_action("ui_accept"):
			return false
		var accept := InputEventAction.new()
		accept.action = "ui_accept"
		accept.pressed = true
		_input(accept)
		return true
	return run_command(command)


## Mouse buttons and the right-button gesture (hold right, move up, down, left or right, let go). Gestures are
## off with CONFIG's "Disable mouse gestures" (row 477).
func _mouse_command(event: InputEvent) -> bool:
	if not event is InputEventMouseButton:
		return false
	var button: InputEventMouseButton = event
	match button.button_index:
		MOUSE_BUTTON_RIGHT:
			if button.pressed:
				_gesture_from = button.position
				return true
			if _gesture_from.x < -9e8:
				return false
			var moved := button.position - _gesture_from
			_gesture_from = Vector2(-1e9, -1e9)
			var slot := 0
			if moved.length() >= GESTURE_DISTANCE and not bool(_settings.value("option_477", false)):
				if absf(moved.x) > absf(moved.y):
					slot = 7 if moved.x > 0 else 6
				else:
					slot = 5 if moved.y > 0 else 4
			run_command(mouse_command(slot))
			return true
		MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2:
			var slot := 1 if button.button_index == MOUSE_BUTTON_MIDDLE else (
				2 if button.button_index == MOUSE_BUTTON_XBUTTON1 else 3)
			var command := mouse_command(slot)
			if button.pressed:
				run_command(command)
			elif command in HELD_COMMANDS:
				release_command(command)
			return true
	return false


## Lines and the menus answered between them, oldest first. "line" and "menu" say where a row returns to.
func _backlog_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in _runner.lines.size() + 1:
		var menus: Array = _runner.pending if index == _runner.lines.size() else _runner.lines[index].menus
		for menu in menus.size():
			rows.append({"voice": "", "options": menus[menu].options, "chosen": menus[menu].chosen,
				"line": index, "menu": menu, "choice_id": menus[menu].id,
				"choice_scene": menus[menu].mark.scene})
		if index < _runner.lines.size():
			var line: Dictionary = _runner.lines[index].duplicate()
			line["line"] = index
			rows.append(line)
	return rows


## The backlog releases its replay on leaving but does not cut the voice that was already playing.
func _backlog_visibility_changed() -> void:
	_sync_panel_coverage()
	if $Backlog.visible:
		if _bgm_name != null:
			_bgm_name.clear()
		if _backlog_voice_epoch < 0:
			_backlog_voice_epoch = _voice_epoch
		return
	if _backlog_voice_epoch >= 0:
		var replayed := _backlog_voice_epoch != _voice_epoch
		_backlog_voice_epoch = -1
		if replayed:
			$Audio.fade_voice()


func _open_backlog(show_failure := false) -> void:
	var rows := _backlog_rows()
	if rows.is_empty():
		if show_failure:
			_show_failure(InfoMessage.text_for(_asset_root, _ui_language, "MSG_SYSTEM_NOBACKLOG"))
		return
	$Backlog.open(rows, rows.size() - 1)


func _backlog_jump(index: int) -> void:
	var rows := _backlog_rows()
	if index < 0 or index >= rows.size():
		return
	var row := rows[index]
	confirm_action(11, "option_235", 235, func():
		$Backlog.hide()
		var moved := _runner.jump_menu(row.line, row.menu) if row.has("options") else _runner.jump(row.line)
		if moved:
			if back_history is Array:
				var remaining := _backlog_rows().filter(func(candidate: Dictionary) -> bool: return candidate.has("options"))
				back_history = back_history.filter(func(target: Dictionary) -> bool:
					return target.kind != "choice" or remaining.any(func(candidate: Dictionary) -> bool:
						return target.id == candidate.choice_id and target.scene == candidate.choice_scene))
			var result := InfoMessage.text_for(_asset_root, _ui_language, "MSG_SYSTEM_QUICKJUMP")
			_show_current(true, false, result))


func _on_save_menu_system(sequence: int) -> void:
	match sequence:
		2:
			if $SaveMenu.visible:
				config_requested.emit()
			else:
				$SaveMenu.fade_out(config_requested.emit)
		3:
			title_requested.emit()
		4:
			confirm_action(13, "confirm_exit", 243, exit_requested.emit)


## The system bar of the backlog: SAVE and LOAD open the menu over the story, the rest are the save menu's.
func _backlog_voice(voice: String, character: int) -> void:
	Feedback.publish("interface", "activate")
	$Audio.play_voice(voice, character)


func _on_backlog_system(index: int, play_select := true) -> void:
	match index:
		0, 1:
			$Backlog.hide()
			_open_save_menu(index == 0, play_select)
		_:
			if index != 4: # EXIT asks first and may be refused
				$Backlog.hide()
			_on_save_menu_system(index)


func _open_save_menu(save: bool, play_select: bool) -> void:
	$SaveMenu.open(save)
	save_menu_feedback.emit(save, play_select)


func _save_menu_visibility_changed() -> void:
	_sync_panel_coverage()
	_sync_bgm_menu()


## Whether a menu, a question, the history or CONFIG lies over the story.
func covered() -> bool:
	return _under_config or _under_menu or $SaveMenu.visible or $Confirmation.visible or $Backlog.visible


## The layer taking input can receive the release instead of the story. End only momentary
## commands; the independent Skip Mode toggle remains selected.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED and is_node_ready():
		_interrupt_input()


func _interrupt_input() -> void:
	_clear_touch_policy()
	_mod_touch_index = -1
	_mod_mouse_down = false
	_choice.cancel_contact()
	release_held_commands()
	_touch.cancel()
	_gesture_from = Vector2(-1e9, -1e9)
	$Panels.release_pointer()


func release_held_commands() -> void:
	if _hold_fast:
		release_command(27)
	if _hold_skip:
		release_command(8)


func _sync_panel_coverage() -> void:
	if covered():
		_interrupt_input()
	_sync_mod_shortcuts()
	$Panels.set_obscured(covered())
	$Backlog.set_obscured(_under_config or _under_menu or $Confirmation.visible or $SaveMenu.visible)


func set_save_menu_overlay(active: bool) -> void:
	_under_menu = active
	_sync_panel_coverage()
	_sync_bgm_menu()


func set_config_overlay(opened: bool) -> void:
	_under_config = opened
	$SaveMenu.set_obscured(opened)
	_sync_panel_coverage()
	_sync_bgm_menu()
	if not opened:
		queue_redraw()


func refresh_save_ui(loaded: bool) -> void:
	$Panels.queue_redraw()
	$SaveMenu.queue_redraw()
	if loaded:
		$SaveMenu.hide()


func _draw() -> void:
	if _font == null or _line().is_empty() or _unshown:
		return
	var wanted := _message_wanted()
	if _message.has_mod_backdrop() and (wanted or _message_instant):
		_message.refresh_mod_backdrop(size / SCREEN, _stage.window, float(_settings.value("textbox_opacity")) / 100.0)
	_message.present(wanted, _message_instant, not _stage.window)
	var face := ""
	if wanted and not presenting() and not _message.holding() and _runner.choice.is_empty():
		face = _stage.window_portrait(_line())
	_message.portrait.scale = size / SCREEN
	_message.portrait.present(face, _message.speed, _message_instant or _speed_mode == "skip_speed")
	_message_instant = false
	if not is_processing() and (_message.moving() or ((_rule_snap or _rule_alpha.is_empty())
			and _line_rules_visible() and not _dialogue.underline_rows().is_empty())):
		set_process(true)


## Whether the window, or a text without one, belongs on screen now. What is not wanted fades out as
## it last was.
func _message_wanted() -> bool:
	if _interface_hidden:
		return false
	if not _notice.is_empty():
		return true
	# CONFIG's Voice-only Auto uses the message's own voice-started flag, not the current audio player
	# (FUN_00680180). Other controls and the text's progression stay independent of its visibility.
	if _speed_mode == "auto_speed" and _line_voice_started and bool(_settings.value("option_297", false)):
		return false
	if _stage.window:
		return true
	return _runner.choice.is_empty() and not _line().stage.window and not presenting()


func _paint_box(canvas: CanvasItem) -> void:
	if _font == null or _line().is_empty() or _unshown or not _stage.window:
		return
	canvas.draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	if not _message.has_mod_backdrop():
		var opacity := float(_settings.value("textbox_opacity")) / 100.0
		_message_window.draw_page(canvas, _message_window.first_page(0), Vector2(0, 720),
			_message.backdrop_opacity(opacity))


func _refresh_reading_palette() -> void:
	var palette := "original" if _message.has_mod_backdrop() else _reading_palette
	_dialogue.set_reading_palette(palette)
	_message.set_backdrop_palette(palette != "original", DialogueView.reading_colors(palette).background)


func _paint_box_marks(canvas: CanvasItem) -> void:
	if _font == null or _line().is_empty() or _unshown or not _stage.window:
		return
	canvas.draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	if _viewed_line and _message_icons != null and int(_settings.value("option_167")) == 167:
		_message_icons.draw_viewed(canvas)


func _paint_text(canvas: CanvasItem) -> void:
	if _font == null or _line().is_empty() or _unshown:
		return
	canvas.draw_set_transform(Vector2.ZERO, 0.0, size / _dialogue.SCREEN)
	if not _runner.choice.is_empty():
		if not _notice.is_empty():
			_draw_notice(canvas)
		return
	if presenting():
		return
	if _line_rules_visible():
		for row: int in _rule_alpha:
			var origin := _rule_origin + Vector2(0, _dialogue.body_row_spacing() * row \
				+ _dialogue.dialogue_baseline() - _dialogue.DIALOGUE_TEXT.y)
			_message_window.draw_page(canvas, _rule_page, origin, _rule_alpha[row])
	_dialogue.paint(canvas, _line().stage.window)
	if not _notice.is_empty():
		_draw_notice(canvas)


func _draw_notice(canvas: CanvasItem) -> void:
	canvas.draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	canvas.draw_rect(Rect2(260, 380, 1400, 240), Color(0, 0, 0, 0.85))
	canvas.draw_multiline_string(_font, Vector2(300, 450), _notice, HORIZONTAL_ALIGNMENT_CENTER, 1320, 32, 5, Color.WHITE)


func _load_font(root: String) -> bool:
	var font := UiFont.menu_font(root)
	if font == null:
		return false
	_font = font
	return true

func _exit_tree() -> void:
	if isolated_progress:
		progress.flush()
