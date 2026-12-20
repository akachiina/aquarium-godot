extends SceneTree
## Narrative-to-stage probes. Pass a local fixture root to exercise a real sprite.
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const OWNER := "org.aquarium.presentationprobe"

var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var game := args[0] if not args.is_empty() else _synthetic_sprite()
	_check(not _register("bad_value", [], [{"type":"zoom", "percent":"100"}]), "invalid trailing cue rejects registration")
	_check(not Campaigns.register(OWNER, "bad_type", "Bad", "entry", {"entry": [
		{"id": 0, "type":"title", "after_presentation": []}
	]}), "after_presentation is line-only")
	_check(_register("timeline", [{"type":"zoom", "percent":125}], [{"type":"zoom", "percent":150}]), "compile two phases")
	var runner := Runner.new("en")
	var first := runner.start(OWNER + "/timeline/entry")
	_check(first.kind == "line" and first.cues[0].zoom == 125 and first.line.after[0].zoom == 150,
		"runner separates pre-line and trailing presentation")
	_check(is_equal_approx(float(runner.picture().screen_zoom), 1.5), "runner canonical picture includes the trailing cue")
	var ahead := runner.upcoming(1)
	_check(not ahead.is_empty() and ahead[0].node.after[0].zoom == 175, "lookahead includes the next line's trailing cue")
	_check(runner.peek().line.after[0].zoom == 175 and is_equal_approx(float(runner.picture().screen_zoom), 1.5),
		"peek exposes the cue without changing committed stage")
	var first_save := runner.snapshot(true)
	_check(runner.advance().kind == "line" and runner.jump(0)
		and is_equal_approx(float(runner.picture().screen_zoom), 1.5), "backlog jump restores the first trailing state")
	_check(runner.restore(first_save) and is_equal_approx(float(runner.picture().screen_zoom), 1.5),
		"save replay reconstructs the trailing state")
	_animations()
	_movies()
	_variant()
	_sprite(game)
	if args.is_empty():
		for file in ["config/stand.dat", "config/standpos.dat", "stand/fixture.spm", "config", "stand", ""]:
			DirAccess.remove_absolute(game.path_join(file))
	print("Mod presentation: %d failures" % failures)
	quit(int(failures != 0))



func _animations() -> void:
	var game := "user://test-mod-spm-" + str(OS.get_process_id())
	var folder := game.path_join("system")
	DirAccess.make_dir_recursive_absolute(folder)
	var file := FileAccess.open(folder.path_join("test.spm"), FileAccess.WRITE)
	file.store_buffer("SPM VER-2.00".to_ascii_buffer())
	file.store_8(0)
	file.store_32(2)
	for page in 2:
		for value: int in [1, 1, 1, 0, 0, 1, 1, 0, 0, 0, 0]: # page header
			file.store_32(value)
		for value: int in [0, 0, 0, 1, 1, 1, 1, page, 0, page + 1, 1, 0, 0, 0]: # atlas chip
			file.store_32(value)
	file.store_32(1)
	file.store_buffer("atlas.png".to_ascii_buffer())
	file.store_8(0)
	file.store_32(1)
	file.store_32(1)
	file.store_buffer("anim".to_ascii_buffer())
	file.store_8(0)
	for value: int in [2, 0, 0, 3, 0, 5, 1]:
		file.store_32(value)
	file.close()
	var atlas := Image.create_empty(2, 1, false, Image.FORMAT_RGBA8)
	atlas.fill(Color.BLUE)
	atlas.set_pixel(1, 0, Color.RED)
	var api := preload("res://mods/mod_api.gd").new(OWNER, game)
	_check(api.animation_ids().is_empty(), "unavailable sheet excluded before scene starts")
	atlas.save_png(folder.path_join("atlas.png"))
	var key := "original:animation/test.spm#0"
	_check(api.animation_ids("test") == PackedStringArray([key]) and api.animation_ids("other").is_empty(),
		"discover a non-emotion SPM sequence by prefix")
	var animated := {"type":"animation", "asset":key, "layer":8, "x":120}
	var fixed := animated.merged({"layer":9, "cell":1, "screen":true}, true)
	_check(not _register("bad_cell", [fixed.merged({"cell":2}, true)], [], game), "reject invalid fixed cell")
	if _register("anim", [animated, fixed], [], game):
		var runner := Runner.new("en")
		var scene := runner.start(OWNER + "/anim/entry")
		var stage := Stage.new()
		stage.play(scene.cues)
		var first: Dictionary = stage.picture().layers[8]
		stage.advance(4)
		var second: Dictionary = stage.picture().layers[8]
		var still: Dictionary = stage.picture().layers[9]
		var sheets := preload("res://presentation/sprite_pages.gd").new()
		_check(sheets.open(folder.path_join(second.name)) and sheets.page_at(first.page, first.age) == 0
			and sheets.page_at(second.page, second.age) == 1 and still.screen and sheets.cell_page(still.page, still.cell) == 1,
			"animating and fixed SPM reuse stage clock, cell selector and screen space")
	else:
		_check(false, "register original animation")
	for leaf in ["test.spm", "atlas.png"]:
		DirAccess.remove_absolute(folder.path_join(leaf))
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(game)


