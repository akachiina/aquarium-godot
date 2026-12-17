class_name PacReader
extends RefCounted
## Reader for AQUARIUM's PC PACv7 data archives. Adapted from Aquarium-Godot.

const MAGIC := "PACv"
const ENTRY_SIZE := 0x4C
const NAME_SIZE := 0x40


static func decompress_block(block: PackedByteArray, unpacked_size: int) -> PackedByteArray:
	if block.size() == unpacked_size:
		return block
	if unpacked_size == 0:
		return PackedByteArray()
	if block.size() < 4 or block[0] != 0x28 or block[1] != 0xB5 or block[2] != 0x2F or block[3] != 0xFD:
		return PackedByteArray()

	return block.decompress(unpacked_size, FileAccess.COMPRESSION_ZSTD)


static func read_index(file: FileAccess) -> Array:
	var size := file.get_length()
	if size < 16 or file.get_buffer(4).get_string_from_ascii() != MAGIC:
		return []
	var count := file.get_32()
	if count <= 0 or count > 100000 or file.get_32() != 7:
		return []

	file.seek(size - 4)
	var index_size := file.get_32()
	if index_size == 0 or index_size > mini(size - 16, 0x1000000):
		return []

	file.seek(size - 4 - index_size)
	var encoded := file.get_buffer(index_size)
	for i in encoded.size():
		encoded[i] = (~encoded[i]) & 0xFF

	var reader := BitReader.new(encoded)
	var decoded := Huffman.new(reader).unpack(count * ENTRY_SIZE)
	if decoded.size() != count * ENTRY_SIZE:
		return []

	var entries: Array = []
	var names := {}
	var position := 0
	for i in count:
		var raw_name := decoded.slice(position, position + NAME_SIZE)
		var zero := raw_name.find(0)
		if zero >= 0:
			raw_name = raw_name.slice(0, zero)
		var name := raw_name.get_string_from_utf8()
		var offset := decoded.decode_u32(position + NAME_SIZE)
		var unpacked_size := decoded.decode_u32(position + NAME_SIZE + 4)
		var packed_size := decoded.decode_u32(position + NAME_SIZE + 8)
		if name.is_empty() or name in [".", ".."] or name.contains("/") \
				or name.contains("\\") or name.contains(":") or names.has(name.to_lower()):
			return []
		if offset < 12 or offset + packed_size > size - 4 - index_size \
				or unpacked_size > 512 * 1024 * 1024:
			return []
		names[name.to_lower()] = true
		entries.append({
			"name": name,
			"offset": offset,
			"unpacked_size": unpacked_size,
			"packed_size": packed_size,
		})
		position += ENTRY_SIZE
	return entries


static func extract(pac_path: String, out_dir: String, progress_callback = null) -> int:
	var result := extract_detailed(pac_path, out_dir, progress_callback)
	return int(result["total"]) if bool(result["ok"]) else 0


## `stop`, when given, is asked before each entry: returning true ends the extraction there, with
## "stopped" set. Every entry is written to a .partial file and renamed, so a stop leaves whole files only.
static func extract_detailed(pac_path: String, out_dir: String, progress_callback = null, stop := Callable()) -> Dictionary:
	var result := {
		"ok": false,
		"total": 0,
		"extracted": 0,
		"failed": 0,
		"files": {},
		"stopped": false,
	}
	var file := FileAccess.open(pac_path, FileAccess.READ)
	if file == null:
		push_warning("Cannot open PAC: %s" % pac_path)
		return result

	var entries := read_index(file)
	if entries.is_empty():
		file.close()
		return result

	DirAccess.make_dir_recursive_absolute(out_dir)
	var total := entries.size()
	result["total"] = total
	var current := 0
	for entry in entries:
		if stop.is_valid() and stop.call():
			result["stopped"] = true
			file.close()
			return result
		if _extract_entry(file, entry, out_dir, pac_path):
			result["extracted"] = int(result["extracted"]) + 1
			(result["files"] as Dictionary)[str(entry["name"])] = int(entry["unpacked_size"])
		else:
			result["failed"] = int(result["failed"]) + 1
		current += 1
		if progress_callback:
			# Called DIRECTLY: Callable.call_deferred silently drops when this
			# runs on a worker thread, so callers that extract off the main
			# thread must defer themselves via Object.call_deferred (which is
			# thread-safe), e.g. the installer's worker pool.
			progress_callback.call(current, total, str(entry["name"]))
	file.close()
	result["ok"] = int(result["failed"]) == 0 and int(result["extracted"]) == total
	return result


