extends RefCounted
## Drives a screen the way the player does: events go through the live viewport (`push_input`, as the other UI checks do) (so the control's size, its
## mouse_filter and the focus decide whether they arrive), then frames pass, and the checks read what is drawn.
## Needs a display (gamescope in the checks) because it reads the viewport's picture.

var tree: SceneTree


func _init(scene_tree: SceneTree) -> void:
	tree = scene_tree


func frames(count: int) -> void:
	for _i in count:
		await tree.process_frame


func seconds(duration: float) -> void:
	await tree.create_timer(duration).timeout


func move(position: Vector2) -> void:
	tree.root.warp_mouse(position)
	var event := InputEventMouseMotion.new()
	event.position = position
	event.global_position = position
	tree.root.push_input(event, true)
	await frames(2)


func press(position: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	await move(position)
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
		event.position = position
		event.global_position = position
		tree.root.push_input(event, true)
		await frames(1)
	await frames(2)


## Holds `button` at `from`, moves to `to` and lets go: a drag or a mouse gesture.
func drag(from: Vector2, to: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	await move(from)
	var down := InputEventMouseButton.new()
	down.button_index = button
	down.pressed = true
	down.position = from
	down.global_position = from
	tree.root.push_input(down, true)
	await frames(1)
	tree.root.warp_mouse(to)
	var motion := InputEventMouseMotion.new()
	motion.position = to
	motion.global_position = to
	motion.relative = to - from
	motion.button_mask = 1 << (button - 1)
	tree.root.push_input(motion, true)
	await frames(1)
	var up := down.duplicate() as InputEventMouseButton
	up.pressed = false
	up.position = to
	up.global_position = to
	tree.root.push_input(up, true)
	await frames(3)


func wheel(position: Vector2, up: bool) -> void:
	await press(position, MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN)


func key(keycode: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.pressed = pressed
		tree.root.push_input(event, true)
		await frames(1)
	await frames(2)


## One half of a key stroke, for what lasts while a key is held.
func key_event(keycode: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = pressed
	tree.root.push_input(event, true)
	await frames(2)


func joy(button: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = pressed
		tree.root.push_input(event, true)
		await frames(1)
	await frames(2)


## What is drawn in `rect` (viewport pixels, 1920x1080 space), as a hash: equal pictures give equal hashes.
func look(rect: Rect2) -> int:
	var image := tree.root.get_texture().get_image()
	var scale := Vector2(image.get_size()) / Vector2(1920, 1080)
	var part := image.get_region(Rect2i(Vector2i(rect.position * scale), Vector2i(rect.size * scale)))
	return hash(part.get_data())


## The distinct pictures `rect` shows over `duration` seconds: a pulse gives several, a still picture one.
func distinct_looks(rect: Rect2, duration: float) -> int:
	var seen := {}
	var end := Time.get_ticks_msec() + int(duration * 1000.0)
	while Time.get_ticks_msec() < end:
		seen[look(rect)] = true
		await frames(3)
	return seen.size()


## Every control under `node` that should take the mouse has an area; one with none can never be clicked.
static func unsized(node: Node) -> Array[String]:
	var bad: Array[String] = []
	if node is Control and node.mouse_filter != Control.MOUSE_FILTER_IGNORE and node.visible \
			and (node.size.x <= 0.0 or node.size.y <= 0.0):
		bad.append(str(node.get_path()))
	for child in node.get_children():
		bad.append_array(unsized(child))
	return bad
