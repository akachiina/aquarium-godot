extends SceneTree
## Requires installed JP+EN assets and a disposable user profile; X11 additionally checks rendered pixels.
const Reader := preload("res://presentation/nmv_reader.gd")
const Frames := preload("res://presentation/movie_frames.gd")
const Library := preload("res://story/story_library.gd")
const Stage := preload("res://story/story_stage.gd")
const Visuals := preload("res://story/story_visuals.gd")
const HASHES := ["50a2fb257aaa4702d4617e442b6874843ecc4b641d4b6eea2216c9301145278c",
	"dd2f4c5645c996186a28336ac7c5b831db80105b96b6580948133b4490129c45"]
var _failed := 0
var _visuals := Visuals.new()
var _picture := {"background": null, "layers": {}}
var _canvas := Node2D.new()
var _vp := SubViewport.new()


func expect(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: ", message)
		_failed += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var dir := "user://game/movie"
	if not FileAccess.file_exists(dir + "/wait.nmv"):
		printerr("Requires original game files.")
		quit(1)
		return
	# In a clean profile a cancelled normalization must publish nothing partial.
	Reader.prepare_delta_movies(dir, func() -> bool: return true)
	Reader.prepare_delta_movies(dir, func() -> bool: return false)
	expect(_visuals.setup("user://game"), "visual table")
	var graphical := DisplayServer.get_name() != "headless"
	if graphical:
		_vp.size = Vector2i(480, 270)
		_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(_vp)
		_vp.add_child(_canvas)
		_canvas.draw.connect(func() -> void:
			_visuals.draw_picture(_canvas, _picture, Rect2(0, 0, 480, 270)))
	for en in 2:
		var lang: String = ["jp", "en"][en]
		var suffix := "_en" if en else ""
		var path := dir.path_join("wait%s.nmv" % suffix)
		var reader := Reader.new()
		expect(reader.open(path) and not reader.needs_unfilter(), lang + " uses the normalized copy")
		var raw := Reader.new()
		expect(raw.open(path, false) and raw.needs_unfilter(), lang + " original still delta-coded")
		expect(reader.frame_count() == 21 and reader.last_ms == 900, lang + " stock timing")
		var oracle := HashingContext.new()
		oracle.start(HashingContext.HASH_SHA256)
		for i in reader.frame_count():
			expect(reader.timestamp(i) == raw.timestamp(i), lang + " timestamp")
			oracle.update(reader.frame_image_top_down(i).get_data())
		expect(oracle.finish().hex_encode() == HASHES[en], lang + " RGBA sequence vs independent decoder")
		var card := Image.load_from_file("user://game/system/wait_a%s.png" % suffix)
		card.convert(Image.FORMAT_RGBA8)
		expect(reader.frame_image_top_down(20).get_data() == card.get_data(), lang + " matches every native card pixel")
		expect(raw.frame_image_top_down(20).get_data() == card.get_data(), lang + " uncached fallback matches too")
		var nodes: Array = Library.read(lang, "mar_01_01").nodes
		var stage := Stage.new()
		stage.play(nodes[8].cues)
		stage.finish_blocking()
		expect(stage.picture().layers[10].name == "sky01.wmv", lang + " ship movie before card")
		stage.play(nodes[9].cues)
		stage.advance(36)
		expect(stage.busy() and stage.input_locked and stage.picture().layers[11].name == path.get_file(), lang + " animated entrance")
		if graphical:
			_picture = stage.picture()
			_picture.layers.erase(10) # compare the movie over a known black background
			var expected := reader.frame_image_top_down(reader.frame_at(600.0))
			_canvas.queue_redraw()
			await process_frame
			await process_frame
			await RenderingServer.frame_post_draw
			var actual := _vp.get_texture().get_image()
			var missed := 0
			var opaque := 0
			for y in range(4, 265, 4):
				for x in range(4, 475, 4):
					var c := expected.get_pixel(4*x+2, 4*y+2)
					if c.a < 0.99:
						continue
					opaque += 1
					var got := actual.get_pixel(x,y)
					if maxf(absf(c.r-got.r),maxf(absf(c.g-got.g),absf(c.b-got.b))) > 0.13:
						missed += 1
			expect(opaque > 500 and missed < opaque * 0.03, "%s rendered entrance %d/%d" % [lang,missed,opaque])
		stage.advance(18)
		expect(not stage.busy() and not stage.input_locked and stage.picture().layers[12].page == en, lang + " card handoff")
		var sheet_keys := _visuals.needs(stage.picture()).map(func(it: Array) -> String: return str(it[0]))
		expect(sheet_keys.size() == 6 and sheet_keys.has("sheet:wait_a%s.png" % suffix), lang + " only six applicable atlases")
		stage.play(nodes[12].cues)
		stage.advance(45.0)
		expect(absf(float(stage.picture().layers[12].alpha)-0.5) < 0.02, lang + " card halfway through 90-tick fade")
		stage.finish_blocking()
		expect(not stage.picture().layers.has(12) and stage.picture().background.row == 689, lang + " card exits before Marine returns")
		var ending: Dictionary = Library.read(lang,"aqu_01_04").nodes.back()
		expect(ending.scene == "aqu_01_05" and ending.cues.any(func(c: Dictionary) -> bool:
			return c.c == "movie" and c.name == "op.mp4" and c.full and c.wait and c.volume == 30), lang + " authored opening")
		var following: Array = Library.read(lang,"aqu_01_05").nodes[0].cues
		expect(following.filter(func(c: Dictionary) -> bool: return c.c == "movie").map(
			func(c: Dictionary) -> String: return c.name) == ["chapter_01.mp4","view_aqua_a.nmv","view_aqua_b.nmv"],
			lang + " chapter and Aqua POV order")
	if not graphical:
		_canvas.free()
		_vp.free()
	_visuals.let_go()
	Visuals.release()
	print("story_marine_transition: ", "OK" if not _failed else "%d FAILED" % _failed)
	quit(1 if _failed else 0)
