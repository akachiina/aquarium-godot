extends RefCounted
## Where the port's pictures come from. They are asked for by logical name ("visual/bg14a"), never by
## file. The layers are searched in order and the first that has the name wins: today only the
## installed game; a mod would be a layer above it with ordinary PNGs. The format on disk is known
## only here. The stamp (path, size, time) tells a changed file from the one read before.
## A full path ("user://…") names a file outside the layers. Safe to call from threads, as long as the
## layers are not changed meanwhile.

const PNG_HEADER := 24 # signature, then the IHDR chunk with the size

static var layers: Array[String] = ["user://game"]


## {path, kind, stamp} of what `name` means now, or {}.
static func resolve(name: String) -> Dictionary:
	var path := _path(name)
	if path.is_empty():
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	return {"path": path, "kind": "png",
		"stamp": "%s|%d|%d" % [path, file.get_length(), FileAccess.get_modified_time(path)]}


static func has(name: String) -> bool:
	return not _path(name).is_empty()


## The pixels, or null when there are none to read.
static func image(name: String) -> Image:
	var path := _path(name)
	return null if path.is_empty() else Image.load_from_file(path)


## The size without decoding the pixels; zero when there is no such picture.
static func size(name: String) -> Vector2i:
	var path := _path(name)
	if path.is_empty():
		return Vector2i.ZERO
	var file := FileAccess.open(path, FileAccess.READ)
	var header := file.get_buffer(PNG_HEADER) if file != null else PackedByteArray()
	if header.size() == PNG_HEADER and header.slice(1, 4).get_string_from_ascii() == "PNG":
		header.reverse() # width and height are big-endian
		return Vector2i(header.decode_u32(4), header.decode_u32(0))
	var decoded := Image.load_from_file(path)
	return decoded.get_size() if decoded != null else Vector2i.ZERO


static func _path(name: String) -> String:
	var wanted := name if name.get_extension().to_lower() == "png" else name + ".png"
	if wanted.is_absolute_path():
		return wanted if FileAccess.file_exists(wanted) else ""
	wanted = wanted.to_lower()
	for layer: String in layers:
		var path := layer.path_join(wanted)
		if FileAccess.file_exists(path):
			return path
	return ""
