class_name SpmReader
extends RefCounted
## Reads NeXAS SPM VER-2.xx page, chip and image tables.

const Cp932 := preload("res://presentation/spm_cp932.gd")

var _data := PackedByteArray()
var _position := 0
var _error: Dictionary = {}
var _version := 200


func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("spm_file_unavailable", "SPM file does not exist: %s" % path)
	var data := FileAccess.get_file_as_bytes(path)
	if data.is_empty():
		return _failure("spm_file_empty", "SPM file is empty or unreadable: %s" % path)
	return read_bytes(data)


func read_bytes(data: PackedByteArray) -> Dictionary:
	_data = data
	_position = 0
	_error = {}
	if _data.size() < 13 or _data.slice(0, 10).get_string_from_ascii() != "SPM VER-2.":
		return _failure("invalid_spm_magic", "Not an SPM VER-2 file")
	var header_end := -1
	for index in range(10, mini(_data.size(), 32)):
		if _data[index] == 0:
			header_end = index
			break
	if header_end < 0:
		return _failure("invalid_spm_magic", "SPM magic is not terminated")
	_version = int(_data.slice(8, header_end).get_string_from_ascii().replace(".", ""))
	_position = header_end + 1

	var pages: Array = []
	var page_count := _count("page")
	for page_index in range(page_count):
		if not _error.is_empty():
			break
		var chip_count := _count("chip")
		var width := _i32()
		var height := _i32()
		var rect := _raw_rect()
		var page_option := _i32()
		var center_x := _i32()
		var center_y := _i32() # the point a page turns and grows about
		if _version > 200:
			_u8() # Native page field at offset 0x59.
		var hit_flag := _i32()
		for hit_index in range(32):
			if hit_flag & (1 << hit_index):
				_take(7 * 4)
		var chips: Array = []
		for _chip_index in range(chip_count):
			var image_index := _i32()
			var dst_rect := _rect_xywh()
			_i32() # chip width
			_i32() # chip height
			var src_rect := _rect_xywh()
			var draw_option := _i32()
			if _version > 200:
				_u8() # Native chip field at offset 0x30.
			var draw_option_value := _i32()
			var option := _i32()
			chips.append({
				"image_index": image_index,
				"src_rect": src_rect,
				"dst_rect": dst_rect,
				"option": option,
				"draw_option": draw_option,
				"draw_option_value": draw_option_value,
			})
		pages.append({
			"index": page_index,
			"width": width,
			"height": height,
			"rect": rect,
			"option": page_option,
			"center": [center_x, center_y],
			"chips": chips,
		})
	if not _error.is_empty():
		return _failure(str(_error.get("code", "invalid_spm")), str(_error.get("message", "Invalid SPM")))

	var images: Array = []
	var image_count := _count("image")
	for _image_index in range(image_count):
		images.append(_cstring())
	var sequences: Array = []
	var sequence_records: Array = []
	var sequence_groups: Array = []
	while _position < _data.size() and _error.is_empty():
		if _data.size() - _position < 8:
			_set_error("trailing_spm_data", "Unparsed trailing SPM data: %d bytes" % (_data.size() - _position))
			break
		var group := _read_sequence_group()
		if not _error.is_empty():
			break
		sequence_groups.append(group)
		if sequence_groups.size() == 1:
			sequence_records = group.get("sequences", []) as Array
			for record: Dictionary in sequence_records:
				var frames: Array[int] = []
				for frame: Dictionary in record.get("frames", []) as Array:
					var frame_pages := frame.get("pages", []) as Array
					frames.append(int(frame_pages[0]) if not frame_pages.is_empty() else -1)
				sequences.append(frames)
	if not _error.is_empty():
		return _failure(str(_error.get("code", "invalid_spm")), str(_error.get("message", "Invalid SPM")))
	return {
		"ok": true,
		"version": _version,
		"pages": pages,
		"images": images,
		"sequences": sequences,
		"sequence_records": sequence_records,
		"sequence_groups": sequence_groups,
		"exact_eof": _position == _data.size(),
		"error": {},
	}


func _read_sequence_group() -> Dictionary:
	# FUN_007b12f0:543-657: layer count, then named sequences of frame records.
	var layer_count := _count("sequence layer")
	var sequence_count := _count("sequence")
	var sequences: Array = []
	for _sequence_index in range(sequence_count):
		var name := _cstring()
		var frame_count := _count("sequence frame")
		var flags := [_i32(), _i32()]
		var frames: Array = []
		for _frame_index in range(frame_count):
			if not _error.is_empty():
				break
			var timing := _i32()
			var frame_pages: Array[int] = []
			for _layer_index in range(layer_count):
				frame_pages.append(_i32())
			frames.append({"timing": timing, "pages": frame_pages})
		sequences.append({"name": name, "flags": flags, "frames": frames})
		if not _error.is_empty():
			break
	return {"layer_count": layer_count, "sequences": sequences}


func _count(label: String) -> int:
	var value := _i32()
	if value < 0 or value > _data.size():
		_set_error("invalid_spm_count", "Invalid SPM %s count: %d" % [label, value])
	return value


func _u8() -> int:
	if _position < 0 or _position >= _data.size():
		_set_error("truncated_spm", "Unexpected end of SPM data")
		return 0
	var value := _data[_position]
	_position += 1
	return value


func _i32() -> int:
	if _position < 0 or _position + 4 > _data.size():
		_set_error("truncated_spm", "Unexpected end of SPM data")
		return 0
	var value := _data.decode_s32(_position)
	_position += 4
	return value


func _take(size: int) -> void:
	if size < 0 or _position + size > _data.size():
		_set_error("truncated_spm", "Unexpected end of SPM data")
		return
	_position += size


func _raw_rect() -> Array:
	return [_i32(), _i32(), _i32(), _i32()]


func _rect_xywh() -> Array:
	var left := _i32()
	var top := _i32()
	var right := _i32()
	var bottom := _i32()
	return [left, top, right - left, bottom - top]


func _cstring() -> String:
	var end := _position
	while end < _data.size() and _data[end] != 0:
		end += 1
	if end >= _data.size():
		_set_error("unterminated_spm_string", "Unterminated SPM string")
		return ""
	var raw := _data.slice(_position, end)
	_position = end + 1
	for byte: int in raw:
		if byte >= 128:
			var decoded := Cp932.decode(raw)
			if decoded.is_empty():
				_set_error("invalid_spm_string", "SPM string is not valid CP932")
			return decoded
	return raw.get_string_from_ascii()


func _set_error(code: String, message: String) -> void:
	if _error.is_empty():
		_error = {"code": code, "message": message}


func _failure(code: String, message: String) -> Dictionary:
	return {
		"ok": false,
		"pages": [],
		"images": [],
		"error": {"code": code, "message": message},
	}
