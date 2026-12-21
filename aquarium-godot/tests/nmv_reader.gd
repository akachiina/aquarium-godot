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
	_check_row_layout()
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


## Non-aligned widths still have tightly packed rows, with optional allocation
## padding after the image. Make each pixel distinct so a shifted row cannot pass.
func _check_row_layout() -> void:
	var path := "user://nmv_layout.nmv"
	for width in [5, 7, 8]:
		const HEIGHT := 3
		var pixels := PackedByteArray()
		for i in width * HEIGHT * 4:
			pixels.append((i * 17 + 3) & 255)
		for payload_size: int in [pixels.size(), ((width * 4 + 15) & ~15) * HEIGHT, pixels.size() - 4]:
			var frame := pixels.duplicate()
			frame.resize(payload_size)
			for i in range(pixels.size(), frame.size()):
				frame[i] = 0xa5 # Padding cannot masquerade as transparent picture.
			var header := PackedByteArray()
			header.resize(38)
			for tag: Array in [[0, "NMH-"], [9, "InfB"], [25, "GraF"]]:
				for i in 4:
					header[int(tag[0]) + i] = str(tag[1]).unicode_at(i)
			header[7] = 2
			header.encode_u32(29, width)
			header.encode_u32(33, HEIGHT)
			header[37] = 4
			var packed := frame.compress(FileAccess.COMPRESSION_ZSTD)
			var file := FileAccess.open(path, FileAccess.WRITE)
			file.store_buffer(header)
			file.store_32(packed.size())
			file.store_buffer(packed)
			file.close()
			var reader := NmvReader.new()
			_check(reader.open(path, false), "synthetic layout opens")
			var image := reader.frame_image(0)
			if payload_size < pixels.size():
				_check(image == null, "truncated pixel payload rejected")
			else:
				_check(image != null and image.get_data() == pixels,
					"%d-pixel rows remain contiguous with %d bytes of padding" % [width, payload_size - pixels.size()])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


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
