extends Control
## The story, drawn with the installed game's presentation assets. The runner says where it is.

signal config_requested
signal title_requested
## The script itself went back to the title (LoadScript "Title.bin"): no question to the player.
signal story_ended
## Quicksave (true) or Quickload (false), asked by a shortcut; the app owns the slots' confirmation and the load.
signal quick_requested(save: bool)
signal system_requested(command: int, pressed: bool)
signal suspend_requested
signal slot_requested(slot: int, save: bool, edge: bool)

const Assets := preload("res://presentation/game_assets.gd")
const Table := preload("res://config/button_table.gd")
const TouchGestures := preload("res://story/touch_gestures.gd")
const Settings := preload("res://config/settings.gd")
const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const Lookahead := preload("res://story/story_lookahead.gd")
const RUSH_MSEC := 500 # advances closer than this are a reader in a hurry
const SpritePages := preload("res://presentation/sprite_pages.gd")
const StoryPanels := preload("res://story/story_panels.gd")
const SaveCards := preload("res://story/story_save_cards.gd")
const MenuAssets := preload("res://story/save_menu_assets.gd")
const Saves := preload("res://story/story_saves.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const AssignmentPanel := preload("res://config/assignment_panel.gd")
const Progress := preload("res://story/story_progress.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Stage := preload("res://story/story_stage.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Message := preload("res://story/story_message.gd")
const DialogueView := preload("res://story/dialogue_view.gd")
const Choice := preload("res://story/story_choice.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const SCREEN := Vector2(1920, 1080)
const WORK_USEC := 4000 # a frame's share of preparing what comes, while the story plays
const HELD_WORK_USEC := 12000

var _settings: Settings
var _asset_root := ""
var _language := ""
var _save_cards: SaveCards
var _font: Font
var _dialogue := DialogueView.new()
var _visuals := Visuals.new()
var _message_window := SpritePages.new()
var _runner: Runner
var _upcoming := {} # what the next advance would bring
## What the player has read and unlocked, shared by every screen and kept apart from the saves.
var progress := Progress.new()
## Where a new story begins: the opening, or the additional episode.
var first_scene := Library.FIRST_SCENE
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
## True while the screen asked for is still being built: nothing advances until it can be whole.
var waiting := false
var _under_config := false # CONFIG is open over the story
var _under_menu := false # the app's SAVE/LOAD is open over the story
var _after_wait := Callable()
var _wait_pictures: Array = []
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
## HideMenu / ShowMenu (the engine variable メニュー表示): while hidden the system bar is gone and only the keys and
## clicks that go on with the story answer.
var _menu_hidden := false
var _message := Message.new()
var _message_instant := true # the next drawing shows the window without animating it
var _speed_mode := ""
var _skip_scope := "" # "", "viewed" or "all": what a command forced on skipping
var _hold_skip := false # skipping lasts while the command's key or button is held
var _speed_bar := "" # the mode whose bar the panels show: none while a menu waits
var _stick := 0 # the direction the controller stick is held in
var _wait_seconds := 0.0
var _stage := Stage.new()
var _view: StageView
var _choice := Choice.new()
var _saves: Saves
var _voice_pending := false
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


func setup(assets: Assets, settings: Settings, language: String, saves: Saves) -> bool:
	_settings = settings
	_asset_root = assets.root
	_language = language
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
	_dialogue.setup(_font, inks.rows, settings, self, _line)
	# An @t mark follows the line's own voice only (FUN_00686470 compares the playing voice with the line's).
	_dialogue.voice_clock = func() -> int:
		return $Audio.voice_position_ms() if not str(_line().get("voice", "")).is_empty() else -1
	_dialogue.voice_seek = func(milliseconds: int) -> void: $Audio.seek_voice(milliseconds)
	var confirmation_atlas := StoryPanels.load_atlas(assets.root, "checkwindow", language)
	var table := _load_buttons(language)
	if confirmation_atlas == null or not table.ok or table.rows.size() < 145:
		return false
	$Confirmation.setup(confirmation_atlas, table.rows.slice(142, 145))
	$Confirmation.answered.connect(_answer_confirmation)
	$Audio.setup(assets.root, settings)
	_lookahead = Lookahead.new(_visuals, $Audio, _dialogue.glyphs, ink_of)
	_stage.sound_requested.connect($Audio.play_effect)
	_stage.fade_out_requested.connect($Audio.fade_out)
	_stage.music_volume_requested.connect($Audio.fade_music_volume)
	_view = StageView.new()
	_view.setup(_stage, _visuals)
	add_child(_view)
	move_child(_view, 0)
	add_child(_message)
	move_child(_message, 1)
	_message.setup(_paint_box, _paint_text)
	_saves = saves
	if not _choice.setup(assets.root, _font):
		return false
	_choice.name = "Choice"
	_choice.set_anchors_preset(Control.PRESET_FULL_RECT)
	_choice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choice.hide()
	add_child(_choice)
	move_child(_choice, 1)
	if not $Panels.setup(assets.root, language, settings, _font):
		return false
	_save_cards = SaveCards.new($Panels.save_atlas(), saves, _font, _visuals, language)
	$Panels.save_cards = _save_cards
	$SaveMenu.lock_requested.connect(saves.toggle_lock)
	$Panels.slot_lock_requested.connect(saves.toggle_lock)
	return $SaveMenu.setup(assets.root, language, table.rows, _save_cards, _settings, _font) \
		and $SaveMenu.setup_confirmation(assets.root, language) \
		and $Backlog.setup(assets.root, language, _font, _dialogue, table.rows, _settings)


func _load_buttons(language: String) -> Dictionary:
	return Table.new().load_table(Localized.table(_asset_root, language, "button.dat"))


func reload_language(language: String) -> void:
	if language == _language:
		return
	var localized := Runner.new(language)
	var translated := localized.restore(_runner.snapshot(false))
	var table := _load_buttons(language)
	var atlas := StoryPanels.load_atlas(_asset_root, "checkwindow", language)
	if not translated or not table.ok or atlas == null:
		push_warning("Could not change the story language to " + language)
		return
	if not $Panels.setup(_asset_root, language, _settings, _font) \
			or not $SaveMenu.setup(_asset_root, language, table.rows, _save_cards, _settings, _font) \
			or not $SaveMenu.setup_confirmation(_asset_root, language):
		push_warning("Could not change the story interface language to " + language)
		return
	var fraction := 1.0 if _reveal_end == 0 else _reveal_ticks / float(_reveal_end)
	var stops: Array = localized.lines.back().stops
	if _segment >= _stops().size() and fraction >= 1.0:
		_segment = stops.size()
	_segment = mini(_segment, stops.size())
	_language = language
	_runner = localized
	_upcoming = _runner.advance(false)
	_read_ahead()
	$Confirmation.set_message_atlas(atlas)
	_save_cards.set_language(language)
	_begin_reveal()
	_reveal_ticks = fraction * _reveal_end
	if fraction >= 1.0:
		_finish_reveal()
	_ask()


func _ready() -> void:
	_settings.changed.connect(_on_story_setting_changed)
	_apply_stand_speed()
	_apply_message_speed()
	_apply_effect_speed()
	$Panels.control_pressed.connect(_on_control_pressed)
	$Panels.speed_closed.connect(_set_speed_mode.bind(""))
	$Panels.slot_requested.connect(func(slot: int, save: bool): slot_requested.emit(slot, save, true))
	$SaveMenu.slot_requested.connect(func(slot: int, save: bool): slot_requested.emit(slot, save, false))
	$SaveMenu.system_requested.connect(_on_save_menu_system)
	$SaveMenu.visibility_changed.connect(_save_menu_visibility_changed)
	$Backlog.voice_requested.connect($Audio.play_voice)
	$Backlog.jump_requested.connect(_backlog_jump)
	$Backlog.system_requested.connect(_on_backlog_system)
	if _runner.lines.is_empty():
		_begin()


func _begin() -> void:
	var fresh := Stage.new().state()
	var step := _runner.start(first_scene)
	if step.kind != "line":
		_present(step)
		return
	_unshown = true
	_when_ready(Runner.pictures_of(fresh, step.cues + step.line.after), func() -> void:
		_unshown = false
		_present(step), step.line)


## Runs `then` once `pictures` and the text of `line` can be drawn; until then the screen stays as it is. Only the latest
## request counts: loading or jumping elsewhere forgets what was being waited for.
func _when_ready(pictures: Array, then: Callable, line := {}) -> void:
	waiting = false
	_after_wait = Callable()
	_lookahead.request_text(line.get("text", ""), ink_of(line.get("character", -1)))
	if _lookahead.ready(pictures):
		then.call()
		return
	_lookahead.request(pictures)
	waiting = true
	_wait_pictures = pictures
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
	if key == "textbox_opacity" or key.begins_with("text_red_") \
			or key.begins_with("text_green_") or key.begins_with("text_blue_"):
		queue_redraw()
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
	set_process(_stage.animating() or _stage.pulsing() or _message.moving() or _dialogue.moving() \
		or not _speed_mode.is_empty() or _line_advances_itself() or waiting or _lookahead.busy() or _title_pending)


## A line marked @a goes on by itself the way Auto mode does (see StoryLibrary._markup).
func _line_advances_itself() -> bool:
	return bool(_dialogue.line().get("auto_advance", false))


## Whether what was last asked for is on the screen.
func settled() -> bool:
	return not waiting and not _unshown


## True while the picture is still changing before the line may appear.
func presenting() -> bool:
	return _stage.busy() and not _trailing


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
	# A screen held for something has nothing else to do with its frame.
	_lookahead.work(HELD_WORK_USEC if waiting else WORK_USEC)
	if waiting:
		if _lookahead.ready(_wait_pictures):
			if covered(): # what was asked for happens where the player can see it
				return
			waiting = false
			_after_wait.call()
		else:
			# A reading ahead that ends meanwhile drops what it did not meet: ask again.
			_lookahead.request(_wait_pictures)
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
	if _message.moving():
		_message.advance(minf(delta, 1.0 / 30.0) * 60.0)
	if presenting():
		return
	if _message.holding():
		return
	if _dialogue.moving():
		_dialogue.advance(minf(delta, 1.0 / 30.0) * 60.0)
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
			and _skips_viewed_only() and not progress.is_read(_upcoming.line.id, _language))):
		_set_speed_mode("")
		return
	_wait_seconds += delta
	# The count runs from the end of the reveal, voice or not; Auto then also waits for the voice to end
	# (FUN_005b3ee0).
	if _wait_seconds * 60.0 < mode_wait_frames(mode) or (mode == "auto_speed" and $Audio.voice_playing()):
		return
	if paused:
		_wait_seconds = 0.0
		_segment += 1
		_begin_reveal()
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
	var speed := roundi(clampf(setting, 0.0, 100.0) * 32.0 / 100.0)
	return float((DialogueView._half_widths(shown.replace("\n", "")) + 100) * (32 - speed) / 20 + 1)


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


func save_visuals() -> Visuals:
	return _visuals


func save_menu_assets() -> MenuAssets:
	return $SaveMenu.shared_assets()


func save_menu_visible() -> bool:
	return $SaveMenu.visible


func current_speaker() -> String:
	return _dialogue.current_speaker()


func current_ink() -> Color:
	return _dialogue.current_ink()


func ink_of(swatch: int) -> Color:
	return _dialogue.ink_of(swatch)


func snapshot() -> Dictionary:
	return _runner.snapshot(not _runner.choice.is_empty() \
		or (_segment >= _stops().size() and _reveal_ticks >= _reveal_end))


## What a save made now would show in SAVE/LOAD.
func card() -> Dictionary:
	return Runner.card_of(_runner)


func restore(saved: Dictionary) -> bool:
	if not _runner.restore(saved):
		return false
	_set_menu_shown(true)
	if not _speed_mode.is_empty():
		_set_speed_mode("")
	_show_current(saved.text_complete)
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
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		viewport.set_input_as_handled()
		return
	var slot := _touch.feed(event) # always fed, so a gesture begun under a menu does not leave a finger "down"
	if slot >= 0 and not covered() and not _interface_hidden and not bool(_settings.value("disable_touch_gestures", false)):
		run_command(touch_command(slot))
	# DisableInput: the original ignores clicks, Esc, right-click and the panel keys until EnableInput.
	if _stage.input_locked and (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch):
		viewport.set_input_as_handled()
		return
	if _interface_hidden:
		if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel") \
				or (event is InputEventScreenTouch and event.pressed) \
				or (event is InputEventMouseButton and event.pressed \
					and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
			_interface_hidden = false
			$Panels.show()
			_update_menu()
			queue_redraw()
			viewport.set_input_as_handled()
		return
	if _menu_hidden and not _advances(event) and (event is InputEventKey or event is InputEventMouseButton \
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
		$SaveMenu.handle_event(event)
		viewport.set_input_as_handled()
		return
	if $Backlog.visible:
		$Backlog.handle_event(event)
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
	if $Panels.handle_event(event):
		viewport.set_input_as_handled()
		return
	if not _speed_mode.is_empty() and InputEvents.is_cancel(event):
		_set_speed_mode("")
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
	if event.is_action_pressed("ui_accept") \
			or (event is InputEventMouseButton and event.pressed \
				and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_WHEEL_DOWN]) \
			or (event is InputEventScreenTouch and event.pressed):
		if presenting():
			_stage.click()
			_refresh_stage()
			if not _stage.busy():
				_show_line()
		elif _reveal_ticks < _reveal_end and _runner.choice.is_empty():
			_finish_reveal()
		elif _stage.busy(): # what follows a held line, under its text
			_stage.click()
			_refresh_stage()
		elif not _runner.choice.is_empty():
			_click_menu(event)
		elif _segment < _stops().size():
			_segment += 1
			_begin_reveal()
		elif not _notice.is_empty():
			_notice = ""
			queue_redraw()
		else:
			_advance()
		viewport.set_input_as_handled()


func _advances(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_accept") or (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_WHEEL_DOWN])


func _set_menu_shown(shown: bool) -> void:
	_menu_hidden = not shown
	if _menu_hidden:
		$Panels.hide()
	elif not _interface_hidden:
		$Panels.show()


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
	var action := _confirm_action
	_confirm_action = Callable()
	if yes:
		if skip:
			_settings.set_value(_confirm_preference, _confirm_option + 1)
		action.call()


func _finish_reveal() -> void:
	_message.hurry()
	_dialogue.finish_reveal()
	_update_processing()
	queue_redraw()


func _advance() -> void:
	if waiting:
		return
	var step := _runner.peek()
	var coming: Array = [] if step.kind == "stop" else \
		Runner.pictures_of(_runner.picture(), step.cues + step.get("line", {}).get("after", []))
	_when_ready(coming, func() -> void:
		_present(_runner.advance())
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
	_when_ready(coming, func() -> void:
		var asked: String = _runner.choice.id
		var taken := _runner.choose(option)
		if taken.kind != "stop":
			_saves.mark_chosen(asked, option)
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
	_show_speed_bar()


func _show_speed_bar() -> void:
	var shown := _speed_mode if _runner.choice.is_empty() else ""
	if shown != _speed_bar:
		_speed_bar = shown
		$Panels.set_speed_mode(shown)


## Plays the way to the runner's new line. Skipping shows the final screen instead.
func _present(step: Dictionary) -> void:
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
func _show_current(complete := false) -> void:
	_unshown = true
	queue_redraw()
	_when_ready([_runner.picture()], func() -> void:
		_unshown = false
		_show_now()
		if complete:
			_finish_line(), _line())


func _show_now() -> void:
	$Audio.prepare([{"voice": _line().get("voice", ""), "cues": []}, _loops_of(_runner.picture())])
	_enter_line()
	$Audio.stop_voice() # a load or a jump cuts whatever was kept
	_voice_pending = false
	_after_pending = false
	$Audio.stop_effects()
	_stage.restore(_runner.picture())
	_message_instant = true
	_refresh_stage()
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
				progress.mark_read(line.id, _language)


func _enter_line() -> void:
	_mark_read()
	_upcoming = _runner.advance(false)
	_notice = ""
	_wait_seconds = 0.0
	_trailing = false
	_segment = 0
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


## The line's voice starts together with its text.
func _show_line() -> void:
	if _voice_pending and _speed_mode != "skip_speed":
		$Audio.voice_percent = _stage.voice_volume
		$Audio.play_voice(_line().voice, int(_line().get("character", -1)))
	_voice_pending = false
	if _after_pending:
		_after_pending = false
		_trailing = true
		_stage.play(_line().after)
		_refresh_stage()
	_update_menu()
	_update_processing()
	queue_redraw()


func _refresh_stage() -> void:
	_view.refresh(size)
	$Audio.set_loops(_stage.loops)
	$Audio.set_music(_stage.music)
	$Audio.set_music_volume(_stage.music_volume)
	$Audio.voice_percent = _stage.voice_volume
	queue_redraw()


## Whether skipping stops before unread text: the CONFIG choice, unless a command forced one scope ("Skip Viewed"
## and "Skip All", held or as a mode).
func _skips_viewed_only() -> bool:
	match _skip_scope:
		"viewed":
			return true
		"all":
			return false
	return _settings.value("skip_mode") == 279


func _set_speed_mode(key: String) -> void:
	_speed_mode = key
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


func _on_control_pressed(sequence: int) -> void:
	match sequence:
		3:
			_interface_hidden = true
			$Panels.hide()
			_update_menu()
			queue_redraw()
		5:
			$Audio.play_voice(_line().voice, int(_line().get("character", -1)))
		6:
			confirm_action(8, "option_237", 237, jump_previous)
		7:
			_open_backlog()
		10:
			confirm_action(9, "option_239", 239, jump_next)
		8, 9:
			_skip_scope = ""
			if _runner.choice.is_empty(): # the original starts no mode on a menu
				_set_speed_mode("auto_speed" if sequence == 8 else "skip_speed")
		11, 12:
			$SaveMenu.open(sequence == 11)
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
	return true


## AutoSave(0) only raises a flag in the original; the frame saves once a message is up (wait mode 4).
func _take_event_autosave() -> void:
	if not _event_autosave:
		return
	_event_autosave = false
	if _runner.choice.is_empty() and not _saves.autosave(snapshot(), card()):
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
	for _step in JUMP_LIMIT:
		if _runner.peek().kind == "stop":
			break
		_event_autosave = false
		var step := _runner.advance()
		moved = true
		_record(step.cues + (step.line.after if step.kind == "line" else []))
		if step.kind == "choice":
			break
		var unread: bool = not progress.is_read(step.line.id, _language)
		_mark_read()
		if _jump_stopped_by(step.cues + step.line.after) or (stop_at_new and unread):
			break
	if not moved:
		return false
	if _speed_mode != "":
		_set_speed_mode("")
	_show_current(true)
	if not _runner.choice.is_empty():
		autosave("choice")
	_take_event_autosave()
	return true


## "Jump to previous choice": back to the latest answered menu (the original keeps three; see the spec). Leaves no autosave, as no jump back does.
func jump_previous() -> bool:
	if waiting or covered():
		return false
	var menus := _backlog_rows().filter(func(row: Dictionary) -> bool: return row.has("options"))
	if menus.is_empty():
		return false
	var row: Dictionary = menus[menus.size() - 1]
	if not _runner.jump_menu(row.line, row.menu):
		return false
	if _speed_mode != "":
		_set_speed_mode("")
	_show_current(true)
	return true


## The keyboard command a key stands for in CONFIG's assignment page (`input_5_N`, else keycommand.dat's default).
func _command_of(event: InputEventKey) -> int:
	for index in AssignmentPanel.KEYBOARD_KEYS.size():
		if AssignmentPanel.KEYBOARD_KEYS[index] != event.keycode:
			continue
		var stored: Variant = _settings.value("input_5_%d" % index, null)
		if stored != null:
			if int(stored) != 0:
				return int(stored)
			continue
		if index < key_defaults.size():
			var command := 0
			var mask := int(key_defaults[index])
			while mask > 0:
				mask >>= 1
				command += 1
			if command != 0:
				return command
	return 0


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
			confirm_action(8, "option_237", 237, jump_previous)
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
			$SaveMenu.open(command == 11)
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
		17, 18, 20, 21, 26, 27: # the window, Panic Mode, screenshot and Fast Mode belong to the app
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
	var defaults: Array = AssignmentPanel.DEFAULTS[8]
	return int(_settings.value("input_8_%d" % button, defaults[button] if button < defaults.size() else 0))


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
		MOUSE_BUTTON_MIDDLE:
			if button.pressed:
				run_command(mouse_command(1))
			elif mouse_command(1) in HELD_COMMANDS:
				release_command(mouse_command(1))
			return true
		MOUSE_BUTTON_XBUTTON1, MOUSE_BUTTON_XBUTTON2:
			if button.pressed:
				run_command(mouse_command(2 if button.button_index == MOUSE_BUTTON_XBUTTON1 else 3))
			return true
	return false


## Lines and the menus answered between them, oldest first. "line" and "menu" say where a row returns to.
func _backlog_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for index in _runner.lines.size() + 1:
		var menus: Array = _runner.pending if index == _runner.lines.size() else _runner.lines[index].menus
		for menu in menus.size():
			rows.append({"voice": "", "options": menus[menu].options, "chosen": menus[menu].chosen,
				"line": index, "menu": menu})
		if index < _runner.lines.size():
			var line: Dictionary = _runner.lines[index].duplicate()
			line["line"] = index
			rows.append(line)
	return rows


func _open_backlog() -> void:
	var rows := _backlog_rows()
	$Backlog.open(rows, rows.size() - 1)


func _backlog_jump(index: int) -> void:
	var row := _backlog_rows()[index]
	confirm_action(11, "option_235", 235, func():
		$Backlog.hide()
		var moved := _runner.jump_menu(row.line, row.menu) if row.has("options") else _runner.jump(row.line)
		if moved:
			_show_current(true))


func _on_save_menu_system(sequence: int) -> void:
	match sequence:
		2:
			$SaveMenu.fade_out(config_requested.emit)
		3:
			title_requested.emit()
		4:
			confirm_action(13, "confirm_exit", 243, get_tree().quit)


## The system bar of the backlog: SAVE and LOAD open the menu over the story, the rest are the save menu's.
func _on_backlog_system(index: int) -> void:
	match index:
		0, 1:
			$Backlog.hide()
			$SaveMenu.open(index == 0)
		_:
			if index != 4: # EXIT asks first and may be refused
				$Backlog.hide()
			_on_save_menu_system(index)


func _save_menu_visibility_changed() -> void:
	$Panels.set_obscured($SaveMenu.visible)


## Whether a menu, a question, the history or CONFIG lies over the story.
func covered() -> bool:
	return _under_config or _under_menu or $SaveMenu.visible or $Confirmation.visible or $Backlog.visible


func set_save_menu_overlay(active: bool) -> void:
	_under_menu = active
	var help := $Panels.get_node_or_null("Help")
	if help != null:
		help.hide()


func set_config_overlay(opened: bool) -> void:
	_under_config = opened
	$SaveMenu.set_obscured(opened)
	$Panels.set_obscured(opened or $SaveMenu.visible)


func refresh_save_ui(loaded: bool) -> void:
	$Panels.queue_redraw()
	$SaveMenu.queue_redraw()
	if loaded:
		$SaveMenu.hide()


func _draw() -> void:
	if _font == null or _line().is_empty() or _unshown:
		return
	_message.present(_message_wanted(), _message_instant, not _stage.window)
	_message_instant = false
	if _message.moving() and not is_processing():
		set_process(true)


## Whether the window, or a text without one, belongs on screen now. What is not wanted fades out as
## it last was.
func _message_wanted() -> bool:
	if _interface_hidden:
		return false
	if _stage.window or not _notice.is_empty():
		return true
	return _runner.choice.is_empty() and not _line().stage.window and not presenting()


func _paint_box(canvas: CanvasItem) -> void:
	if _font == null or _line().is_empty() or _unshown or not _stage.window:
		return
	canvas.draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	_message_window.draw_page(canvas, _message_window.first_page(0), Vector2(0, 720),
		float(_settings.value("textbox_opacity")) / 100.0)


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
