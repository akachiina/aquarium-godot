extends SceneTree
## NmvReader against independent golden hashes (tests/data/nmv_hashes.txt, made by an
## independent decoder) plus malformed-input cases. Needs the installed game.

const NmvReader := preload("res://presentation/nmv_reader.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _initialize() -> void:
	var dir := ProjectSettings.globalize_path("user://game/movie")
	var golden: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/nmv_hashes.txt"))
	var files := 0
	for name: String in golden:
		var want: Dictionary = golden[name]
		var r := NmvReader.new()
		if not r.open(dir.path_join(name + ".nmv")):
			_check(false, name + " open: " + r.error)
			continue
		files += 1
		_check(r.frame_count() == int(want.frames), name + " frame count")
		_check(r.width == int(want.w) and r.height == int(want.h) and r.last_ms == int(want.last_ms), name + " info")
		for key: String in want.hashes:
			var image := r.frame_image_top_down(int(key))
			var got := "" if image == null else _sha(image.get_data())
			_check(got == want.hashes[key], "%s frame %s hash" % [name, key])
		_check(r.frame_image(r.frame_count()) == null and r.frame_image(-1) == null, name + " out of range")
		_check(r.memory_bytes() <= r.width * r.height * 4, name + " memory")
	_check(files == 40, "40 files read, got %d" % files)
	_check(NmvReader.header(dir.path_join("move_1a.nmv")).get("last_ms", 0) == 1366, "header only")

	var good := FileAccess.get_file_as_bytes(dir.path_join("move_1a.nmv"))
	_bad("truncated", good.slice(0, 200))
	_bad("empty", PackedByteArray())
	var wrong := good.duplicate()
	wrong[0] = 0x58
	_bad("magic", wrong)
	var corrupt := good.duplicate()
	for i in range(60, 120):
		corrupt[i] = 0xFF
	var r2 := NmvReader.new()
	var f := FileAccess.open("user://nmv_corrupt.tmp", FileAccess.WRITE)
	f.store_buffer(corrupt)
	f.close()
	if r2.open("user://nmv_corrupt.tmp"):
		_check(r2.frame_image(0) == null, "corrupt zstd gives null")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://nmv_corrupt.tmp"))
	var r3 := NmvReader.new()
	r3.open(dir.path_join("move_1a.nmv"))
	_check(r3.frame_at(-5.0) == 0 and r3.frame_at(0.0) == 0 and r3.frame_at(1e9) == r3.frame_count() - 1, "frame_at edges")
	_check(r3.frame_at(float(r3.timestamp(20))) == 20 and r3.frame_at(float(r3.timestamp(20)) - 1.0) == 19, "frame_at on a stamp")
	r3.close()
	_check(r3.frame_image(0) == null and r3.frame_count() == 0 and r3.memory_bytes() == 0, "a closed reader holds nothing")
	var cut := good.slice(0, good.size() - 7) # the last block loses its tail
	_bad("truncated tail", cut)
	var junk := good.duplicate()
	junk.append_array("XxXx".to_ascii_buffer())
	junk.append_array(PackedByteArray([0, 0, 0, 0]))
	_bad("unknown block", junk)
	var huge := good.duplicate()
	huge.encode_u32(29, 100000)
	_bad("huge size", huge)

	print("nmv_reader: ", "OK" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed > 0 else 0)


func _bad(label: String, bytes: PackedByteArray) -> void:
	var path := "user://nmv_bad.tmp"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var r := NmvReader.new()
	_check(not r.open(path), label + " must be rejected")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _sha(data: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().hex_encode()