static func _extract_entry(file: FileAccess, entry: Dictionary, out_dir: String, pac_path: String) -> bool:
	var unpacked_size := int(entry["unpacked_size"])
	file.seek(int(entry["offset"]))
	var block := file.get_buffer(int(entry["packed_size"]))
	if block.size() != int(entry["packed_size"]):
		return false
	var data := decompress_block(block, unpacked_size)
	if data.size() != unpacked_size:
		push_warning("Failed to decompress %s in %s" % [entry["name"], pac_path])
		return false

	var target := out_dir.path_join(str(entry["name"]))
	var partial := "%s.%d.partial" % [target, OS.get_process_id()]
	DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if FileAccess.file_exists(partial):
		DirAccess.remove_absolute(partial)
	var output := FileAccess.open(partial, FileAccess.WRITE)
	if output == null:
		push_warning("Cannot write %s" % partial)
		return false
	output.store_buffer(data)
	output.flush()
	output.close()

	var written := FileAccess.open(partial, FileAccess.READ)
	if written == null:
		push_warning("Cannot verify %s" % partial)
		return false
	var verified := written.get_length() == unpacked_size
	written.close()
	if not verified:
		push_warning("Incomplete output for %s in %s" % [entry["name"], pac_path])
		return false
	var error := DirAccess.rename_absolute(partial, target)
	if error != OK:
		push_warning("Cannot commit %s: %s" % [target, error])
		return false
	return true


class BitReader:
	var data: PackedByteArray
	var position: int = 0
	var byte: int = 0
	var mask: int = 0

	func _init(p_data: PackedByteArray) -> void:
		data = p_data

	func bit() -> int:
		if mask == 0:
			if position >= data.size():
				return -1
			byte = data[position]
			position += 1
			mask = 0x80
		var value := 1 if (byte & mask) != 0 else 0
		mask >>= 1
		return value

	func bits(count: int, allow_eof: bool = false) -> int:
		var value := 0
		for i in count:
			var current := bit()
			if current == -1:
				if allow_eof:
					return -1
				break
			value |= current << (count - 1 - i)
		return value


class Huffman:
	const TREE_SIZE := 512

	var reader: BitReader
	var left: Array[int] = []
	var right: Array[int] = []
	var token: int = 256

	func _init(p_reader: BitReader) -> void:
		reader = p_reader
		left.resize(TREE_SIZE)
		right.resize(TREE_SIZE)
		left.fill(0)
		right.fill(0)

	func build_tree() -> int:
		var current := reader.bit()
		if current == -1:
			return -1
		if current != 0:
			var value := token
			token += 1
			if value >= TREE_SIZE:
				return -1
			left[value] = build_tree()
			right[value] = build_tree()
			if left[value] < 0 or right[value] < 0:
				return -1
			return value
		var leaf := reader.bits(8, true)
		if leaf == -1:
			return -1
		return leaf

	func unpack(size: int) -> PackedByteArray:
		token = 256
		left.fill(0)
		right.fill(0)
		var root := build_tree()
		var result := PackedByteArray()
		if root < 0:
			return result
		result.resize(size)
		for i in size:
			var node := root
			while node >= 0x100:
				var current := reader.bit()
				if current == -1:
					return PackedByteArray()
				node = right[node] if current != 0 else left[node]
			result[i] = node
		return result
