extends SceneTree
## Movie objects drawn by the story's visuals: NMV composition against the reader's own frame
## (FID-3 geometry: position, x2 scale, flip, alpha), the cost of a frame and what is held in
## memory, and a video object through the bundled VLC. Needs a window and the installed game:
## gamescope --backend headless -W 1920 -H 1080 -- godot --display-driver x11 --path aquarium-godot --script res://tests/movie_view.gd

const Visuals := preload("res://story/story_visuals.gd")
const NmvReader := preload("res://presentation/nmv_reader.gd")
const MovieFrames := preload("res://presentation/movie_frames.gd")

var _failed := 0
var _canvas: Control
var _visuals := Visuals.new()
var _picture := {}


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _initialize() -> void:
	var game := ProjectSettings.globalize_path("user://game")
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.add_child(_canvas)
	_canvas.draw.connect(func() -> void: _visuals.draw_picture(_canvas, _picture, Rect2(Vector2.ZERO, Vector2(1920, 1080))))
	_check(_visuals.setup(game), "visuals set up")
	_run.call_deferred(game, viewport)


func _layer(name: String, media: String, w: int, h: int, scale: int, frames: int, age: float, x := 0.0, y := 0.0) -> Dictionary:
	return {"kind": "movie", "x": x, "y": y, "scale_x": 1.0, "scale_y": 1.0, "angle": 0.0, "alpha": 1.0, "name": name,
		"media": media, "frames": frames, "w": w, "h": h, "scale": scale, "age": age}


func _grab(viewport: Viewport) -> Image:
	_canvas.queue_redraw()
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _run(game: String, viewport: SubViewport) -> void:
	# NMV: each sampled instant must show the frame the reader says is due, upright, doubled, in place.
	var reader := NmvReader.new()
	reader.open(game.path_join("movie/move_1a.nmv"))
	var worst_mean := 0.0
	var worst_far := 0.0
	for age in [0.0, 12.0, 30.0, 55.0, 81.0]:
		_picture = {"background": null, "layers": {10: _layer("move_1a.nmv", "nmv", 960, 540, 200, 82, age)}, "stands": {},
			"fade": 0.0, "offsets": {}}
		var shot := await _grab(viewport)
		var wanted := reader.frame_image_top_down(reader.frame_at(age * 1000.0 / 60.0))
		wanted.resize(1920, 1080, Image.INTERPOLATE_BILINEAR)
		var sum := 0.0
		var far := 0
		for y in range(0, 1080, 5):
			for x in range(0, 1920, 5):
				var a := wanted.get_pixel(x, y)
				var alpha := a.a
				var b := shot.get_pixel(x, y)
				var d := maxf(absf(a.r * alpha - b.r), maxf(absf(a.g * alpha - b.g), absf(a.b * alpha - b.b))) * 255.0
				sum += d
				if d > 32.0:
					far += 1
		var mean := sum / (384.0 * 216.0)
		worst_mean = maxf(worst_mean, mean)
		worst_far = maxf(worst_far, far / (384.0 * 216.0))
	print("MOVIEVIEW nmv worst mean diff %.2f/255, share over 32: %.4f" % [worst_mean, worst_far])
	_check(worst_mean <= 4.0 and worst_far <= 0.01, "NMV composition within FID-3 (%.2f, %.4f)" % [worst_mean, worst_far])

	# A file that cannot be opened is tried once, not on every frame; a view nobody draws is closed.
	var lost := MovieFrames.new()
	lost.setup(game)
	var gone := _layer("no_such_file.nmv", "nmv", 960, 540, 200, 40, 0.0)
	for _i in 100:
		lost.texture(_canvas, gone)
	_check(lost.open_count() == 0 and lost.texture(_canvas, gone) == null, "a missing file stays closed")
	var kept := MovieFrames.new()
	kept.setup(game)
	var live := _layer("move_1a.nmv", "nmv", 960, 540, 200, 82, 10.0)
	_check(kept.texture(_canvas, live) != null and kept.open_count() == 1, "a view opens on first use")
	kept.prune()
	_check(kept.open_count() == 1, "a view drawn this frame stays")
	for _i in MovieFrames.KEEP_FRAMES + 3:
		await process_frame
	kept.prune()
	_check(kept.open_count() == 0 and kept.memory_bytes() == 0, "a view nobody draws is closed")

	# Memory held and per-frame cost while playing a 1080p file.
	var frames := MovieFrames.new()
	frames.setup(game)
	var layer := _layer("sdcg01a_movie.nmv", "nmv", 1920, 1080, 100, 80, 0.0)
	var ms := PackedFloat64Array()
	for i in 30:
		layer.age = float(i * 2)
		var t := Time.get_ticks_usec()
		frames.texture(_canvas, layer)
		ms.append((Time.get_ticks_usec() - t) / 1000.0)
	ms.sort()
	print("MOVIEVIEW 1080p texture(): p50 %.2f p95 %.2f max %.2f ms, held %d MB" % [ms[15], ms[28], ms[29], frames.memory_bytes() / 1048576])
	_check(frames.memory_bytes() <= 40 * 1048576, "1080p holds at most 40 MB")
	frames.close()
	# 50 openings and closings of a 1080p file must not leave anything behind (PERF-3).
	var before := OS.get_static_memory_usage()
	for _i in 50:
		layer.age = 0.0
		frames.texture(_canvas, layer)
		layer.age = 40.0
		frames.texture(_canvas, layer)
		frames.close()
	var grown := (OS.get_static_memory_usage() - before) / 1048576.0
	print("MOVIEVIEW 50 open/close cycles: static memory grew %.1f MB" % grown)
	_check(grown <= 2.0, "no memory left behind after 50 cycles (%.1f MB)" % grown)
	_check(frames.open_count() == 0, "close releases every view")

	# Video: a hidden VLC player gives a picture the model's clock can draw.
	if ClassDB.class_exists("VLCMediaPlayer"):
		var info := load("res://installation/movie_info.gd")
		_check(info.asf_video_size(game.path_join("movie/attack01.wmv")) == Vector2i(1920, 1080), "video size from the header")
		_check(info.asf_video_size(game.path_join("movie/cg03movie.wmv")) == Vector2i(544, 804), "portrait video size")
		_picture = {"background": null, "layers": {10: _layer("attack01.wmv", "video", 1920, 1080, 100, 40, 10.0)}, "stands": {},
			"fade": 0.0, "offsets": {}}
		var lit := 0.0
		for _i in 40:
			var shot := await _grab(viewport)
			for y in range(0, 1080, 40):
				for x in range(0, 1920, 40):
					lit += shot.get_pixel(x, y).get_luminance()
			if lit > 0.0:
				break
		_check(lit > 0.0, "the video object shows something")
		await _check_video_slots(viewport)
	print("movie_view: ", "OK" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed > 0 else 0)


