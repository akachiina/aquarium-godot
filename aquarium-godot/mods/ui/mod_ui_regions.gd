extends RefCounted
## Compose author-owned UI artwork onto the customer's own installed atlas.
## An entire sheet succeeds or fails; a stale sheet never receives a blind
## coordinate patch. The original is read only and is never given to the mod.
const Manifest := preload("res://mods/mod_manifest.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const MAX_EDITS := 256
const MAX_PIXELS := 24 * 1024 * 1024

static func normalize(expected: String, edits: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if expected.length() != 64 or not expected.is_valid_hex_number() or edits.is_empty() or edits.size() > MAX_EDITS:
		return result
	for edit: Variant in edits:
		if not edit is Dictionary or not edit.get("rect") is Rect2i or edit.get("mode") not in ["replace", "overlay", "erase"]:
			return []
		var rect: Rect2i = edit.rect
		if not rect.has_area() or rect.position.x < 0 or rect.position.y < 0 or rect.end.x > 16384 or rect.end.y > 16384:
			return []
		var path: Variant = edit.get("resource", "")
		if not path is String:
			return []
		if edit.mode == "erase":
			if not path.is_empty():
				return []
		elif not Manifest.relative_path(path) or not path.ends_with(".png"):
			return []
		for previous: Dictionary in result:
			if previous.rect.intersects(rect):
				return []
		result.append({"rect": rect, "mode": edit.mode, "resource": path})
	return result

## Keep only authored patch pixels resident. Menu caches already own the
## completed textures, so retaining another full RGBA sheet for each recipe
## would prevent translating large sets of otherwise small labels.
static func prepare(path: String, expected: String, edits: Array[Dictionary], load_patch: Callable) -> Dictionary:
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != expected.to_lower():
		return _fail("Installed atlas is missing or its fingerprint does not match.")
	var extent := ImageSource.size(path)
	if extent.x <= 0 or extent.y <= 0 or extent.x * extent.y > MAX_PIXELS:
		return _fail("Installed atlas has unsupported dimensions.")
	var layers := {}
	var cost := 0
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(expected.to_utf8_buffer())
	for edit: Dictionary in edits:
		var rect: Rect2i = edit.rect
		if not Rect2i(Vector2i.ZERO, extent).encloses(rect):
			return _fail("A localized rectangle falls outside the installed atlas.")
		digest.update(var_to_bytes([rect, edit.mode, edit.resource]))
		if edit.mode == "erase":
			continue
		var resource: String = edit.resource
		var patch: Image = layers.get(resource)
		if patch == null:
			patch = load_patch.call(resource, rect.size) as Image
			if patch == null:
				return _fail("A localized PNG is missing.")
			layers[resource] = patch
			cost += patch.get_data_size()
			digest.update(patch.get_data())
		if patch.get_size() != rect.size:
			return _fail("A localized PNG does not match its rectangle.")
	return {"ok": true, "cost": cost, "stamp": digest.finish().hex_encode(),
		"read": _read.bind(path, expected.to_lower(), edits, layers)}

static func _read(path: String, expected: String, edits: Array[Dictionary], layers: Dictionary) -> Image:
	# A repaired/replaced base sheet must never receive an old rectangle.
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != expected:
		return null
	var output := Image.new()
	# Installer PNGs may be raw bytes inside the exported game pack.
	if output.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	output.convert(Image.FORMAT_RGBA8)
	for edit: Dictionary in edits:
		var rect: Rect2i = edit.rect
		match edit.mode:
			"erase": output.fill_rect(rect, Color.TRANSPARENT)
			"replace": output.blit_rect(layers[edit.resource], Rect2i(Vector2i.ZERO, rect.size), rect.position)
			"overlay": output.blend_rect(layers[edit.resource], Rect2i(Vector2i.ZERO, rect.size), rect.position)
	return output

static func compose(path: String, expected: String, edits: Array[Dictionary], load_patch: Callable) -> Dictionary:
	var prepared := prepare(path, expected, edits, load_patch)
	if not prepared.ok:
		return prepared
	var image: Image = prepared.read.call()
	return {"ok": true, "image": image} if image != null else _fail("Installed atlas is not a readable PNG.")

static func _fail(reason: String) -> Dictionary:
	return {"ok": false, "error": reason}
