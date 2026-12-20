extends SceneTree
const Source := preload("res://presentation/image_source.gd")
const Regions := preload("res://mods/ui/mod_ui_regions.gd")
var failures := 0

func _initialize() -> void:
	var path := "user://native-ui-test-%d.png" % OS.get_process_id()
	var source := Image.create_empty(8, 4, false, Image.FORMAT_RGBA8)
	source.fill(Color.RED)
	if source.save_png(path) != OK:
		quit(2)
		return
	var hash := FileAccess.get_sha256(path)
	var raw := [
		{"rect": Rect2i(0, 0, 2, 2), "mode": "replace", "resource": "new.png"},
		{"rect": Rect2i(3, 0, 2, 2), "mode": "overlay", "resource": "new.png"},
		{"rect": Rect2i(6, 0, 2, 2), "mode": "erase"}
	]
	var edits := Regions.normalize(hash, raw)
	var loaded := func(_file: String, extent: Vector2i) -> Image:
		var square := Image.create_empty(extent.x, extent.y, false, Image.FORMAT_RGBA8)
		square.fill(Color(0.0, 0.0, 1.0, 0.5))
		return square
	var output := Regions.compose(path, hash, edits, loaded)
	_check(output.ok, "apply the full atlas recipe")
	if output.ok:
		var image: Image = output.image
		_check(image.get_pixel(0, 0).b > 0.99 and image.get_pixel(0, 0).a > 0.49, "replace writes RGBA")
		var blend := image.get_pixel(3, 0)
		_check(absf(blend.r - blend.b) < 0.02 and blend.a == 1.0, "overlay alpha blends over original pixels")
		_check(image.get_pixel(6, 0).a == 0.0 and image.get_pixel(7, 3) == Color.RED, "erase and untouched regions")
	_check(not Regions.compose(path, "0".repeat(64), edits, loaded).ok, "wrong installed fingerprint fails closed")
	_check(not Regions.compose(path, hash, edits, func(_file, _extent): return null).ok, "missing patch rejects the whole sheet")
	var overlap := raw.duplicate()
	overlap.append({"rect": Rect2i(1, 1, 2, 2), "mode": "erase"})
	_check(Regions.normalize(hash, overlap).is_empty(), "ambiguous overlapping regions are rejected")
	var invalid := Regions.normalize(hash, [{"rect": Rect2i(7, 0, 2, 2), "mode": "erase"}])
	_check(not Regions.compose(path, hash, invalid, loaded).ok, "out-of-bounds edits cannot crop native sprites")
	_check(FileAccess.get_sha256(path) == hash, "original installed file is unmodified")
	var prepared := Regions.prepare(path, hash, edits, loaded)
	_check(prepared.ok and prepared.cost == 16, "two uses of one 2x2 RGBA patch share storage")
	_check(Source.register_skin_reader("test", path, prepared.read, prepared.cost, prepared.stamp), "read recipes on demand")
	_check(Source.image(path).get_pixel(0, 0).b > 0.99, "registered region supplies the localized pixel")
	source.fill(Color.GREEN)
	_check(source.save_png(path) == OK and Source.image(path).get_pixel(0, 0) == Color.GREEN,
		"repairing the source stops stale geometry being applied")
	Source.remove_skins("test")
	DirAccess.remove_absolute(path)
	print("Mod UI atlas regions: %d failures" % failures)
	quit(int(failures != 0))

func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)
