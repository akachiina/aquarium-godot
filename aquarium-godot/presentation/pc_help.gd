extends Label
## Original help chip and screen-edge placement, shared by CONFIG and story buttons.

const UiLocale := preload("res://presentation/ui_locale.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Motion := preload("res://presentation/bar_motion.gd")

var _settings: Settings
var _age := 0.0
var _ticks := 1
var _owner: Variant



static func enabled(settings: Settings) -> bool:
	return int(settings.value("tooltips", 191)) == 191


func setup(root: String, face: Font, settings: Settings = null) -> void:
	_settings = settings
	remove_theme_font_override("font")
	var box := StyleBoxTexture.new()
	box.texture = Assets.ui_image("system/helpchip")
	box.set_texture_margin(SIDE_LEFT, 10)
	box.set_texture_margin(SIDE_TOP, 10)
	box.set_texture_margin(SIDE_RIGHT, 15)
	box.set_texture_margin(SIDE_BOTTOM, 14)
	for side: int in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_content_margin(side, 6)
	add_theme_stylebox_override("normal", box)
	add_theme_font_override("font", face)
	add_theme_color_override("font_color", Color(0.05, 0.85, 0.98, 1))
	add_theme_color_override("font_outline_color", Color.BLACK)
	add_theme_constant_override("outline_size", 6)
	add_theme_font_size_override("font_size", 30)
	mouse_filter = MOUSE_FILTER_IGNORE
	z_index = 100
	hide()
	set_process(false)


func present(description: String, bounds: Rect2, available: Vector2, owner: Variant = null, key := "") -> void:
	if description.is_empty():
		hide()
		set_process(false)
		return
	# Prefer the original button-table row across screens and languages;
	# keep source-key packs authored with earlier APIs compatible.
	var legacy := UiLocale.text("help.source." + description.strip_edges(), description)
	description = UiLocale.text(key, legacy) if not key.is_empty() else legacy
	if description.is_empty():
		hide()
		set_process(false)
		return
	var enter: bool = not visible or text != description or owner != _owner
	_owner = owner
	if text != description:
		text = description
		reset_size()
	var at := Vector2(bounds.get_center().x - size.x * 0.5, bounds.end.y + 2)
	if at.y + size.y > available.y - 8:
		at.y = bounds.position.y - size.y - 2
	var margin := Vector2(8, 8)
	position = at.clamp(margin, (available - size - margin).max(margin)).round()
	pivot_offset = size / 2.0
	if enter:
		_age = 0.0
		_ticks = Motion.ticks(float(_settings.value("menu_animation_speed", 50)) if _settings != null else 50.0)
		_apply_entrance(0)
		set_process(true)
	show()


func _process(delta: float) -> void:
	if not visible:
		set_process(false)
		return
	_age = minf(float(_ticks), _age + minf(delta, 1.0 / 30.0) * 60.0)
	_apply_entrance(floori(_age))
	if _age >= _ticks:
		set_process(false)


## CHelpChip brightens and shrinks about its center on native, discrete ticks.
func _apply_entrance(age: int) -> void:
	var progress := Motion.travel(age, _ticks)
	modulate.a = floori(256.0 * progress) / 256.0
	scale = Vector2.ONE * ((288 - floori(32.0 * progress)) / 256.0)


## Shows `description` over `control` while the pointer is on it, as CONFIG's buttons do, when tooltips are on.
## The chip sits among the control's siblings, in the coordinates of its parent.
static func row_key(row: int) -> String:
	return "aquarium.native.config.help.%d" % row

func attach(control: Control, description: String, settings: Settings, key := "") -> void:
	control.mouse_entered.connect(func() -> void:
		if enabled(settings):
			present(description, control.get_global_rect(), (get_parent() as Control).size, control.get_instance_id(), key))
	control.mouse_exited.connect(func() -> void: present("", Rect2(), Vector2.ZERO))