## Build a decodable synthetic local movie, without distributing game data.
func _movies() -> void:
	var root_path := "user://test-mod-movie-" + str(OS.get_process_id())
	var folder := root_path.path_join("movie")
	DirAccess.make_dir_recursive_absolute(folder)
	var path := folder.path_join("test.nmv")
	var file := FileAccess.open(path, FileAccess.WRITE)
	var header := PackedByteArray()
	header.resize(37)
	for record: Array in [[0,"NMH-"], [9,"InfB"], [25,"GraF"]]:
		var bytes: PackedByteArray = record[1].to_ascii_buffer()
		for i in bytes.size():
			header[record[0] + i] = bytes[i]
	header[7] = 1
	header.encode_u16(15, 30)
	header.encode_u16(17, 100)
	header.encode_u32(21, 1000)
	header.encode_u32(29, 4)
	header.encode_u32(33, 1)
	file.store_buffer(header)
	file.store_8(4)
	var pixels := PackedByteArray()
	for i in 4:
		pixels.append_array(PackedByteArray([255, 0, 255, 255]))
	var payload := pixels.compress(FileAccess.COMPRESSION_ZSTD)
	file.store_32(payload.size())
	file.store_buffer(payload)
	file.store_buffer("GraS".to_ascii_buffer())
	file.store_32(1000)
	file.close()
	var api := preload("res://mods/mod_api.gd").new(OWNER, root_path)
	var key := "original:movie/test.nmv"
	_check(api.movie_ids() == PackedStringArray([key]), "catalog finds a playable local movie by ID")
	var cue := {"type":"original_movie", "asset":key, "layer":5, "x":20, "wait":true}
	var flash := {"type":"flash", "percent":80, "frames":10}
	_check(not _register("missing_movie", [cue.merged({"asset":"original:movie/missing.nmv"}, true)], [], root_path)
		and not _register("invented_duration", [cue.merged({"frames":10})], [], root_path),
		"invalid original movie and invented duration fail closed")
	if _register("movie", [flash, cue], [], root_path):
		var runner := Runner.new("en")
		var result := runner.start(OWNER + "/movie/entry")
		var stage := Stage.new()
		stage.play(result.cues)
		stage.advance(5)
		var picture := stage.picture()
		var layer: Dictionary = picture.layers[5]
		_check(stage.busy() and layer.media == "nmv" and layer.x == 20 and layer.frames == 60
			and layer.age == 5 and is_equal_approx(picture.flash, 0.4), "movie clock, wait and white flash execute on the stage")
		var reader := preload("res://presentation/nmv_reader.gd").new()
		if reader.open(path):
			var image := reader.frame_image(reader.frame_at(1000))
			_check(image != null and image.get_pixel(0, 0) == Color.MAGENTA, "local NMV contains the expected decoded final pixel")
			reader.close()
		else:
			_check(false, "decode synthetic movie")
		stage.complete()
		_check(not stage.busy() and runner.restore(runner.snapshot(true))
			and stage.picture().layers[5].age == 60, "skip settles local movie")
		var restored := Stage.new()
		restored.restore(runner.picture())
		_check(restored.picture().layers[5].age == 60, "restored stage holds the final movie frame")
	else:
		_check(false, "register a valid local movie")
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute(root_path)


