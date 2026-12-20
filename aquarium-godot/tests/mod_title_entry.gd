extends SceneTree
## Focus and restore signals using the title scene, without proprietary game files.
const Scene := preload("res://title/title_screen.tscn")
const ModButton := preload("res://title/mod_title_button.gd")

class Fixture extends "res://title/title_screen.gd":
	func _ready() -> void:
		_settings = Settings.new()
		var image := Image.create_empty(1920, 1080, false, Image.FORMAT_RGBA8)
		image.fill_rect(Rect2i(1368, 19, 533, 261), Color.WHITE)
		_logo_image = ImageTexture.create_from_image(image)
		_logo_bounds = Rect2(image.get_used_rect())
		for i in _menu().size():
			var action: String = _menu()[i][0]
			var original := TitleButton.new()
			original.name = action.capitalize()
			original.action = action
			original._bounds = Rect2(1712, 472 - (114 if cleared else 0) + i * 114, 174, 92)
			original.size = original._bounds.size
			original.set_entry_tick(30)
			_connect_button(original)
		_enable_menu()

var restored := 0
var opened := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1920, 1080)
	var title = Scene.instantiate()
	title.set_script(Fixture)
	root.add_child(title)
	await process_frame
	if title.mods_available or title.has_node("Buttons/Mod"):
		_fail("vanilla title should not expose MOD")
		return
	if not _exercise_layout(title, false):
		return
	title.mods_requested.connect(func(): opened += 1)
	title._mod_button.pressed.emit()
	await create_timer(0.55).timeout
	if opened != 1:
		_fail("MOD must signal after the native-style menu exit fade")
		return
	title.cancel_start()
	title.show_mods_button = false
	title.title_mods_restored.connect(func(): restored += 1)
	if title.has_node("Buttons/Mod") or title._buttons_by_order.size() != 5:
		_fail("hidden button must leave the scene and focus cycle")
		return
	var point: Vector2 = title._logo.get_global_transform_with_canvas() * (title._logo.size / Vector2(1920, 1080) * Vector2(1525, 150))
	for i in 2:
		_tap(point, 0)
		_tap(point, InputEvent.DEVICE_ID_EMULATION)
	if restored != 0:
		_fail("two real taps plus touch-derived mouse events must not restore")
		return
	_tap(point, 0)
	if restored != 1:
		_fail("three real taps on the logo must restore")
		return
	var key := InputEventKey.new()
	key.ctrl_pressed = true
	key.physical_keycode = KEY_M
	key.pressed = true
	root.push_input(key, true)
	title.set_config_overlay(true)
	root.push_input(key, true)
	if restored != 2:
		_fail("Ctrl+M should work on title only, not through an overlay")
		return
	title.set_config_overlay(false)
	var back := InputEventJoypadButton.new()
	back.button_index = JOY_BUTTON_BACK
	back.pressed = true
	root.push_input(back, true)
	if restored != 3:
		_fail("controller Back should restore the hidden MOD entry")
		return
	var cleared_title = Scene.instantiate()
	cleared_title.set_script(Fixture)
	cleared_title.cleared = true
	root.add_child(cleared_title)
	if not _exercise_layout(cleared_title, true):
		return
	print("MOD title: 0 failures")
	quit()

func _exercise_layout(title: Control, cleared: bool) -> bool:
	var original := {}
	for button: BaseButton in title._buttons_by_order:
		original[button.action] = Rect2(button.position, button.size)
	title.mods_available = true
	title.show_mods_button = true
	var expected := ["START", "CONTINUE", "CONFIG", "BONUS", "MOD", "END"]
	if cleared:
		expected.insert(2, "EXTRA")
	var actual: Array = title._buttons_by_order.map(func(b: BaseButton) -> String: return b.action)
	if actual != expected:
		_fail("MOD must be between BONUS and END in visual and focus order")
		return false
	for i in range(1, actual.size()):
		var above: BaseButton = title._buttons_by_order[i - 1]
		var below: BaseButton = title._buttons_by_order[i]
		if above.position.y + above.size.y > below.position.y + 0.1 \
				or above.get_node_or_null(above.focus_neighbor_bottom) != below:
			_fail("Visible MOD column must have disjoint hit areas and native focus order")
			return false
	title.show_mods_button = false
	for button: BaseButton in title._buttons_by_order:
		if Rect2(button.position, button.size) != original[button.action]:
			_fail("Hidden MOD must restore the original rectangle of " + button.action)
			return false
	title.show_mods_button = true
	return true

func _tap(point: Vector2, id: int) -> void:
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = point
	touch.device = id
	root.push_input(touch, true)

func _fail(message: String) -> void:
	push_error(message)
	quit(1)
