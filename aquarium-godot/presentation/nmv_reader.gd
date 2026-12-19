extends RefCounted
## Reads one NMV animation frame at a time (zstd RGBA, independent frames, no audio).
## Layout facts come from the installed files; nothing is decoded ahead and the whole
## animation is never held in memory.

const MAX_PIXELS := 2048 * 2048
const HEADER_BYTES := 37

var width := 0
var height := 0
var fps := 30
var render_scale := 100
var last_ms := 0
var error := ""

var _file: FileAccess
var _stride := 0
var _horizontal_bgra := false
## One entry per frame: offset and size of the key payload that holds its picture.
var _key_offset := PackedInt64Array()
var _key_size := PackedInt64Array()
var _timestamps := PackedInt64Array()
var _cached_key := -1
var _cached: Image
var _scratch := PackedByteArray()


## Reads only the first bytes. Returns {} when the file is not an NMV.
static func header(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var b := f.get_buffer(HEADER_BYTES)
	if b.size() < HEADER_BYTES:
		return {}
	if b.slice(0, 4).get_string_from_ascii() != "NMH-" or b.slice(9, 13).get_string_from_ascii() != "InfB" \
			or b.slice(25, 29).get_string_from_ascii() != "GraF":
		return {}
	return {
		"mode": b[7], "fps": b.decode_u16(15), "render_scale": b.decode_u16(17), "step_ms": b.decode_u16(19),
		"last_ms": b.decode_u32(21), "width": b.decode_u32(29), "height": b.decode_u32(33),
	}


func open(path: String, use_prepared := true) -> bool:
	close()
	var info := header(path)
	if info.is_empty():
		return _fail("not an NMV file: " + path)
	if info.mode == 0 and use_prepared:
		var source := FileAccess.open(path, FileAccess.READ)
		if source != null:
			var cached := _prepared_path(path, source.get_length())
			if FileAccess.file_exists(cached) and open(cached, false):
				return true
			close()
	_horizontal_bgra = info.mode == 0
	width = info.width
	height = info.height
	fps = info.fps
	render_scale = info.render_scale
	last_ms = info.last_ms
	if width <= 0 or height <= 0 or width * height > MAX_PIXELS:
		return _fail("unreasonable size %dx%d" % [width, height])
	_stride = (width * 4 + 15) / 16 * 16
	_file = FileAccess.open(path, FileAccess.READ)
	var length := _file.get_length()
	_file.seek(25)
	if _file.get_buffer(4).get_string_from_ascii() != "GraF" or _file.get_32() != width or _file.get_32() != height \
			or _file.get_8() != 4:
		return _fail("bad first frame header")
	var size := _file.get_32()
	var pos := _file.get_position()
	if size <= 0 or pos + size > length:
		return _fail("truncated first frame")
	_add(pos, size, 0)
	var key := 0
	pos += size
	while pos + 8 <= length:
		_file.seek(pos)
		var tag := _file.get_buffer(4).get_string_from_ascii()
		var stamp := _file.get_32()
		if tag == "GraS":
			_add(_key_offset[key], _key_size[key], stamp)
			pos += 8
		elif tag == "GraK":
			var n := _file.get_32()
			if n <= 0 or pos + 12 + n > length:
				return _fail("truncated frame at %d" % pos)
			_add(pos + 12, n, stamp)
			key = _key_offset.size() - 1
			pos += 12 + n
		else:
			return _fail("unknown block '%s' at %d" % [tag, pos])
	return true


func needs_unfilter() -> bool:
	return _horizontal_bgra


func frame_count() -> int:
	return _key_offset.size()


## Timestamp in milliseconds of a frame.
func timestamp(n: int) -> int:
	return _timestamps[clampi(n, 0, _timestamps.size() - 1)]


## The last frame shown at `ms` after the start.
func frame_at(ms: float) -> int:
	var low := 0
	var high := _timestamps.size() - 1
	while low < high:
		var mid := (low + high + 1) / 2
		if _timestamps[mid] <= ms:
			low = mid
		else:
			high = mid - 1
	return low


## The picture of frame n as RGBA8 with rows in STORED order (bottom row first), or null
## on failure. Draw it with a negative-height rectangle instead of flipping the pixels:
## flipping a 1080p picture costs ~13 ms, drawing flipped costs nothing. The image is
## shared with the reader and valid until the next call that decodes another frame.
func frame_image(n: int) -> Image:
	if _file == null or n < 0 or n >= _key_offset.size():
		return null
	var off := _key_offset[n]
	if off == _cached_key:
		return _cached
	_file.seek(off)
	var packed := _file.get_buffer(_key_size[n])
	if packed.size() != _key_size[n]:
		return null
	var raw := packed.decompress(_stride * height, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != _stride * height:
		return null
	if _stride != width * 4:
		_scratch.resize(width * 4 * height)
		for y in height:
			for x in range(width * 4):
				_scratch[y * width * 4 + x] = raw[y * _stride + x]
		raw = _scratch.duplicate()
	if _horizontal_bgra:
		raw = _unfilter_bgra(raw, width, height)
	var image := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, raw)
	_cached = image
	_cached_key = off
	return image


## Same picture, top row first (copies and flips; for tests and tools, not for playback).
func frame_image_top_down(n: int) -> Image:
	var image := frame_image(n)
	if image == null:
		return null
	var copy := image.duplicate() as Image
	copy.flip_y()
	return copy


func close() -> void:
	_file = null
	_cached = null
	_cached_key = -1
	_key_offset.clear()
	_key_size.clear()
	_timestamps.clear()
	_scratch.clear()


## Bytes this reader keeps alive: one decoded picture.
func memory_bytes() -> int:
	return width * height * 4 if _cached != null else 0


## Mode 0 stores the horizontal difference of each BGRA channel, independently per row.
## Sum the alternating byte lanes in parallel without carrying into an adjacent channel.
static func _unfilter_bgra(bytes: PackedByteArray, w: int, h: int) -> PackedByteArray:
	var words := bytes.to_int32_array()
	for y in h:
		var rb := 0
		var ga := 0
		var i := y * w
		for _x in w:
			var delta := words[i]
			rb = (rb + (delta & 0x00ff00ff)) & 0x00ff00ff
			ga = (ga + ((delta >> 8) & 0x00ff00ff)) & 0x00ff00ff
			words[i] = (rb >> 16) | ((rb & 255) << 16) | (ga << 8)
			i += 1
	return words.to_byte_array()


static func _prepared_path(path: String, source_size: int) -> String:
	return "user://prepared-movies/v1/%s.%s.%d.%d.nmv" % [path.get_file().get_basename(),
		ProjectSettings.globalize_path(path).simplify_path().sha256_text().left(12), source_size, FileAccess.get_modified_time(path)]


## On the existing preparation worker, normalize delta-coded movies once. Keep the source and
## timestamps; only atomically published, complete files are used. No derivative is required to play.
static func prepare_delta_movies(directory: String, cancelled: Callable) -> void:
	for name: String in DirAccess.get_files_at(directory):
		if cancelled.call():
			return
		if not name.ends_with(".nmv"):
			continue
		var path := directory.path_join(name)
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		var head := file.get_buffer(HEADER_BYTES + 1)
		if head.size() != HEADER_BYTES + 1 or head[7] != 0 or head.slice(0, 4).get_string_from_ascii() != "NMH-":
			continue
		var target := _prepared_path(path, file.get_length())
		if FileAccess.file_exists(target) or DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK:
			continue
		var reader := new()
		if not reader.open(path, false):
			continue
		var temporary := "%s.%d.partial" % [target, OS.get_process_id()]
		var output := FileAccess.open(temporary, FileAccess.WRITE)
		if output == null:
			continue
		head[7] = 2
		var complete := output.store_buffer(head)
		for frame in reader.frame_count():
			if not complete or cancelled.call():
				complete = false
				break
			var picture: Image = reader.frame_image(frame)
			if picture == null:
				complete = false
				break
			var raw := picture.get_data()
			# Ready NMVs use the same 16-byte row alignment as the source.
			if reader._stride != reader.width * 4:
				complete = false
				break
			var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
			if frame > 0:
				complete = output.store_buffer("GraK".to_ascii_buffer()) and output.store_32(reader.timestamp(frame))
			complete = complete and not packed.is_empty() and output.store_32(packed.size()) and output.store_buffer(packed)
		output.close()
		if not complete or DirAccess.rename_absolute(temporary, target) != OK:
			DirAccess.remove_absolute(temporary)


func _add(offset: int, size: int, stamp: int) -> void:
	_key_offset.append(offset)
	_key_size.append(size)
	_timestamps.append(stamp)


func _fail(message: String) -> bool:
	error = message
	close()
	return false
