extends RefCounted
## Reads the data tables and instruction streams from an original NeXAS script.

const SIGNATURE := [0x56, 0x45, 0x52, 0x2D, 0x31, 0x2E, 0x30, 0x30, 0]
const MAX_COUNT := 0x1000000
const FUNCTION_BLOCK_SIZE := 68


func parse(data: PackedByteArray) -> Dictionary:
	return _parse(data, true)


## Playback already has a validated graph; it needs the global strings, not thousands of instruction
## dictionaries. Walk the same record layout and check all counts and terminators in either mode.
func read_text_table(data: PackedByteArray) -> Dictionary:
	return _parse(data, false)


func _parse(data: PackedByteArray, keep_program: bool) -> Dictionary:
	var cursor := _Cursor.new(data)
	if cursor.remaining < SIGNATURE.size() \
			or cursor.bytes(SIGNATURE.size()) != PackedByteArray(SIGNATURE):
		return _failure("Invalid NeXAS script signature")

	var script := {
		"ok": true,
		"signature": "VER-1.00",
		"unknown_array_1": _read_integers(cursor, "global integer table", keep_program),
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

	script["unknown_array_2"] = _read_pairs(cursor, "global initialization table", keep_program)
	script["opcodes"] = _read_opcodes(cursor, "global instruction stream", keep_program)
	script["constant_strings"] = _read_strings(cursor, "global string table")
	script["variables"] = _read_strings(cursor, "global variable table", keep_program)
	script["parameters"] = _read_strings(cursor, "global parameter table", keep_program)
	script["unknown_blocks"] = _read_blocks(cursor, "global parameter blocks", keep_program)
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
		function["unknown_array_1"] = _read_pairs(cursor, "function metadata", keep_program)
		function["opcodes"] = _read_opcodes(cursor, "function instruction stream", keep_program)
		function["constant_strings"] = _read_strings(cursor, "function string table", keep_program)
		function["local_variables"] = _read_strings(cursor, "function variable table", keep_program)
		function["parameters"] = _read_strings(cursor, "function parameter table", keep_program)
		function["unknown_blocks"] = _read_blocks(cursor, "function parameter blocks", keep_program)
		if not cursor.error.is_empty():
			return _failure(cursor.error)
		if keep_program:
			functions.append(function)

	if not keep_program:
		return {"ok": true, "constant_strings": script.constant_strings}
	script["functions"] = functions
	return script


func _read_integers(cursor: _Cursor, label: String, keep := true) -> Array[int]:
	var values: Array[int] = []
	var count := _read_count(cursor, label, 4, not keep)
	if count < 0:
		return values
	for _index in count:
		values.append(cursor.i32())
		if not cursor.error.is_empty():
			return []
	return values


func _read_pairs(cursor: _Cursor, label: String, keep := true) -> Array:
	var values: Array = []
	var count := _read_count(cursor, label, 8, not keep)
	if count < 0:
		return values
	for _index in count:
		values.append([cursor.i32(), cursor.i32()])
		if not cursor.error.is_empty():
			return []
	return values


func _read_opcodes(cursor: _Cursor, label: String, keep := true) -> Array[Dictionary]:
	var values: Array[Dictionary] = []
	var count := _read_count(cursor, label, 8, not keep)
	if count < 0:
		return values
	for _index in count:
		values.append({"cmd": cursor.i32(), "arg": cursor.i32()})
		if not cursor.error.is_empty():
			return []
	return values


func _read_strings(cursor: _Cursor, label: String, keep := true) -> Array[String]:
	var values: Array[String] = []
	var count := _read_count(cursor, label, 1)
	if count < 0:
		return values
	for _index in count:
		var value := cursor.c_string(keep)
		if keep:
			values.append(value)
		if not cursor.error.is_empty():
			return []
	return values


func _read_blocks(cursor: _Cursor, label: String, keep := true) -> Array[PackedByteArray]:
	var values: Array[PackedByteArray] = []
	var count := _read_count(cursor, label, FUNCTION_BLOCK_SIZE, not keep)
	if count < 0:
		return values
	for _index in count:
		values.append(cursor.bytes(FUNCTION_BLOCK_SIZE))
		if not cursor.error.is_empty():
			return []
	return values


func _read_count(cursor: _Cursor, label: String, minimum_item_bytes: int, skip_fixed := false) -> int:
	var count := cursor.u32()
	if not cursor.error.is_empty():
		return -1
	if count > MAX_COUNT or count > cursor.remaining / minimum_item_bytes:
		cursor.error = "Invalid count for %s: %d" % [label, count]
		return -1
	if skip_fixed:
		cursor.position += count * minimum_item_bytes
		return 0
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

	func c_string(keep: bool) -> String:
		var end := data.find(0, position)
		if end < 0:
			error = "Unterminated string in script"
			return ""
		var value := data.slice(position, end).get_string_from_utf8() if keep else ""
		position = end + 1
		return value
