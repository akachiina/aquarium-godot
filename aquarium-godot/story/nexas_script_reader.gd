extends RefCounted
## Reads the data tables and instruction streams from an original NeXAS script.

const SIGNATURE := [0x56, 0x45, 0x52, 0x2D, 0x31, 0x2E, 0x30, 0x30, 0]
const MAX_COUNT := 0x1000000
const FUNCTION_BLOCK_SIZE := 68


func parse(data: PackedByteArray) -> Dictionary:
	var cursor := _Cursor.new(data)
	if cursor.remaining < SIGNATURE.size() \
			or cursor.bytes(SIGNATURE.size()) != PackedByteArray(SIGNATURE):
		return _failure("Invalid NeXAS script signature")

	var script := {
		"ok": true,
		"signature": "VER-1.00",
		"unknown_array_1": _read_integers(cursor, "global integer table"),
		"unknown_array_2": [],
		"opcodes": [],
		"constant_strings": [],
		"variables": [],
		"parameters": [],
		"unknown_blocks": [],
		"functions": [],
	}
	if not cursor.error.is_empty():
		return _failure(cursor.error)

	script["unknown_array_2"] = _read_pairs(cursor, "global initialization table")
	script["opcodes"] = _read_opcodes(cursor, "global instruction stream")
	script["constant_strings"] = _read_strings(cursor, "global string table")
	script["variables"] = _read_strings(cursor, "global variable table")
	script["parameters"] = _read_strings(cursor, "global parameter table")
	script["unknown_blocks"] = _read_blocks(cursor, "global parameter blocks")
	if not cursor.error.is_empty():
		return _failure(cursor.error)

	var functions: Array[Dictionary] = []
	while cursor.remaining > 0:
		if cursor.remaining < 4:
			return _failure("Incomplete function record header")
		var function := {
			"id": cursor.i32(),
			"unknown_array_1": [],
			"opcodes": [],
			"constant_strings": [],
			"local_variables": [],
			"parameters": [],
			"unknown_blocks": [],
		}
		function["unknown_array_1"] = _read_pairs(cursor, "function metadata")
		function["opcodes"] = _read_opcodes(cursor, "function instruction stream")
		function["constant_strings"] = _read_strings(cursor, "function string table")
		function["local_variables"] = _read_strings(cursor, "function variable table")
		function["parameters"] = _read_strings(cursor, "function parameter table")
		function["unknown_blocks"] = _read_blocks(cursor, "function parameter blocks")
		if not cursor.error.is_empty():
			return _failure(cursor.error)
		functions.append(function)

	script["functions"] = functions
	return script


func _read_integers(cursor: _Cursor, label: String) -> Array[int]:
	var values: Array[int] = []
	var count := _read_count(cursor, label, 4)
	if count < 0:
		return values
	for _index in count:
		values.append(cursor.i32())
		if not cursor.error.is_empty():
			return []
	return values


func _read_pairs(cursor: _Cursor, label: String) -> Array:
	var values: Array = []
	var count := _read_count(cursor, label, 8)
	if count < 0:
		return values
	for _index in count:
		values.append([cursor.i32(), cursor.i32()])
		if not cursor.error.is_empty():
			return []
	return values


func _read_opcodes(cursor: _Cursor, label: String) -> Array[Dictionary]:
	var values: Array[Dictionary] = []
	var count := _read_count(cursor, label, 8)
	if count < 0:
		return values
	for _index in count:
		values.append({"cmd": cursor.i32(), "arg": cursor.i32()})
		if not cursor.error.is_empty():
			return []
	return values


func _read_strings(cursor: _Cursor, label: String) -> Array[String]:
	var values: Array[String] = []
	var count := _read_count(cursor, label, 1)
	if count < 0:
		return values
	for _index in count:
		values.append(cursor.c_string())
		if not cursor.error.is_empty():
			return []
	return values


func _read_blocks(cursor: _Cursor, label: String) -> Array[PackedByteArray]:
	var values: Array[PackedByteArray] = []
	var count := _read_count(cursor, label, FUNCTION_BLOCK_SIZE)
	if count < 0:
		return values
	for _index in count:
		values.append(cursor.bytes(FUNCTION_BLOCK_SIZE))
		if not cursor.error.is_empty():
			return []
	return values


func _read_count(cursor: _Cursor, label: String, minimum_item_bytes: int) -> int:
	var count := cursor.u32()
	if not cursor.error.is_empty():
		return -1
	if count > MAX_COUNT or count > cursor.remaining / minimum_item_bytes:
		cursor.error = "Invalid count for %s: %d" % [label, count]
		return -1
	return count


func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}


class _Cursor:
	var data: PackedByteArray
	var position := 0
	var error := ""

	var remaining: int:
		get:
			return data.size() - position

	func _init(source: PackedByteArray) -> void:
		data = source

	func u32() -> int:
		if remaining < 4:
			error = "Unexpected end of script while reading uint32"
			return 0
		var value := data.decode_u32(position)
		position += 4
		return value

	func i32() -> int:
		var value := u32()
		if not error.is_empty():
			return 0
		return value - 0x100000000 if value >= 0x80000000 else value

	func bytes(count: int) -> PackedByteArray:
		if count < 0 or remaining < count:
			error = "Unexpected end of script while reading bytes"
			return PackedByteArray()
		var result := data.slice(position, position + count)
		position += count
		return result

	func c_string() -> String:
		var end := data.find(0, position)
		if end < 0:
			error = "Unterminated string in script"
			return ""
		var value := data.slice(position, end).get_string_from_utf8()
		position = end + 1
		return value
