extends RefCounted
## Where the port's pictures come from. They are asked for by logical name ("visual/bg14a"), never by
## file. The layers are searched in order and the first that has the name wins: today only the
## installed game; a mod would be a layer above it with ordinary PNGs. The format on disk is known
## only here. The stamp (path, size, time) tells a changed file from the one read before.
## A full path ("user://…") names a file outside the layers. Safe to call from threads, as long as the
## layers are not changed meanwhile.

const PNG_HEADER := 24 # signature, then the IHDR chunk with the size

static var layers: Array[String] = ["user://game"]
static var _skins := {}
const SKIN_BYTES := 96 * 1024 * 1024
static var _skin_bytes := 0

## Registered on the main thread before game preparation. Workers only
## read these immutable pixels; callers get a copy as for the file path.
static func register_skin(owner: String, path: String, pixels: Image) -> bool:
	if path.is_empty() or pixels == null or pixels.is_empty() or _skins.has(path):
		return false
	var size := pixels.get_data_size()
	if _skin_bytes + size > SKIN_BYTES:
		return false
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(pixels.get_data())
	_skin_bytes += size
	_skins[path] = {"owner": owner, "pixels": pixels, "cost": size, "stamp": path + "|skin|" + hash.finish().hex_encode()}
	return true

## A locale region recipe holds only author-owned patches; it may be read
## concurrently by the same workers that normally decode stock UI sheets.
static func register_skin_reader(owner: String, path: String, read: Callable, cost: int, stamp: String) -> bool:
	if path.is_empty() or _skins.has(path) or not read.is_valid() or cost < 0 or _skin_bytes + cost > SKIN_BYTES:
		return false
	_skins[path] = {"owner": owner, "read": read, "cost": cost, "stamp": path + "|regions|" + stamp}
	_skin_bytes += cost
	return true

static func remove_skins(owner: String) -> Array[String]:
	var removed: Array[String] = []
	for path: String in _skins.keys():
		if _skins[path].owner == owner:
			_skin_bytes -= _skins[path].cost
			_skins.erase(path)
			removed.append(path)
	return removed

static func clear_skins() -> void:
	_skins.clear()
	_skin_bytes = 0


## {path, kind, stamp} of what `name` means now, or {}.
## `original_only` is for deriving skin-independent controls from the raw installed atlas.
static func resolve(name: String, original_only := false) -> Dictionary:
	var path := _path(name)
	if path.is_empty():
		return {}
	if not original_only and _skins.has(path):
		return {"path": path, "kind": "png", "stamp": _skins[path].stamp}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	return {"path": path, "kind": "png",
		"stamp": "%s|%d|%d" % [path, file.get_length(), FileAccess.get_modified_time(path)]}


static func has(name: String) -> bool:
	return not _path(name).is_empty()


## Only the optional replacement, for native UI readers that keep a
## specialized original loader (e.g. the installer on a clean profile).
static func has_skin(path: String) -> bool:
	return _skins.has(path)


static func skin(path: String) -> Image:
	if not _skins.has(path):
		return null
	var entry: Dictionary = _skins[path]
	return entry.read.call() if entry.has("read") else entry.pixels.duplicate()


## The pixels, or null when there are none to read.
static func image(name: String) -> Image:
	var path := _path(name)
	if _skins.has(path):
		var localized := skin(path)
		if localized != null:
			return localized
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
