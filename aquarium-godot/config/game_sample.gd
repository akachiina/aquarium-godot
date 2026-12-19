extends Control
## Reconstructs the miniature GAME preview from the PC's scene and interface art.

const SavePanelArt := preload("res://presentation/save_panel_art.gd")
const BgmName := preload("res://story/story_bgm_name.gd")
const StoryFont := preload("res://presentation/story_font.gd")
const Table := preload("res://config/button_table.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const QuickConfig := preload("res://presentation/quick_config_art.gd")
const SCREEN := Vector2(1920, 1080)
const NewBadge := preload("res://presentation/new_save_badge.gd")
const GAUGE_TICKS := 180
const GAUGE_OPTIONS := [152, 154]

var _background: Texture2D
var _layout: Layout
var _settings: Settings
var _font: Font
var _text: String
var _quick: QuickConfig
var _preview := {}
var _clock := 0.0
var _motion_ticks := 8
var _save_width := 45
var _save_ticks := 0
var _quick_ticks := 0
var _badge_tick := 0
var _gauge_motion_ticks := 16
var _gauge_tick := 0
var _gauge_fades := [0, 0]
var _gauge_art: Array[Dictionary] = []
var _bgm: BgmName
var _bgm_ticks := 0
var _bgm_age := 0
var _bgm_track := 0
var _standby_sequence := -1
var _standby_timings: Array = []
var _standby_origin := Vector2.ZERO
var _standby_period := 1
var _standby_tick := 0
var _viewed_sequence := -1
var _viewed_origin := Vector2.ZERO


func _ready() -> void:
	visibility_changed.connect(_visibility_changed)
	_visibility_changed()


func _visibility_changed() -> void:
	var active := is_visible_in_tree() and _settings != null
	set_process(active)
	if not active:
		return
	_motion_ticks = BarMotion.ticks(float(_settings.value("menu_animation_speed", 50)))
	_clock = 0.0
	_save_ticks = 0
	_quick_ticks = 0
	_badge_tick = 0
	var speed := roundi(clampf(float(_settings.value("option_258", 50)), 0.0, 100.0) * 0.32)
	_gauge_motion_ticks = maxi(1, 32 - speed)
	_gauge_tick = 0
	_gauge_fades = [0, 0]
	_bgm_ticks = 0
	_bgm_age = 0
	_standby_tick = 0
	if _bgm != null:
		_bgm.refresh_style()
	queue_redraw()


func setup(layout: Layout, settings: Settings, root: String, font: Font, text: String) -> void:
	_background = layout.sample_background
	if _background == null:
		_background = Assets.ui_image("visual/bg14a")
	_layout = layout
	_settings = settings
	_font = font
	_text = text
	_quick = QuickConfig.new(layout.rows, layout.atlases.quickconfigbar, layout.atlases.slider)
	var save: Pages = layout.atlases.get("save")
	if save != null:
		_save_width = maxi(1, int(save.bounds(save.first_page(0)).size.x))
	_gauge_art.clear()
	var table := Table.new().load_table(root.path_join("config/system.dat"))
	var gauge: Pages = layout.atlases.get("timegauge")
	if gauge != null and table.ok and not table.rows.is_empty() and table.rows[0].size() > 398:
		var row: Array = table.rows[0]
		for fields in [391, 395]: # sequences for the plate and fill, followed by x/y
			var fill := gauge.first_page(row[fields + 1])
			_gauge_art.append({"plate": row[fields], "fill": gauge.region_texture(fill),
				"area": gauge.bounds(fill), "origin": Vector2(row[fields + 2], row[fields + 3])})
		var icons: Pages = layout.atlases.get("messageicon")
		if icons != null:
			var origin := Vector2(row[340], row[341])
			_standby_sequence = row[353] # normal (type 0) message window in CONFIG
			_standby_origin = origin + Vector2(row[356], row[357])
			_standby_timings = icons.inclusive_timings(_standby_sequence)
			_standby_period = maxi(1, _standby_timings.reduce(func(sum: int, ticks: float) -> int: return sum + int(ticks), 0))
			_viewed_sequence = row[358]
			_viewed_origin = origin + Vector2(row[359], row[360])
	var display := BgmName.new()
	if display.setup(root, str(settings.value("ui_language")), StoryFont.resolve(root, ""), settings):
		_bgm = display
		add_child(display)
		display.refresh_style()
	else:
		display.free()



func set_sample_music(track: int) -> void:
	_bgm_track = maxi(0, track)
	queue_redraw()


func preview_option(key: String = "", value: Variant = null) -> void:
	var next := {} if key.is_empty() else {key: value}
	if next != _preview:
		_preview = next
		queue_redraw()


func preview_value(key: String, fallback: Variant = null) -> Variant:
	return _preview.get(key, _settings.value(key, fallback))


func _process(delta: float) -> void:
	_clock += minf(delta * 60.0, 2.0)
	var frames := int(_clock)
	if frames == 0:
		return
	_clock -= frames
	var save_target := _motion_ticks if preview_value("save_panel", 146) == 146 else 0
	var quick_target := _motion_ticks if _preview.get("quick_config_panel") == 148 else 0
	var save_next := int(move_toward(_save_ticks, save_target, frames))
	var quick_next := int(move_toward(_quick_ticks, quick_target, frames))
	var previous_badge := _badge_y()
	_badge_tick = (_badge_tick + frames) % NewBadge.PERIOD
	_gauge_tick = (_gauge_tick + frames) % GAUGE_TICKS
	var redraw := _save_ticks != save_next or _quick_ticks != quick_next or (_badge_visible() and _badge_y() != previous_badge)
	_save_ticks = save_next
	_quick_ticks = quick_next
	for index in _gauge_art.size():
		var option: int = GAUGE_OPTIONS[index]
		var target := _gauge_motion_ticks if preview_value("option_%d" % option) == option else 0
		var fade := int(move_toward(_gauge_fades[index], target, frames))
		redraw = redraw or fade > 0 or _gauge_fades[index] != fade
		_gauge_fades[index] = fade
	if _bgm != null:
		var old_bob := BgmName.bob_pixels(_bgm_age)
		_bgm_age = (_bgm_age + frames) % BgmName.HOLD_TICKS
		var next := mini(_motion_ticks, _bgm_ticks + frames) if preview_value("option_156") == 156 else 0
		redraw = redraw or next != _bgm_ticks or (next > 0 and BgmName.bob_pixels(_bgm_age) != old_bob)
		_bgm_ticks = next
	var previous := _standby_page()
	_standby_tick = (_standby_tick + frames) % _standby_period
	if redraw or (preview_value("option_169") == 169 and _standby_page() != previous):
		queue_redraw()


func _standby_page() -> int:
	var atlas: Pages = _layout.atlases.get("messageicon")
	if atlas == null or _standby_timings.is_empty():
		return -1
	return atlas.cell_page(_standby_sequence, Pages.frame_at(_standby_timings, _standby_tick))


func _save_x() -> int:
	return int(SCREEN.x) - _save_width * _save_ticks / _motion_ticks


func _quick_x() -> int:
	var width := int(QuickConfig.AREA.size.x)
	return -width + int(width * BarMotion.travel(_quick_ticks, _motion_ticks))


func _badge_visible() -> bool:
	return _save_ticks == _motion_ticks and _settings.value("option_150", 150) == 150 and _preview.get("option_150") != 151


func _badge_y() -> int:
	return NewBadge.offset(_badge_tick)


func _draw() -> void:
	if _settings == null:
		return
	draw_set_transform(Vector2.ZERO, 0, size / SCREEN)
	if _background != null:
		var dimensions := _background.get_size()
		draw_texture_rect_region(_background, Rect2(Vector2.ZERO, SCREEN),
			Rect2((dimensions - SCREEN) * 0.5, SCREEN))
	_page("sample_portrait", 8, Vector2(960, 1110))
	var opacity := float(_settings.value("textbox_opacity")) / 100.0
	_page("messagewindow", 0, Vector2(0, 720), opacity)
	var baseline := Vector2(400, 904)
	draw_string_outline(_font, baseline, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, 5, Color.WHITE)
	draw_string(_font, baseline, _text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36, Color("#303030"))
	if preview_value("option_171") == 171:
		var line_width := _font.get_string_size(_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x
		draw_line(baseline + Vector2(0, 5), baseline + Vector2(line_width, 5), Color("#303030"), 2)
	if preview_value("option_169") == 169:
		var icons: Pages = _layout.atlases.get("messageicon")
		if icons != null:
			icons.draw_page(self, _standby_page(), _standby_origin, 1.0)
	if preview_value("option_167") == 167:
		_page("messageicon", _viewed_sequence, _viewed_origin)
	for index in _gauge_art.size():
		if _gauge_fades[index] > 0:
			_draw_gauge(index)
	if _bgm != null and _bgm_ticks > 0:
		_bgm.draw_name(self, _bgm_track, _bgm_ticks, _motion_ticks, _bgm_age)
	_page("speedcontrolbar", 0, Vector2(1245, 1044))
	_page("slider", 0, Vector2(1324, 1063))
	if _quick_ticks > 0:
		_quick.draw_panel(self, Vector2(_quick_x(), QuickConfig.AREA.position.y), _settings)
	if _save_ticks > 0:
		_draw_save_panel()


func _gauge_pixels(index: int) -> int:
	var area: Rect2 = _gauge_art[index].area
	return int(area.size.x) * _gauge_tick / GAUGE_TICKS


func _draw_gauge(index: int) -> void:
	var art := _gauge_art[index]
	var alpha := mini(255, 256 * int(_gauge_fades[index]) / _gauge_motion_ticks) / 255.0
	_page("timegauge", art.plate, art.origin, alpha)
	var texture: AtlasTexture = art.fill
	var pixels := _gauge_pixels(index)
	if texture == null or pixels == 0:
		return
	var area: Rect2 = art.area
	area.position += art.origin
	var source := texture.region
	source.size.x *= pixels / area.size.x
	area.size.x = pixels
	draw_texture_rect_region(texture.atlas, area, source, Color(1, 1, 1, alpha))


func _draw_save_panel() -> void:
	var x := _save_x()
	_page("save", 0, Vector2(x, 0))
	for index in range(20, 43):
		var row: Array = _layout.rows[index]
		var point := Vector2(x + row[0], row[1])
		if index >= 21 and index <= 32:
			SavePanelArt.draw(self, _layout.atlases["save"], point, index - 20, false)
		elif row[3] >= 0:
			_page("save", row[3], point)
	if _badge_visible():
		var row: Array = _layout.rows[25]
		_page("newicon", 0, Vector2(x + row[0], row[1] + _badge_y()))


func _page(atlas: String, sequence: int, origin: Vector2, opacity: float = 1.0) -> void:
	var pages: Pages = _layout.atlases.get(atlas)
	if pages != null:
		pages.draw_page(self, pages.first_page(sequence), origin, opacity)
