extends SceneTree
## An input provenance regression with no original assets, natural mode transitions and cursor drawing.
const Modality := preload("res://presentation/pointer_modality.gd")
class CursorHarness extends "res://app/main.gd":
	func _ready() -> void:
		set_process(false)
		_settings = Settings.new("user://pointer-modality-test.cfg")
		_diagnostics.free()
		_preparation.free()
		get_window().window_input.connect(_observe_pointer)

	func _exit_tree() -> void:
		pass

const Settings := preload("res://config/settings.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var route := Modality.new()
	check(not route.touch and Modality.new(true).touch, "Desktop and mobile choose a suitable initial route")
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	check(route.observe(touch) and route.touch, "Finger contact changes pointer modality")
	var fake := InputEventMouseMotion.new()
	fake.relative = Vector2(100, 100)
	fake.device = InputEvent.DEVICE_ID_EMULATION
	check(not route.observe(fake) and route.touch, "Touch-to-mouse translation cannot restore a cursor")
	var jitter := InputEventMouseMotion.new()
	check(not route.observe(jitter) and route.touch, "A zero-motion event cannot restore a cursor")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_ENTER
	var joy := InputEventJoypadButton.new()
	joy.button_index = JOY_BUTTON_A
	joy.pressed = true
	check(not route.observe(key) and not route.observe(joy) and route.touch, "Focus navigation never places a mouse cursor")
	var mouse := InputEventMouseMotion.new()
	mouse.relative = Vector2(2, 1)
	check(route.observe(mouse) and not route.touch, "Physical mouse motion restores the mouse")
	var canceled := InputEventScreenTouch.new()
	canceled.canceled = true
	check(not route.observe(canceled) and not route.touch, "An aborted system touch is not mouse replacement")
	check(route.observe(InputEventScreenDrag.new()) and route.touch, "A drag remains a touch even if its press was routed elsewhere")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	check(not route.observe(click) and route.touch, "A stale mouse release cannot restore the cursor")
	click.pressed = true
	check(route.observe(click) and not route.touch, "A real click also restores the mouse")

	# Test Main's production drawing path without opening the game or reading its assets.
	var main := CursorHarness.new()
	var cursor := TextureRect.new()
	cursor.name = "GameCursor"
	cursor.texture = GradientTexture2D.new()
	main.add_child(cursor)
	main.size = Vector2(300, 300)
	root.add_child(main)
	var embedded: Window
	var old_mode := Input.mouse_mode
	if DisplayServer.get_name() != "headless":
		root.gui_embed_subwindows = true
		embedded = Window.new()
		embedded.position = Vector2i(5, 5)
		embedded.size = Vector2i(200, 200)
		embedded.borderless = true
		root.add_child(embedded)
		await process_frame
	main._update_game_cursor(Vector2(15, 15), true, 1_000_000)
	check(cursor.visible, "Real mouse can draw its custom cursor")
	root.window_input.emit(touch)
	check(not cursor.visible, "Window notice hides the custom cursor before the next frame")
	if embedded != null:
		var mirror := embedded.get_node_or_null("AquariumPointerLayer") as CanvasLayer
		check(mirror != null and not mirror.visible, "Window notice hides the embedded modal mirror immediately")
		cursor.texture = null
		main._apply_mouse_mode(true)
		check(Input.mouse_mode == Input.MOUSE_MODE_HIDDEN, "Touch hides the OS pointer even without a custom cursor")
		root.window_input.emit(mouse)
		main._apply_mouse_mode(true)
		check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Physical mouse restores stock OS pointer when custom art is absent")
		cursor.texture = GradientTexture2D.new()
		root.window_input.emit(touch)
	main._update_game_cursor(Vector2(200, 200), true, 1_011_000)
	check(not cursor.visible, "Sampling a new cursor position cannot draw during touch")
	root.window_input.emit(fake)
	main._update_game_cursor(Vector2(12, 12), true, 1_022_000)
	check(not cursor.visible, "Emulated position changes cannot redraw cursor")
	root.window_input.emit(mouse)
	main._update_game_cursor(Vector2(22, 22), true, 1_033_000)
	check(cursor.visible and cursor.position == Vector2(22, 22), "Physical mouse draws at the new location")
	if embedded != null:
		embedded.free()
		Input.mouse_mode = old_mode
	main.free()
	print("Pointer modality: %d failures" % failures)
	quit(int(failures != 0))


func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