func _variant() -> void:
	var id := OWNER + "/short_variant/aqu_01_01"
	var recipe := {"beat":"aqu_01_01:0001", "enter":"Enter", "continue":"Continue",
		"text":"Extra line", "after_presentation":[{"type":"zoom", "percent":175}]}
	if not Campaigns.register_variant(OWNER, "short_variant", "Variant", [recipe]):
		_check(false, "registered shorthand variant")
		return
	var stock := func(chapter: String):
		return {"ok":true, "name":chapter, "entry":0, "nodes":[
			{"id":"aqu_01_01:0001", "type":"line", "next":1}, {"type":"title"}]}
	var built := Campaigns.branch_scene(id, stock)
	_check(built.ok and built.nodes.back().after[0].zoom == 175,
		"shorthand variant exposes its inserted line's trailing cue")
	var old := Campaigns.save_requirement(id)
	Campaigns.remove_owner(OWNER)
	recipe.after_presentation[0].percent = 150
	_check(Campaigns.register_variant(OWNER, "short_variant", "Variant", [recipe])
		and Campaigns.save_requirement(id) != old, "changing a shorthand variant trailing cue invalidates its save revision")

func _sprite(game: String) -> void:
	var before := [{"type":"sprite", "asset":"original:sprite/AQUA_0101EG", "place":107}]
	var after := [
		{"type":"move_sprite", "place":107, "x":120, "frames":12},
		{"type":"move_sprite", "place":107, "x":240, "frames":12, "queued":true},
		{"type":"scale_sprite", "place":107, "x":150, "y":125, "frames":12},
		{"type":"wait_sprite", "place":107}
	]
	if not _register("sprite", before, after, game):
		_check(false, "catalog resolves the real Aqua fixture")
		return
	_check(not _register("bad_move", before, [{"type":"move_sprite", "place":107}], game), "move needs an axis")
	_check(not _register("bad_scale", before, [{"type":"scale_sprite", "place":107, "x":0, "y":125}], game), "reject zero scale")
	var runner := Runner.new("en")
	var first := runner.start(OWNER + "/sprite/entry")
	if first.kind != "line":
		_check(false, "started real sprite presentation")
		return
	var stage := Stage.new()
	stage.play(first.cues)
	_check(stage.picture().stands[107].x == 0, "first cue creates standing sprite")
	stage.play(first.line.after)
	stage.advance(6)
	var midway: Dictionary = stage.picture().stands[107]
	_check(midway.x > 0 and midway.x < 120 and midway.scale_x > 1.0 and midway.scale_x < 1.5 and stage.busy(),
		"move, scale, and wait affect intermediate rendered properties")
	stage.advance(12)
	var second_move: Dictionary = stage.picture().stands[107]
	_check(second_move.x > 120 and second_move.x < 240 and is_equal_approx(second_move.scale_x, 1.5),
		"queued second move starts after the first")
	stage.advance(7)
	var settled: Dictionary = stage.picture().stands[107]
	_check(not stage.busy() and settled.x == 240 and settled.y == 0
		and is_equal_approx(settled.scale_y, 1.25), "wait releases after queued motion and retains omitted axis")
	_check(runner.picture().stands[107].x == 240 and runner.restore(runner.snapshot(true))
		and runner.picture().stands[107].x == 240, "canonical save replay matches the animated sprite destination")



## StandTable only needs identity and place for this test. No graphics are
## opened; a real installed atlas can instead be selected as an argument.
func _synthetic_sprite() -> String:
	var game := "user://test-mod-cues-" + str(OS.get_process_id())
	for folder in ["config", "stand"]:
		DirAccess.make_dir_recursive_absolute(game.path_join(folder))
	_write_table(game.path_join("config/stand.dat"), [2, 1, 1, 2, 2, 1, 2],
		[[0, "AQUA_0101EG", "", 0, 0, "fixture.spm", 0]])
	var places := []
	for i in 108:
		places.append([960, 1080, 0])
	_write_table(game.path_join("config/standpos.dat"), [2, 2, 2], places)
	var file := FileAccess.open(game.path_join("stand/fixture.spm"), FileAccess.WRITE)
	file.close()
	return game


func _write_table(path: String, columns: Array, rows: Array) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_32(columns.size())
	for column: int in columns:
		file.store_32(column)
	for row: Array in rows:
		for field in row:
			if field is int:
				file.store_32(field)
			else:
				file.store_buffer(field.to_utf8_buffer())
				file.store_8(0)
	file.close()

func _register(id: String, before: Array, after: Array, game := "") -> bool:
	return Campaigns.register(OWNER, id, "Presentation", "entry", {"entry": [
		{"id":0, "type":"line", "text":"First", "next":1, "presentation":before, "after_presentation":after},
		{"id":1, "type":"line", "text":"Second", "next":2, "after_presentation":[{"type":"zoom", "percent":175}]},
		{"id":2, "type":"title"}
	]}, game)


func _check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL: ", label)
