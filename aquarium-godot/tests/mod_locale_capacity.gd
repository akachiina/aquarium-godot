extends SceneTree
## Cross-version sizing witness. Counts match the older full-sized
## inventory; all source images and labels in this test are synthetic.
const Api := preload("res://mods/mod_api.gd")
const Source := preload("res://presentation/image_source.gd")
const OWNER := "org.example.locale_capacity"
const TAG := "qaa-scale"
const ORIGINAL := Color8(42, 53, 62)
const MARKER := Color8(5, 220, 240)
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var root := "user://locale-capacity-%d" % OS.get_process_id()
	var system := root.path_join("system")
	DirAccess.make_dir_recursive_absolute(system)
	Source.layers = [root]
	var pck := PCKPacker.new()
	var source := "res://mod_content/" + OWNER + "/patch"
	var image := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	image.fill(MARKER)
	var res_path := root.path_join("patch.res")
	var remap_path := root.path_join("patch.remap")
	var pack_path := root.path_join("payload.pck")
	_check(ResourceSaver.save(ImageTexture.create_from_image(image), res_path) == OK, "save authored patch")
	var file := FileAccess.open(remap_path, FileAccess.WRITE)
	file.store_string('[remap]\npath="' + source + '.res"\n')
	file.close()
	_check(pck.pck_start(pack_path) == OK and pck.add_file(source + ".res", res_path) == OK
		and pck.add_file(source + ".png.remap", remap_path) == OK and pck.flush() == OK
		and ProjectSettings.load_resource_pack(pack_path, false), "mount authored patch")
	var messages := {}
	for i in 838:
		messages["qa.message.%d" % i] = "QA %d" % i
	var api := Api.new(OWNER, root)
	_check(api.register_locale(TAG, "Capacity witness", messages, {}), "register synthetic locale")
	for key: String in messages:
		_check(api.localize_ui(TAG, key, "") == messages[key], "resolve " + key)
	var source_image := Image.create_empty(32, 8, false, Image.FORMAT_RGBA8)
	source_image.fill(ORIGINAL)
	var sheets := {}
	for i in 117:
		var name := "capacity_%03d.png" % i
		var path := system.path_join(name)
		_check(source_image.save_png(path) == OK, "store synthetic source")
		var marks := []
		for j in (7 if i < 111 else 6):
			marks.append({"rect":Rect2i(j * 4, 3, 2, 2), "mode":"replace", "resource":"patch.png"})
		sheets[name] = marks.size()
		_check(api.register_ui_regions(TAG, "original:system/" + name, FileAccess.get_sha256(path), marks),
			"register all regions in " + name)
	_check(api._apply_ui_textures(TAG) == 0, "all sheets apply")
	var count := 0
	for name: String in sheets:
		var result := Source.image("system/" + name)
		if result == null:
			_check(false, "missing atlas " + name)
			continue
		for j in int(sheets[name]):
			_check(result.get_pixel(j * 4, 3) == MARKER and result.get_pixel(j * 4 + 2, 3) == ORIGINAL,
				"marker and unchanged adjacent pixel in " + name)
			count += 1
	_check(count == 813, "all 813 authored markers witnessed")
	print("Localization capacity: %d keys, %d markers, %d sheets, %d failures" % [messages.size(), count, sheets.size(), failures])
	quit(1 if failures else 0)

func _check(value: bool, reason: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ", reason)
