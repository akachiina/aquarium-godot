extends Control
## Native CG viewer panel: button.dat rows 130–134 and SlideshowBar.spm.

signal close_requested
signal step_requested(direction: int)

const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Panels := preload("res://story/story_panels.gd")
const Tabs := preload("res://presentation/pc_tab_group.gd")
const SliderControl := preload("res://config/config_slider.gd")
const AtlasButton := preload("res://presentation/atlas_button.gd")
const Motion := preload("res://presentation/bar_motion.gd")
const UiSounds := preload("res://presentation/ui_sounds.gd")
const PcHelp := preload("res://presentation/pc_help.gd")
const Settings := preload("res://config/settings.gd")
const STRIP := Rect2(1245, 1042, 675, 38)
const HIDDEN_Y := 1080.0
const LOCK_ROW := 130
const SLIDER_ROW := 134

var _atlas := Pages.new()
var _buttons: Array[AtlasButton] = []
var _slider := SliderControl.new()
var _amount := 0.0
var _settings: Settings


func setup(root: String, language: String, rows: Array, help: PcHelp, settings: Settings, ui: UiSounds) -> bool:
	_settings = settings
	if rows.size() <= SLIDER_ROW or not _atlas.open(root.path_join("system/slideshowbar.spm")):
		return false
	for name: String in _atlas.image_names():
		var texture := Assets.ui_image("system/" + name)
		if texture == null:
			return false
		_atlas.set_texture(name, texture)
	var slider_art := Panels.load_atlas(root, "slider", language)
	if slider_art == null:
		return false
	var actions: Array[Callable] = [_toggle_lock, close_requested.emit, step_requested.emit.bind(-1), step_requested.emit.bind(1)]
	for index in actions.size():
		var row: Array = rows[LOCK_ROW + index]
		var button := Tabs.create_button(_atlas, row, Vector2.ZERO, LOCK_ROW + index)
		if button == null:
			return false
		button.focus_mode = Control.FOCUS_NONE
		button.mouse_filter = Control.MOUSE_FILTER_PASS
		button.mouse_entered.connect(ui.cue.bind("cursor"))
		button.pressed.connect(ui.cue.bind("select"))
		button.pressed.connect(actions[index])
		help.attach(button, str(row[6]), settings, PcHelp.row_key(LOCK_ROW + index))
		_buttons.append(button)
		add_child(button)
	var row: Array = rows[SLIDER_ROW]
	_slider.setup(slider_art, Vector2(row[0], row[1]), int(row[2]))
	_slider.max_value = 32
	_slider.value = clampi(int(settings.value("cg_slideshow_speed")), 0, 32)
	_slider.drag_ended.connect(func(changed: bool) -> void:
		if changed:
			_settings.set_value("cg_slideshow_speed", speed()))
	_slider.focus_mode = Control.FOCUS_NONE
	help.attach(_slider, str(row[6]), settings, PcHelp.row_key(SLIDER_ROW))
	add_child(_slider)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	reset()
	return true


func reset() -> void:
	_amount = 0.0
	position = Vector2(STRIP.position.x, HIDDEN_Y)
	hide()
	if not _buttons.is_empty():
		_buttons[0].active = _settings.cg_slideshow_pinned


func move_panel(pointer: Vector2, frames: float, animation_speed: float) -> void:
	var ticks := Motion.ticks(animation_speed)
	var target := 1.0 if _settings.cg_slideshow_pinned or STRIP.has_point(pointer) or _slider.is_dragging() else 0.0
	_amount = move_toward(_amount, target, frames / ticks)
	position.y = HIDDEN_Y - STRIP.size.y * Motion.travel(floorf(_amount * ticks + 0.0001), ticks)
	visible = _amount > 0.0


func interacting(pointer: Vector2) -> bool:
	if not visible:
		return false
	if _slider.is_dragging() or Rect2(position + _slider.position, _slider.size).has_point(pointer):
		return true
	return _buttons.any(func(button: AtlasButton) -> bool:
		return button.button_pressed or Rect2(position + button.position, button.size).has_point(pointer))


func on_slider(point: Vector2) -> bool:
	return _slider.is_visible_in_tree() and _slider.get_global_rect().has_point(point)


func speed() -> int:
	return int(_slider.value)


func _toggle_lock() -> void:
	_settings.cg_slideshow_pinned = not _settings.cg_slideshow_pinned
	_buttons[0].active = _settings.cg_slideshow_pinned


func _draw() -> void:
	_atlas.draw_page(self, 0, Vector2.ZERO, 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_slider) and _slider.get_parent() == null:
		_slider.free()
