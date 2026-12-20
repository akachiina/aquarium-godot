extends SceneTree
## Tests the actual installed visual table, native composition and save replay
## using only generated images and a tiny authored DAT file.
const Api := preload("res://mods/mod_api.gd")
const Source := preload("res://presentation/image_source.gd")
const Runner := preload("res://story/story_runner.gd")
const Visuals := preload("res://story/story_visuals.gd")
const ID := "org.example.visualprobe"
var failures := 0

func _initialize() -> void:
	var home := "user://mod-visual-probe-%d" % OS.get_process_id()
	for folder in ["config", "visual"]:
		DirAccess.make_dir_recursive_absolute(home.path_join(folder))
	var table := FileAccess.open(home.path_join("config/visual.dat"), FileAccess.WRITE)
	table.store_32(12)
	for column in 12:
		table.store_32(1 if column in [8, 9] else 2)
	_write_row(table, "base", "light.png")
	_write_row(table, "missing.png", "")
	table.close()
	_write_png(home.path_join("visual/base.png"), Color.RED, Vector2i(32, 24))
	_write_png(home.path_join("visual/light.png"), Color.GREEN, Vector2i(8, 6))
	Source.layers = [home]
	var api := Api.new(ID, home)
	var asset := "original:visual/base#0"
	_check(api.visual_ids() == PackedStringArray([asset]), "catalog includes exactly the locally available composite")
	var storyboard := {"opening": [
		{"id": 0, "type": "line", "text": "Show", "next": 1, "presentation": [
			{"type": "background", "asset": asset},
			{"type": "illustration", "asset": asset, "layer": 5},
			{"type": "camera_pan", "x": 10, "y": -5, "frames": 10, "wait": true}
		]},
		{"id": 1, "type": "line", "text": "Remove", "next": 2, "presentation": [
			{"type": "remove_illustration", "layer": 5}, {"type": "crossfade", "frames": 12}
		]},
		{"id": 2, "type": "title"}
	]}
	_check(api.register_campaign("demo", "Native visual demo", "opening", storyboard), "validated visual cues register")
	if failures:
		quit(1)
		return
	var runner := Runner.new("jp")
	runner.start(ID + "/demo/opening")
	var scene := runner.picture()
	_check(scene.background.row == 0 and scene.background.x == 10 and scene.background.y == -5
		and scene.layers[5].row == 0, "native stage ran background, pan and illustration")
	var visuals := Visuals.new()
	_check(visuals.setup(home), "native stage consumes the synthetic DAT")
	var composite: Image
	for need in visuals.needs(scene):
		if str(need[0]).begins_with("view:"):
			composite = need[1].call()
			break
	_check(composite != null and composite.get_pixel(0, 0) == Color.RED and composite.get_pixel(5, 4) == Color.GREEN,
		"native compositor produced the original row's two image layers")
	var saved := runner.snapshot(true)
	var restored := Runner.new("jp")
	_check(restored.restore(saved) and restored.picture() == scene, "native presentation is reconstructed from save")
	runner.advance()
	_check(not runner.picture().layers.has(5), "remove cue clears the authored illustration")
	print("Mod visual catalog: %d failures" % failures)
	quit(int(failures != 0))

func _write_row(file: FileAccess, base: String, overlay: String) -> void:
	for value in [255, 255, 255, 0, 0, 100, 100, 0]:
		file.store_32(value)
	for value: String in [base, overlay]:
		file.store_buffer(value.to_utf8_buffer())
		file.store_8(0)
	file.store_32(4)
	file.store_32(3)

func _write_png(path: String, color: Color, extent: Vector2i) -> void:
	var image := Image.create(extent.x, extent.y, false, Image.FORMAT_RGBA8)
	image.fill(color)
	_check(image.save_png(path) == OK, "write generated PNG")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
