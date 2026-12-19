extends Control
## The PC's shared voice playback and Auto wait gauge (CTimeGauge).

const Pages := preload("res://presentation/sprite_pages.gd")
const Panels := preload("res://story/story_panels.gd")
const Settings := preload("res://config/settings.gd")
const Table := preload("res://config/button_table.gd")
const SCREEN := Vector2(1920, 1080)
const VOICE_FIELDS := 391 # system.dat: base sequence, fill sequence, origin x and y
const AUTO_FIELDS := 395

var _atlas: Pages
var _base_page: int
var _fill: AtlasTexture
var _fill_rect: Rect2
var _origin: Vector2
var _settings: Settings
var _read_clock: Callable
var _covered: Callable
var _option_key: String
var _option_row: int
var _player: AudioStreamPlayer
var _fill_pixels := 0
var _fade := 0.0


func setup(root: String, language: String, settings: Settings, fields: int, option: int,
		read_clock: Callable, covered: Callable) -> bool:
	var table := Table.new().load_table(root.path_join("config/system.dat"))
	if not table.ok or table.rows.is_empty() or table.rows[0].size() < fields + 4:
		return false
	var row: Array = table.rows[0]
	_atlas = Panels.load_atlas(root, "timegauge", language)
	if _atlas == null:
		return false
	_base_page = _atlas.first_page(int(row[fields]))
	var fill_page := _atlas.first_page(int(row[fields + 1]))
	_fill = _atlas.region_texture(fill_page)
	_fill_rect = _atlas.bounds(fill_page)
	if _base_page < 0 or _fill == null or not _fill_rect.has_area():
		return false
	_origin = Vector2(int(row[fields + 2]), int(row[fields + 3]))
	_settings = settings
	_read_clock = read_clock
	_covered = covered
	_option_key = "option_%d" % option
	_option_row = option
	return true


func watch_voice(player: AudioStreamPlayer) -> void:
	_player = player
	var ended := _completed.bind(player)
	if not player.finished.is_connected(ended):
		player.finished.connect(ended, CONNECT_ONE_SHOT)
	wake()


func wake() -> void:
	set_process(true)


func stop() -> void:
	_fade = 0.0
	hide()
	set_process(false)


func _completed(player: AudioStreamPlayer) -> void:
	# The old voice can finish during its fade, but no longer drives this gauge.
	if player == _player and player.name == &"Voice":
		_fill_pixels = int(_fill_rect.size.x)
		queue_redraw()


func _process(delta: float) -> void:
	var fraction: float = _read_clock.call()
	var old_fill := _fill_pixels
	var old_fade := _fade
	if int(_settings.value(_option_key)) != _option_row:
		stop()
		return
	if fraction >= 0.0:
		_fill_pixels = floori(minf(fraction, 1.0) * _fill_rect.size.x)
	# The gauge fades over 32 - menu speed ticks, not the other panels' slide duration.
	var menu_speed := roundi(clampf(float(_settings.value("menu_animation_speed", 50)), 0.0, 100.0) * 0.32)
	var step := minf(delta, 1.0 / 30.0) * 60.0 / maxi(1, 32 - menu_speed)
	_fade = move_toward(_fade, 1.0 if fraction >= 0.0 and not _covered.call() else 0.0, step)
	visible = _fade > 0.0
	if old_fade != _fade or old_fill != _fill_pixels:
		queue_redraw()
	if not visible and fraction < 0.0:
		set_process(false)


func _draw() -> void:
	draw_set_transform(Vector2.ZERO, 0.0, size / SCREEN)
	_atlas.draw_page(self, _base_page, _origin, _fade)
	if _fill_pixels == 0:
		return
	var rect := _fill_rect
	rect.position += _origin
	rect.size.x = _fill_pixels
	var source := _fill.region
	source.size.x *= _fill_pixels / _fill_rect.size.x
	draw_texture_rect_region(_fill.atlas, rect, source, Color(1, 1, 1, _fade))
