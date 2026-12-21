extends SceneTree
## Timed changes need the transient blend, not just the two settled pages.
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const View := preload("res://story/story_stand_view.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Lookahead := preload("res://story/story_lookahead.gd")
const Glyphs := preload("res://story/narration_glyphs.gd")
const SIZE := Vector2i(1024, 1536)
const PLACE := 0
const MIX := "mix:fixture.spm#0>fixture.spm#1"
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var cache := Visuals.cache()
	var visuals := Visuals.new()
	var stage := Stage.new()
	stage.play([{"c": "stand", "place": PLACE, "file": "fixture.spm", "page": 0, "row": 0,
		"character": 1, "from": 0, "frames": 0, "ease": 0, "wait": false}])
	var before := stage.state()
	var change := {"c": "expression", "at": 50, "file": "fixture.spm", "page": 1,
		"row": 1, "character": 1}
	var pictures := Runner.pictures_of(before, [change])
	var planned := pictures.filter(func(p: Dictionary) -> bool: return p.get("expression_assets", false))
	check(planned.size() == 1, "The delayed cue's intermediate state is collected")
	if planned.size() != 1:
		quit(1)
		return
	var current: Dictionary = planned[0].stands[PLACE]
	check(current.page == 1 and current.previous.page == 0 and current.mix == 0.0, "Both pages compose the planned blend")
	var placement := [{"at": Vector2i.ZERO}]
	visuals._root = "fixture"
	visuals._stand_view._root = "fixture"
	visuals._stand_view._places = placement
	visuals._stand_view._pixels = cache.working_images
	var old_paint := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	var new_paint := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	old_paint.fill(Color.HOT_PINK)
	new_paint.fill(Color.SKY_BLUE)
	DirAccess.make_dir_recursive_absolute("user://expression-fixture")
	for i in 2:
		var path := "user://expression-fixture/%d.png" % i
		var key := "fixture.spm#%d" % i
		var bounds := Rect2i(Vector2i.ZERO, SIZE)
		var image: Image = old_paint if i == 0 else new_paint
		check(image.save_png(path) == OK, "Write synthetic pixels")
		visuals._stand_view._pages[key] = {"key": key, "source_key": key, "bounds": bounds,
			"chips": [{"path": path, "source": bounds, "target": bounds}]}
	var pending := {}
	for need: Array in visuals.needs(planned[0]):
		pending[need[0]] = need[1]
	check(pending.has(MIX), "Planner names the exact compositor texture")
	# Give the old path both settled pages: the first draw still makes
	# the blend atlas synchronously, even when both pages are resident.
	for key: String in pending:
		if key != MIX:
			cache.load_now(key, pending[key])
	var cold_at := Time.get_ticks_usec()
	var cold := cache.load_now(MIX, pending[MIX])
	var cold_usec := Time.get_ticks_usec() - cold_at
	check(cold != null, "Cold draw builds the blend")
	cold = null
	Visuals.release()
	cache = Visuals.cache()
	visuals._stand_view._pixels = cache.working_images
	var prep := Lookahead.new(visuals, null, Glyphs.new(FontFile.new(), 24), Callable())
	prep.prepare_turn(pictures, "", Color.WHITE)
	var until := Time.get_ticks_msec() + 6000
	while not prep.turn_ready() and Time.get_ticks_msec() < until:
		prep.work()
		await process_frame
	check(prep.turn_ready() and cache.has(MIX), "Warm turn waits for the transient texture")
	prep.finish_turn()
	check(cache._pinned.has(MIX), "The mix stays pinned after presentation until the timed cue uses it")
	stage.play([change])
	stage.advance(30.0)
	check(stage.picture().stands[PLACE].has("previous"), "Original cue timing and blend are unchanged")
	var frame_misses := cache.misses
	var warm_at := Time.get_ticks_usec()
	var ready := cache.load_now(MIX, pending[MIX])
	var warm_usec := Time.get_ticks_usec() - warm_at
	check(ready != null and cache.misses == frame_misses, "The expression's draw performs no synchronous atlas construction")
	print("Timed expression (%dx%d): cold %d us, prepared %d us; %d failures" %
		[SIZE.x, SIZE.y, cold_usec, warm_usec, failures])
	Visuals.release()
	quit(int(failures != 0))


func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", detail)
