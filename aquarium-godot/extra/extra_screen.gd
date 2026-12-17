extends Control
## BONUS from the title: the original's EXTRA MENU. Two tabs, CG MODE and MUSIC MODE (the Replay and Event tabs the
## engine's classes know are not shown by the original).
## All of it is drawn in the 1920x1080 space from the original's own pictures and tables. Nothing here writes the
## player's progress: it only reads what the catalogue says is open.
##
## CG MODE: one tile per group of the gallery (4 columns, three rows shown, the wheel moves by rows). An open group
## shows the thumbnail of its first open CG; a click or Enter shows the group's open CGs one after another in full
## screen, and after the last one the grid comes back. A closed group is NO DATA.
##
## MUSIC MODE: the 16 tracks in two columns (a closed one is a blank pill). Under both tabs a bar plays them
## (extra_player.gd): title, elapsed/total time, previous, play/pause, stop, next and the repeat/shuffle mode.

signal closed

const Catalog := preload("res://extra/extra_catalog.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const StoryVisuals := preload("res://story/story_visuals.gd")
const Player := preload("res://extra/extra_player.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const TabGroup := preload("res://presentation/pc_tab_group.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const UiSounds := preload("res://presentation/ui_sounds.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const PulseGlow := preload("res://presentation/pulse_glow.gd")
const Table := preload("res://config/button_table.gd")
const Settings := preload("res://config/settings.gd")
const AtlasButton := preload("res://presentation/atlas_button.gd")

const SCREEN := Vector2(1920, 1080)
const TABS := ["CG MODE", "MUSIC MODE"]
## button.dat's rows for this screen (x, y, -, page of the first state, of the second, of the pulse, help text):
## the two tabs, then the player bar's buttons, relative to the bar. Three rows share the mode button's place.
const TAB_ROWS := [136, 137]
const BAR_ROWS := [119, 120, 121, 122] # previous, play or pause, stop, next
const MODE_ROWS := [123, 124, 125] # repeat-one, repeat-all, shuffle
const COLUMNS := 4
const VISIBLE_ROWS := 3
const TILE := Vector2(422, 237)
const FIRST_TILE := Vector2(60, 150)
const TILE_STEP := Vector2(448, 286.5)
const WHEEL_ROWS := 1
const TILE_STEP_SECONDS := 50.0 / 60.0
const SCROLLBAR_ORIGIN := 1873.0
const VIEW_FADE := 0.2
const PILL := Vector2(874, 92)
const PILL_FIRST := Vector2(60, 130.5)
const PILL_STEP := Vector2(879, 108)
const PILL_ROWS := 8
const BAR_ORIGIN := Vector2(828, 1034)
const TITLE_ORIGIN := Vector2(853, 1048)
const TIME_FIRST := Vector2(1397, 1057)
const TIME_PITCH := 12.0
const DIGIT_PAGE := 1 # soundbar.spm: pages 1..10 are the digits, then ":" and "/"
const COLON_PAGE := 11
const SLASH_PAGE := 12
const BAR_PAGE := 13

var _root := ""
var _catalog: RefCounted
var _progress: RefCounted
var _visuals: StoryVisuals
var _bars := Pages.new()
var _tab := 0
var _cursor := 0
var _cursor_shown := false
var _top_row := 0
var _dragging_bar := false
var _tile_clock := 0.0
var _tile_step := 0
## The CG on screen: {group, entries (the open ones), index}, or {} while the grid shows.
var _view := {}
var _view_alpha := 0.0
var _ui := UiSounds.new()
var _settings: Settings
var _help := PcHelp.new()
var _tab_buttons: Array[AtlasButton] = []
var _bar_buttons: Array[AtlasButton] = []
var _mode_buttons: Array[AtlasButton] = []
var _glow := PulseGlow.new()
var _leaving := false
var _music_cursor := 0
var _music_cursor_shown := false
var _bar_art := Pages.new()
var _title_art := Pages.new()
var _name_art := Pages.new()
var _playing_name_art := Pages.new()
var _player: Player


## The pictures it draws, by logical name: declared to the preparation, never loaded by the screen itself.
static func pictures(root: String, language: String) -> Array:
	return ["visual/visual_cgmode", "visual/visual_musicmode", "system/extramodebarbutton", "system/cgthumbnail",
		"system/scrollbar", "system/soundbarbutton", "system/bgmthumbnail_0",
		Localized.image(root, language, "bgmtitle.png"), Localized.image(root, language, "playbgmname.png")]


func setup(root: String, language: String, progress: RefCounted, settings: Settings) -> bool:
	_root = root
	_settings = settings
	_progress = progress
	_catalog = Catalog.open(root, language)
	if _catalog == null:
		return false
	var bar_texture := Assets.ui_image("system/extramodebarbutton")
	if not _bars.open(root.path_join("system/extramodebar.spm")) or bar_texture == null:
		return false
	_bars.set_texture("extramodebarbutton.png", bar_texture)
	if not _open_music(root, language):
		return false
	_visuals = StoryVisuals.new()
	if not _visuals.setup(root):
		return false
	var rows: Dictionary = Table.new().load_table(Localized.table(root, language, "button.dat"))
	var font := UiFont.menu_font(root)
	if not rows.get("ok", false) or font == null:
		return false
	_ui.setup(root)
	_help.setup(root, font)
	if not _build_buttons(rows.rows):
		return false
	return Assets.ui_image("visual/visual_cgmode") != null and Assets.ui_image("system/cgthumbnail") != null


## The player bar's and the track pills' pictures: soundbar.spm, bgmtitle.spm (the small blue title on the bar),
## bgmname.spm (the white title on a pink pill) and playbgmname.spm (the same on the blue pill of the playing track).
func _open_music(root: String, language: String) -> bool:
	var titles := Assets.ui_image(Localized.image(root, language, "bgmtitle.png"))
	var names := Assets.ui_image(Localized.image(root, language, "playbgmname.png"))
	var buttons := Assets.ui_image("system/soundbarbutton")
	var pill := Assets.ui_image("system/bgmthumbnail_0")
	var blue := Assets.ui_image("system/playbgmthumbnail")
	if titles == null or names == null or buttons == null or pill == null or blue == null:
		return false
	for entry: Array in [[_bar_art, "soundbar", {"soundbarbutton.png": buttons}],
			[_title_art, "bgmtitle", {"bgmtitle.png": titles}],
			[_name_art, "bgmname", {"playbgmname.png": names, "playbgmthumbnail.png": blue}],
			[_playing_name_art, "playbgmname", {"playbgmname.png": names, "playbgmthumbnail.png": blue}]]:
		var pages: Pages = entry[0]
		if not pages.open(root.path_join("system/%s.spm" % entry[1])):
			return false
		for image: String in entry[2]:
			pages.set_texture(image, entry[2][image])
	_player = Player.new()
	_player.setup(root, _catalog.tracks, func(track: int) -> bool: return _catalog.track_open(_progress, track))
	_player.changed.connect(queue_redraw)
	return true


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	add_child(_player)
	add_child(_ui)
	_glow.painter = _paint_glow
	add_child(_glow)
	for button in _tab_buttons + _bar_buttons + _mode_buttons:
		add_child(button)
	add_child(_help)
	TabGroup.select(_tab_buttons, _tab)
	grab_focus()


## The tabs and the player bar's buttons from button.dat, as the shared AtlasButtons: they hover, focus, pulse and
## take the mouse themselves; the rows give their place, their pictures and their help text.
func _build_buttons(rows: Array) -> bool:
	for tab in TAB_ROWS.size():
		var button := _make_button(_bars, rows[TAB_ROWS[tab]], Vector2.ZERO, TAB_ROWS[tab], select_tab.bind(tab))
		if button == null:
			return false
		_tab_buttons.append(button)
	var actions := [press_button.bind(0), press_button.bind(1), press_button.bind(2), press_button.bind(3)]
	for index in BAR_ROWS.size():
		var button := _make_button(_bar_art, rows[BAR_ROWS[index]], BAR_ORIGIN, BAR_ROWS[index], actions[index])
		if button == null:
			return false
		_bar_buttons.append(button)
	for row in MODE_ROWS:
		var button := _make_button(_bar_art, rows[row], BAR_ORIGIN, row, press_button.bind(4))
		if button == null:
			return false
		_mode_buttons.append(button)
	return true


func _make_button(atlas: Pages, row: Array, origin: Vector2, row_index: int, action: Callable) -> AtlasButton:
	var button := TabGroup.create_button(atlas, row, origin, row_index)
	if button == null:
		return null
	button.focus_mode = Control.FOCUS_NONE # the screen's own cursor takes the keys
	button.mouse_filter = Control.MOUSE_FILTER_PASS # wheel and right click still reach the screen
	button.pressed.connect(action)
	button.mouse_entered.connect(_ui.cue.bind("cursor"))
	_help.attach(button, str(row[6]), _settings)
	return button


func _process(delta: float) -> void:
	if _catalog == null:
		return
	var chrome := _view.is_empty()
	for button in _tab_buttons + _bar_buttons:
		button.visible = chrome
	for index in _mode_buttons.size():
		_mode_buttons[index].visible = chrome and index == _player.mode
	var playing := _player.state == Player.State.PLAYING
	if _bar_buttons[1].active == playing: # "active" shows the first state: play; the second is pause
		_bar_buttons[1].active = not playing
	_tile_clock += delta
	var step := int(_tile_clock / TILE_STEP_SECONDS)
	if step != _tile_step:
		_tile_step = step
		queue_redraw()
		_glow.queue_redraw()
	var cursor_on := chrome and ((_tab == 0 and _cursor_shown) or (_tab == 1 and _music_cursor_shown))
	_glow.visible = chrome
	_glow.update(delta, cursor_on)


# --- state the tests read -------------------------------------------------------------------------

func tab() -> int:
	return _tab


## The help chip's text while it is up, "" otherwise.
func help_text() -> String:
	return _help.text if _help.visible else ""


func tile_rect(index: int) -> Rect2:
	return _tile_rect(index)


func cursor() -> int:
	return _cursor


func top_row() -> int:
	return _top_row


func viewing() -> Dictionary:
	return _view


## What the tile of `group` shows: "locked" (NO DATA) or "open".
func tile_state(group: int) -> String:
	return "open" if not _showable(group).is_empty() else "locked"


func music_cursor() -> int:
	return _music_cursor


func player() -> Player:
	return _player


func rows() -> int:
	return ceili(float(_catalog.groups.size()) / COLUMNS)


func max_top_row() -> int:
	return maxi(rows() - VISIBLE_ROWS, 0)


# --- the CGs of a group ---------------------------------------------------------------------------

## The CGs of `group` the player has and whose pictures exist, in the group's order.
func _showable(group: int) -> Array:
	return _catalog.open_entries(_progress, group).filter(func(entry: Dictionary) -> bool: return entry.image)


func _tile_rect(index: int) -> Rect2:
	var row := index / COLUMNS - _top_row
	return Rect2(FIRST_TILE + Vector2((index % COLUMNS) * TILE_STEP.x, row * TILE_STEP.y), TILE)


func _tile_at(point: Vector2) -> int:
	for index in range(_top_row * COLUMNS, mini((_top_row + VISIBLE_ROWS) * COLUMNS, _catalog.groups.size())):
		if _tile_rect(index).has_point(point):
			return index
	return -1


# --- the music page and the bar ------------------------------------------------------------------

func _pill_rect(index: int) -> Rect2:
	return Rect2(PILL_FIRST + Vector2((index % 2) * PILL_STEP.x, (index / 2) * PILL_STEP.y), PILL)


func _pill_at(point: Vector2) -> int:
	for index in _catalog.tracks.size():
		if _pill_rect(index).has_point(point):
			return index
	return -1


## The bar's buttons, left to right: previous, play/pause, stop, next, mode.
func press_button(index: int) -> void:
	match index:
		0: _player.step(-1)
		1: _player.toggle()
		2: _player.stop()
		3: _player.step(1)
		4: _player.cycle_mode()
		_: return
	_ui.cue("select")


func play_pill(index: int) -> bool:
	if index < 0 or index >= _catalog.tracks.size() or not _catalog.track_open(_progress, index):
		return false
	if _player.state == Player.State.PLAYING and _player.current == index:
		return true
	_ui.cue("select")
	return _player.play_track(index)


func move_music_cursor(step: int) -> void:
	_music_cursor_shown = true
	var target := clampi(_music_cursor + step, 0, _catalog.tracks.size() - 1)
	if target != _music_cursor:
		_music_cursor = target
		_ui.cue("cursor")
	queue_redraw()


func _music_key(event: InputEvent) -> bool:
	if event.is_action_pressed("ui_accept"):
		play_pill(_music_cursor)
	elif event.is_action_pressed("ui_left"):
		move_music_cursor(-1)
	elif event.is_action_pressed("ui_right"):
		move_music_cursor(1)
	elif event.is_action_pressed("ui_up"):
		move_music_cursor(-2)
	elif event.is_action_pressed("ui_down"):
		move_music_cursor(2)
	else:
		return false
	return true


## Keys of the bar, in both tabs: space pauses and resumes, End stops, M changes the mode; Page Up and Page Down
## are the previous and next track where the grid has nothing to scroll (MUSIC MODE). The pad's X pauses too.
func _bar_key(event: InputEvent) -> bool:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: press_button(1)
			KEY_END: press_button(2)
			KEY_M: press_button(4)
			KEY_PAGEUP:
				if _tab != 1:
					return false
				press_button(0)
			KEY_PAGEDOWN:
				if _tab != 1:
					return false
				press_button(3)
			_: return false
		return true
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_X:
		press_button(1)
		return true
	return false


# --- actions --------------------------------------------------------------------------------------

func select_tab(tab: int) -> void:
	if tab == _tab or tab < 0 or tab >= TABS.size() or not _view.is_empty():
		return
	_tab = tab
	TabGroup.select(_tab_buttons, _tab)
	_ui.cue("cursor")
	queue_redraw()


func move_cursor(step: int) -> void:
	_cursor_shown = true
	var target := clampi(_cursor + step, 0, _catalog.groups.size() - 1)
	if target != _cursor:
		_cursor = target
		_ui.cue("cursor")
	_scroll_to(_cursor)
	queue_redraw()


func scroll(rows_down: int) -> void:
	_top_row = clampi(_top_row + rows_down, 0, max_top_row())
	queue_redraw()


func _scroll_to(index: int) -> void:
	var row := index / COLUMNS
	if row < _top_row:
		_top_row = row
	elif row >= _top_row + VISIBLE_ROWS:
		_top_row = row - VISIBLE_ROWS + 1


## Opens the group's CGs in full screen; a closed group does nothing.
func open_group(group: int) -> bool:
	var entries := _showable(group)
	if entries.is_empty():
		return false
	_view = {"group": group, "entries": entries, "index": 0}
	_request_view()
	_ui.cue("select")
	_fade_view()
	return true


func step_view(direction: int) -> void:
	if _view.is_empty():
		return
	var next: int = _view.index + direction
	if next < 0:
		return
	if next >= _view.entries.size():
		close_view()
		return
	_view.index = next
	_request_view()
	_ui.cue("cursor")
	queue_redraw()


func close_view() -> void:
	if _view.is_empty():
		return
	_view = {}
	_visuals.let_go()
	_ui.cue("cancel")
	queue_redraw()


func leave() -> void:
	if _leaving:
		return
	_leaving = true
	_ui.cue("cancel")
	closed.emit()


func _request_view() -> void:
	_visuals.request(_picture(_view.entries[_view.index]))


func _picture(entry: Dictionary) -> Dictionary:
	return {"background": {"row": entry.flag, "x": 0, "y": 0, "zoom": 100, "gray": false}, "layers": {}, "stands": {},
		"planes": {}, "fade": 0.0}


func _fade_view() -> void:
	_view_alpha = 0.0
	var tween := create_tween()
	tween.tween_method(func(value: float) -> void:
		_view_alpha = value
		queue_redraw(), 0.0, 1.0, VIEW_FADE)


# --- input ----------------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_dragging_bar = false
	if event is InputEventMouseMotion and _dragging_bar:
		_scroll_pointer(event.position.y)
		accept_event()
		return
	if event is InputEventMouseMotion and _view.is_empty():
		_hover(event.position)
		return
	if event is InputEventMouseButton and event.pressed:
		_mouse_button(event)
		return
	if not _view.is_empty():
		_view_key(event)
		return
	if _bar_key(event):
		accept_event()
		return
	if _tab == 1 and not event.is_action_pressed("ui_cancel") and _music_key(event):
		accept_event()
		return
	if event.is_action_pressed("ui_cancel"):
		leave()
	elif _tab == 0 and event.is_action_pressed("ui_accept"):
		open_group(_cursor)
	elif event.is_action_pressed("ui_left") and _tab == 0:
		move_cursor(-1)
	elif event.is_action_pressed("ui_right") and _tab == 0:
		move_cursor(1)
	elif event.is_action_pressed("ui_up") and _tab == 0:
		move_cursor(-COLUMNS)
	elif event.is_action_pressed("ui_down") and _tab == 0:
		move_cursor(COLUMNS)
	elif event.is_action_pressed("ui_page_up"):
		scroll(-VISIBLE_ROWS)
	elif event.is_action_pressed("ui_page_down"):
		scroll(VISIBLE_ROWS)
	elif event.is_action_pressed("ui_focus_next") or _shoulder(event, JOY_BUTTON_RIGHT_SHOULDER):
		select_tab(1)
	elif event.is_action_pressed("ui_focus_prev") or _shoulder(event, JOY_BUTTON_LEFT_SHOULDER):
		select_tab(0)
	else:
		return
	accept_event()


func _hover(point: Vector2) -> void:
	if _tab == 1:
		var pill := _pill_at(point)
		_music_cursor_shown = pill >= 0
		if pill >= 0:
			if pill != _music_cursor:
				_ui.cue("cursor")
			_music_cursor = pill
	else:
		var index := _tile_at(point)
		if index >= 0 and (index != _cursor or not _cursor_shown):
			_cursor = index
			_cursor_shown = true
			_ui.cue("cursor")
		elif index < 0:
			_cursor_shown = false
	queue_redraw()
	_glow.queue_redraw()


func _shoulder(event: InputEvent, button: int) -> bool:
	return event is InputEventJoypadButton and event.pressed and event.button_index == button


func _view_key(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		close_view()
	elif event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_right") or event.is_action_pressed("ui_down"):
		step_view(1)
	elif event.is_action_pressed("ui_left") or event.is_action_pressed("ui_up"):
		step_view(-1)
	else:
		return
	accept_event()


func _mouse_button(event: InputEventMouseButton) -> void:
	if not _view.is_empty():
		if InputEvents.is_right_click(event):
			close_view()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			step_view(-1)
		elif InputEvents.is_advance(event):
			step_view(1)
		accept_event()
		return
	if InputEvents.is_right_click(event):
		leave()
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		scroll(WHEEL_ROWS)
	elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
		scroll(-WHEEL_ROWS)
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.position.x >= SCROLLBAR_ORIGIN - 8.0 and max_top_row() > 0:
			_dragging_bar = true
			_scroll_pointer(event.position.y)
			return
		if _tab == 1:
			var pill := _pill_at(event.position)
			if pill >= 0:
				_music_cursor = pill
				_music_cursor_shown = true
				play_pill(pill)
				accept_event()
				return
		var index := _tile_at(event.position) if _tab == 0 else -1
		if index >= 0:
			_cursor = index
			_cursor_shown = true
			open_group(index)
	accept_event()


# --- drawing --------------------------------------------------------------------------------------

func _draw() -> void:
	if _catalog == null:
		return
	if not _view.is_empty():
		_visuals.draw_picture(self, _picture(_view.entries[_view.index]), Rect2(Vector2.ZERO, SCREEN), 1.0)
		if _view_alpha < 1.0:
			draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(0, 0, 0, 1.0 - _view_alpha))
		return
	var background := Assets.ui_image("visual/visual_cgmode" if _tab == 0 else "visual/visual_musicmode")
	draw_texture_rect(background, Rect2(Vector2.ZERO, SCREEN), false)
	if _tab == 0:
		_draw_grid()
		_draw_scrollbar()
	else:
		_draw_pills()
	_draw_bar()


## A pink pill per track: a closed one is blank, an open one carries its title, the one on the bar is the blue pill.
func _draw_pills() -> void:
	var pill := Assets.ui_image("system/bgmthumbnail_0")
	for index in _catalog.tracks.size():
		var rect := _pill_rect(index)
		draw_texture_rect(pill, rect, false)
		if not _catalog.track_open(_progress, index):
			continue
		var bgm: int = _catalog.tracks[index].bgm
		var on_bar: bool = _player.current == index and _player.state != Player.State.STOPPED
		(_playing_name_art if on_bar else _name_art).draw_page(self, bgm, rect.position + PILL / 2.0, 1.0)


func _draw_bar() -> void:
	_bar_art.draw_page(self, BAR_PAGE, BAR_ORIGIN, 1.0)
	if _player.current >= 0:
		var bgm: int = _catalog.tracks[_player.current].bgm
		_title_art.draw_page(self, bgm + (1 if bgm >= 10 else 0), TITLE_ORIGIN, 1.0)
	var line := time_text()
	for index in line.length():
		var glyph := line[index]
		var page := SLASH_PAGE if glyph == "/" else COLON_PAGE if glyph == ":" else DIGIT_PAGE + int(glyph)
		_bar_art.draw_page(self, page, TIME_FIRST + Vector2(index * TIME_PITCH, 0.0), 1.0)


## "mm:ss/mm:ss": where the track is and how long it is; zeroes before the first one.
func time_text() -> String:
	var here := int(_player.position())
	var total := int(_player.total())
	return "%02d:%02d/%02d:%02d" % [here / 60, here % 60, total / 60, total % 60]


## What the cursor is on, for the pulsing glow: the tile's picture (NO DATA included) or the pill, drawn again.
func _paint_glow(canvas: Control) -> void:
	if _catalog == null or not _view.is_empty():
		return
	if _tab == 0 and _cursor_shown:
		canvas.draw_texture_rect(_tile_picture(_cursor), _tile_rect(_cursor), false)
	elif _tab == 1 and _music_cursor_shown:
		canvas.draw_texture_rect(Assets.ui_image("system/bgmthumbnail_0"), _pill_rect(_music_cursor), false)


## The picture a tile shows: its first open CG's thumbnail, or the blank NO DATA one.
## The thumbnails a group's tile steps through: those of its open CGs that have one.
func _tile_cycle(index: int) -> Array:
	return _showable(index).filter(func(entry: Dictionary) -> bool: return entry.thumbnail != "")


func tile_variants(index: int) -> int:
	return _tile_cycle(index).size()


## Every open CG of a group takes the tile in turn, on one clock for the whole grid: a hard cut every 50 engine
## ticks (recording of the original, 0.83 s between cuts, three CGs in the first group).
func _tile_picture(index: int) -> Texture2D:
	var cycle := _tile_cycle(index)
	var picture: Texture2D = null
	if not cycle.is_empty():
		picture = Assets.ui_image(cycle[_tile_step % cycle.size()].thumbnail)
	return picture if picture != null else Assets.ui_image("system/cgthumbnail")


func _draw_grid() -> void:
	var last := mini((_top_row + VISIBLE_ROWS) * COLUMNS, _catalog.groups.size())
	for index in range(_top_row * COLUMNS, last):
		var rect := _tile_rect(index)
		draw_texture_rect(_tile_picture(index), rect, false)


## Drags the handle: the pointer's height places its centre, so a grab does not jump.
func _scroll_pointer(y: float) -> void:
	var height := SCREEN.y * VISIBLE_ROWS / rows()
	var fraction := clampf((y - height / 2.0) / (SCREEN.y - height), 0.0, 1.0)
	_top_row = clampi(roundi(fraction * max_top_row()), 0, max_top_row())
	queue_redraw()


## The scroll bar: scrollbar.spm's white track and a pink handle (its cap, body and cap pages) as tall as the part
## of the grid on screen.
func _draw_scrollbar() -> void:
	if max_top_row() == 0:
		return
	var texture := Assets.ui_image("system/scrollbar")
	draw_texture_rect_region(texture, Rect2(SCROLLBAR_ORIGIN + 5.0, 0, 20, SCREEN.y), Rect2(17, 0, 20, 1079))
	var height := SCREEN.y * VISIBLE_ROWS / rows()
	var top := (SCREEN.y - height) * float(_top_row) / max_top_row()
	var x := SCROLLBAR_ORIGIN + 10.0
	draw_texture_rect_region(texture, Rect2(x, top + 2.0, 11, 10), Rect2(56, 0, 11, 10))
	draw_texture_rect_region(texture, Rect2(x, top + 12.0, 11, height - 24.0), Rect2(57, 36, 10, 10))
	draw_texture_rect_region(texture, Rect2(x, top + height - 12.0, 11, 10), Rect2(57, 78, 10, 10))