func _check_video_slots(viewport: SubViewport) -> void:
	var canvas := Control.new()
	viewport.add_child(canvas)
	var visuals := Visuals.new()
	_check(visuals.setup(ProjectSettings.globalize_path("user://game")), "video slot visuals set up")
	var picture := {"background": null, "layers": {}, "stands": {}, "fade": 0.0}
	canvas.draw.connect(func() -> void: visuals.draw_picture(canvas, picture, Rect2(0, 0, 1920, 1080)))
	# aqu_01_08 uses this clip in slots 11 and 16. A new slot must start from its own age.
	var clip := _layer("sdcg01b_movie2.wmv", "video", 1498, 842, 100, 329, 120.0, 211.0, 59.0)
	picture.layers[11] = clip
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	await process_frame
	if canvas.get_child_count() != 1:
		_check(false, "the first slot has its own player")
		canvas.queue_free()
		return
	var first := canvas.get_child(0)
	var second_clip := clip.duplicate()
	second_clip.age = 0.0
	picture.layers[16] = second_clip
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	await process_frame
	_check(canvas.get_child_count() == 2 and canvas.get_child(0) == first, "two slots have separate players for the same video")
	clip.age = 0.0
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	await process_frame
	_check(not is_instance_valid(first) and canvas.get_child_count() == 2, "restarting a slot replaces only its own player")
	var restarted := canvas.get_child(1)
	clip.age = 1.0
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	await process_frame
	_check(is_instance_valid(restarted) and canvas.get_child_count() == 2, "an advancing clip keeps its player")
	picture.layers.clear()
	canvas.queue_redraw()
	await RenderingServer.frame_post_draw
	await process_frame
	_check(canvas.get_child_count() == 0, "removing a clip stops its player even if the next picture is static")
	canvas.queue_free()
	await process_frame
