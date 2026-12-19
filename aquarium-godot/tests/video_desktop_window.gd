extends SceneTree
## Real desktop window manager smoke; not needed by headless or injected lifecycle tests.
const Movie := preload("res://presentation/movie.gd")
var _samples := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if DisplayServer.get_name() == "headless":
		quit(2)
		return
	root.gui_embed_subwindows = false
	var movie := Movie.new()
	movie.muted = true
	movie.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not movie.prepare(ProjectSettings.globalize_path("user://game/movie/op_title.wmv")):
		movie.free()
		quit(2)
		return
	root.add_child(movie)
	var original := await _moving_samples()
	if not original:
		quit(1)
		return
	var other := Window.new()
	other.title = "AQUARIUM focus test control"
	other.size = Vector2i(220, 160)
	other.position = Vector2i(25, 25)
	root.add_child(other)
	other.show()
	other.grab_focus()
	await create_timer(0.5).timeout
	var actual_focus_change := not root.has_focus() and other.has_focus()
	print("desktop native focus changed=", actual_focus_change)
	other.queue_free()
	await process_frame
	root.grab_focus()
	await create_timer(0.4).timeout
	var focus_return := await _moving_samples()
	root.mode = Window.MODE_MINIMIZED
	await create_timer(1.0).timeout
	var did_minimize := root.mode == Window.MODE_MINIMIZED
	root.mode = Window.MODE_WINDOWED
	root.grab_focus()
	await create_timer(0.6).timeout
	var restore := await _moving_samples()
	print("desktop mode minimized=", did_minimize, " reacquired moving pixels=", restore,
		" focus return moving pixels=", focus_return, " successful pixel checks=", _samples)
	movie.queue_free()
	await process_frame
	quit(0 if actual_focus_change and did_minimize and focus_return and restore else 2)

func _pixels() -> PackedInt32Array:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var out := PackedInt32Array()
	for y in range(2, 7):
		for x in range(2, 8):
			out.append(image.get_pixel(image.get_width() * x / 10, image.get_height() * y / 10).to_rgba32())
	return out

func _moving_samples() -> bool:
	await create_timer(0.55).timeout
	var previous := await _pixels()
	for i in 7:
		await create_timer(0.15).timeout
		var now := await _pixels()
		var changed := 0
		for j in now.size():
			if now[j] != previous[j] and now[j] != Color.BLACK.to_rgba32():
				changed += 1
		if changed >= 5:
			_samples += 1
			return true
	return false
