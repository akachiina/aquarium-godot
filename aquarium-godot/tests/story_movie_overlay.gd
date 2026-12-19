extends SceneTree
## JP/EN scripted overlay, held frames and outgoing composition. Needs the installed, owned movies
## and a renderer. Only numeric comparisons are logged; no stills or script text are exported.
const Library := preload("res://story/story_library.gd")
const Stage := preload("res://story/story_stage.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Movie := preload("res://presentation/movie.gd")
const SIZE := Vector2i(480, 270)
const PROBE := Vector2i(104, 103)
# Independent full-stream decode: these regions of the animation stay within a narrow color range.
const POINTS := [Vector2i(14, 16), Vector2i(88, 30), Vector2i(30, 160), Vector2i(73, 197), PROBE]
const EXPECTED := [Color8(82, 90, 105), Color8(215, 174, 124), Color8(119, 164, 173),
	Color8(238, 239, 245), Color8(201, 115, 211)]
var failures := 0
var vp := SubViewport.new()
var stage := Stage.new()
var visuals := Visuals.new()
var view := StageView.new()


func check(ok: bool, name: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", name)


func _initialize() -> void:
	run.call_deferred()


func frame() -> Image:
	view.refresh(SIZE)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	return vp.get_texture().get_image()


func latest() -> Image:
	for child in view._new.get_children():
		if child.get_script() == Movie and is_instance_valid(child._player):
			return child._player.call("get_frame")
	return null


func diff(a: Color, b: Color) -> float:
	return maxf(absf(a.r - b.r), maxf(absf(a.g - b.g), absf(a.b - b.b)))


func samples(im: Image) -> int:
	var errors := 0
	for i in POINTS.size():
		if diff(im.get_pixelv(POINTS[i]), EXPECTED[i]) > 0.085:
			errors += 1
	return errors


func reset_view() -> void:
	if view.get_parent() != null:
		view.queue_free()
		await process_frame
		view = StageView.new()
	view.setup(stage, visuals)
	vp.add_child(view)


func run() -> void:
	if DisplayServer.get_name() == "headless" or not ClassDB.class_exists("VLCMediaPlayer"):
		printerr("Requires VLC and a real renderer.")
		quit(1)
		return
	var lang := "en" if "--en" in OS.get_cmdline_user_args() else "jp"
	var loaded := Library.read(lang, "aqu_01_03")
	if not loaded.ok or not visuals.setup("user://game"):
		printerr("Requires installed game.")
		quit(1)
		return
	vp.size = SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	await reset_view()
	var nodes := {}
	for node: Dictionary in loaded.nodes:
		if node.has("id"):
			nodes[node.id] = node
	for i in range(58, 62):
		var node: Dictionary = nodes["aqu_01_03:%04d" % i]
		stage.play(node.cues)
		stage.complete()
		stage.play(node.after)
		stage.complete()
	var before := await frame()
	check(not stage.picture().layers.has(10) and stage.picture().background != null and before != null, "before 0062")
	stage.play(nodes["aqu_01_03:0062"].cues if lang == "en" else nodes["aqu_01_03:0062"].after)
	stage.advance(12)
	var layer: Dictionary = stage.picture().layers.get(10, {})
	check(layer.get("name") == "cg03movie.wmv" and layer.w == 544 and layer.h == 804
		and layer.x == 0 and layer.y == 0 and layer.alpha == 0, "real scene movie geometry and transparent entrance")
	if layer.is_empty():
		quit(1)
		return
	var under := await frame()
	stage.advance(15)
	var deadline := Time.get_ticks_msec() + 4500
	var half := await frame()
	while Time.get_ticks_msec() < deadline and diff(half.get_pixelv(PROBE),under.get_pixelv(PROBE)) < 0.15:
		half = await frame()
	check(is_equal_approx(stage.picture().layers[10].alpha, 0.5), "15/30 entrance ticks")
	stage.advance(15)
	var full := await frame()
	check(samples(full) == 0, "authored geometry and motion: %d/5 incorrect regions" % samples(full))
	check(diff(under.get_pixelv(PROBE).lerp(full.get_pixelv(PROBE), 0.5), half.get_pixelv(PROBE)) < 0.085,
		"intermediate entrance composites the movie over the CG")
	# Wait until the actual decoder has naturally reached the end, not just the model.
	deadline = Time.get_ticks_msec() + 12000
	var ended := false
	while Time.get_ticks_msec() < deadline and not ended:
		await process_frame
		for child in view._new.get_children():
			if child.get_script() == Movie and is_instance_valid(child._player):
				ended = int(child._player.call("get_state")) == ClassDB.class_get_integer_constant("VLCMediaPlayer", "STATE_STOPPED")
	check(ended, "uninterrupted decode naturally ended")
	stage.advance(304)
	stage.play(nodes["aqu_01_03:0063"].cues)
	var state := stage.state()
	var outgoing := await frame()
	var reference: Image = latest()
	check(samples(outgoing) == 0 and reference != null, "before exit: actual final frame")
	stage.play(nodes["aqu_01_03:0064"].cues)
	var phases := []
	for ticks in [0, 7, 8, 8]:
		if ticks:
			stage.advance(ticks)
		phases.append(await frame())
	stage.advance(7)
	var destination := await frame()
	var mismatch := 0
	var total := 0
	for i in phases.size():
		var alpha: float = [0., 7./30., 15./30., 23./30.][i]
		for y in range(4, 198, 5):
			for x in range(3, 135, 5):
				total += 1
				var expected := outgoing.get_pixel(x,y).lerp(destination.get_pixel(x,y),alpha)
				if diff(phases[i].get_pixel(x,y),expected) > 0.055:
					mismatch += 1
	check(mismatch <= int(total * 0.015), "exit intermediate composition %d/%d disagree" % [mismatch,total])
	check(not stage.picture().layers.has(10), "exit removes only the outgoing object")
	# LOAD/instant skip can first materialize an already completed object in a fresh canvas.
	stage.restore(state)
	await reset_view()
	deadline = Time.get_ticks_msec() + 5000
	var restored := await frame()
	while Time.get_ticks_msec() < deadline and samples(restored) > 0:
		restored = await frame()
	var cold: Image = latest()
	var equal := cold != null and reference != null and cold.get_size() == reference.get_size() and cold.get_data() == reference.get_data()
	check(samples(restored) == 0 and equal, "cold restore matches the natural last decoder frame byte for byte")
	print("OVERLAY ",lang," exit=",mismatch,"/",total," sampled regions (hold/restore)=",samples(outgoing),"/",samples(restored),
		" equal_last_frame=",equal)
	vp.queue_free()
	await process_frame
	visuals.let_go()
	Visuals.release()
	print("story_movie_overlay: ", "OK" if not failures else "%d FAILED" % failures)
	quit(1 if failures else 0)
