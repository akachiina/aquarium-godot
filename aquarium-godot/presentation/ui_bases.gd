extends RefCounted
## Plates of the original interface with their baked labels removed, made from the player's own installation.
##
## The recipes (ui_bases.json) name an atlas, a rectangle, the plate colour and the label's ink. Only opaque
## pixels inside the plate whose colour lies on the plate→ink blend line become the plate colour; nothing is
## filtered, scaled or recoloured, so the plate's shape, antialiased rim and gradients stay the original pixels.
## The repository holds no original pixels. Only this derived cache is written under user://ui_bases.
## Each entry is checked on first use, including with an older installation. No installation step is needed.
## Each recipe also lists the nine-patch margins measured on its plate: outside them every column (row) is
## identical, so a StyleBoxTexture stretches without deforming corners or rim.

const ImageSource := preload("res://presentation/image_source.gd")
const RECIPES := "res://presentation/ui_bases.json"
const OUT_DIR := "user://ui_bases"
const FORMAT := 1
const CACHE_FORMAT := 3
# Bump only the affected transformation when changing how it produces pixels.
const ERASE_LABEL_VERSION := 1
const FILL_INTERIOR_VERSION := 1
const FLAT_RIM_VERSION := 1

static var _recipes := {} # id -> recipe
static var _textures := {} # id -> source/recipe stamp and texture
static var _manifest := {}
static var _loaded := false


## Whether the plate can be made here (the installed atlas exists). Does not build it.
static func available(id: String) -> bool:
	_load_recipes()
	if not _recipes.has(id):
		return false
	return not _source_of(_recipes[id]).is_empty()


static func ids() -> Array:
	_load_recipes()
	return _recipes.keys()


static func recipe(id: String) -> Dictionary:
	_load_recipes()
	return _recipes.get(id, {})


## The plate as a texture, built (or read back from the cache) on first use; null without the game.
static func texture(id: String) -> ImageTexture:
	_load_recipes()
	if not _recipes.has(id):
		return null
	var r: Dictionary = _recipes[id]
	var source := _source_of(r)
	if source.is_empty():
		_textures.erase(id)
		return null
	var stamp := _stamp(id, source, r)
	if _textures.get(id, {}).get("stamp", "") == stamp:
		return _textures[id].texture
	var pixels := _cached_image(id, r, source, stamp)
	var result: ImageTexture = null
	if pixels != null:
		result = ImageTexture.create_from_image(_padded_for_filtering(pixels))
		_textures[id] = {"stamp": stamp, "texture": result}
	else:
		_textures.erase(id)
	return result


## StyleBoxTexture with the measured margins, or null without the game. `content` adds content margins
## (left, top, right, bottom) for the label.
static func stylebox(id: String, content := Rect2(-1, -1, -1, -1)) -> StyleBoxTexture:
	var tex := texture(id)
	if tex == null:
		return null
	var n: Dictionary = _recipes[id].get("ninepatch", {})
	var box := StyleBoxTexture.new()
	box.texture = tex
	box.texture_margin_left = int(n.get("left", 0))
	box.texture_margin_right = int(n.get("right", 0))
	box.texture_margin_top = int(n.get("top", 0))
	box.texture_margin_bottom = int(n.get("bottom", 0))
	if content.position.x >= 0:
		box.content_margin_left = content.position.x
		box.content_margin_top = content.position.y
		box.content_margin_right = content.size.x
		box.content_margin_bottom = content.size.y
	return box


## The derived pixels (not padded), from the cache when the source is unchanged.
static func image(id: String) -> Image:
	_load_recipes()
	if not _recipes.has(id):
		return null
	var r: Dictionary = _recipes[id]
	var source := _source_of(r)
	if source.is_empty():
		return null
	return _cached_image(id, r, source, _stamp(id, source, r))


static func _stamp(id: String, source: Dictionary, r: Dictionary) -> String:
	var transform: Dictionary
	if r.has("fill_interior"):
		transform = {"fill_interior": r.fill_interior, "version": FILL_INTERIOR_VERSION}
	else:
		transform = {"plate": r.plate, "ink": r.ink, "inset": int(r.get("inset", 2)),
			"tolerance": float(r.get("tolerance", 3)), "version": ERASE_LABEL_VERSION}
		if r.has("flat_rim"):
			transform["rim"] = [FLAT_RIM_VERSION, r.flat_rim, r.ninepatch]
	# The chosen crop matters, not unrelated alternatives or presentation-only margins.
	return JSON.stringify([CACHE_FORMAT, id, r.get("revision", 1), source.stamp, source.rect, transform])


static func _cached_image(id: String, r: Dictionary, source: Dictionary, stamp: String) -> Image:
	var cached := OUT_DIR.path_join(id + ".png")
	var expected_size := Vector2i(int(source.rect[2]), int(source.rect[3]))
	var entry: Variant = _manifest.get(id)
	if entry is Dictionary and entry.get("stamp") == stamp and FileAccess.file_exists(cached):
		var bytes := FileAccess.get_file_as_bytes(cached)
		if not bytes.is_empty() and entry.get("png_hash") == _png_hash(bytes):
			var back := Image.new()
			if back.load_png_from_buffer(bytes) == OK and back.get_size() == expected_size:
				return back
	var atlas := Image.load_from_file(source.path)
	if atlas == null or atlas.is_empty():
		return null
	var made := derive(atlas, r, source.rect)
	if made.is_empty():
		return null
	var out: Image = made.image
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	# Publish complete PNGs before their receipts, so an interrupted update is retried.
	var bytes := out.save_png_to_buffer()
	if not bytes.is_empty() and _write_cache_file(cached, bytes):
		_manifest[id] = {"stamp": stamp, "png_hash": _png_hash(bytes)}
		_save_manifest()
	return out


static func _png_hash(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()


## Pure derivation, also used by the tests: {image, changed, leftover}, or {} when the result is not clean
## (pixels that are neither plate nor label remain inside the plate, e.g. an atlas from another edition).
static func derive(atlas: Image, r: Dictionary, rect: Array) -> Dictionary:
	var area := Rect2i(int(rect[0]), int(rect[1]), int(rect[2]), int(rect[3]))
	if not Rect2i(Vector2i.ZERO, atlas.get_size()).encloses(area):
		return {}
	var img := atlas.get_region(area)
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	if r.has("fill_interior"):
		return _fill_interior(img, r.fill_interior)
	var plate := Color(str(r.plate))
	var result := _erase_label(img, plate, Color(str(r.ink)), int(r.get("inset", 2)), float(r.get("tolerance", 3)))
	if not result.is_empty() and r.has("flat_rim"):
		_restore_flat_rim(result.image, r.ninepatch, int(r.flat_rim), plate)
	return result


## The idle CONFIG option uses the same grey for the glyphs and its border.
## If blanking removed the straight stroke, extend the unchanged cap pixels
## across blank texels only, and only when both ends agree.
static func _restore_flat_rim(img: Image, margins: Dictionary, rows: int, plate: Color) -> void:
	var left := int(margins.left)
	var right := img.get_width() - int(margins.right)
	if left < 1 or left >= right or right >= img.get_width():
		return
	for y: int in range(img.get_height()):
		if y >= rows and y < img.get_height() - rows:
			continue
		var ink := img.get_pixel(left - 1, y)
		if ink == plate or not _near(img.get_pixel(right, y), ink):
			continue
		for x: int in range(left, right):
			if img.get_pixel(x, y) == plate:
				img.set_pixel(x, y, ink)


static func _erase_label(img: Image, plate: Color, ink: Color, inset: int, tolerance: float) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var data := img.get_data()
	var interior := _interior(data, w, h, inset)
	var pr := plate.r8
	var pg := plate.g8
	var pb := plate.b8
	var dr := float(ink.r8 - pr)
	var dg := float(ink.g8 - pg)
	var db := float(ink.b8 - pb)
	var dd := dr * dr + dg * dg + db * db
	if dd == 0.0:
		return {}
	var tol2 := tolerance * tolerance
	var changed := 0
	var leftover := 0
	for i in w * h:
		if interior[i] == 0:
			continue
		var o := i * 4
		var r := data[o]
		var g := data[o + 1]
		var b := data[o + 2]
		if r == pr and g == pg and b == pb:
			continue
		var t := clampf(((r - pr) * dr + (g - pg) * dg + (b - pb) * db) / dd, 0.0, 1.0)
		var er := r - (pr + dr * t)
		var eg := g - (pg + dg * t)
		var eb := b - (pb + db * t)
		if er * er + eg * eg + eb * eb <= tol2:
			data[o] = pr
			data[o + 1] = pg
			data[o + 2] = pb
			changed += 1
		else:
			leftover += 1
	if leftover > 0:
		return {}
	return {"image": Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, data), "changed": changed, "leftover": 0}


## 1 where the pixel and every pixel within `r` of it is fully opaque: the plate without its soft rim.
static func _interior(data: PackedByteArray, w: int, h: int, r: int) -> PackedByteArray:
	var horizontal := PackedByteArray()
	horizontal.resize(w * h)
	for y in h:
		var run := 0
		for x in w:
			run = run + 1 if data[(y * w + x) * 4 + 3] == 255 else 0
			horizontal[y * w + x] = 1 if run >= 2 * r + 1 else 0
	# horizontal[x] says pixels x-2r..x are opaque; recentre, then do the same vertically.
	var centred := PackedByteArray()
	centred.resize(w * h)
	for y in h:
		for x in range(r, w - r):
			centred[y * w + x] = horizontal[y * w + x + r]
	var result := PackedByteArray()
	result.resize(w * h)
	for x in w:
		var run := 0
		for y in h:
			run = run + 1 if centred[y * w + x] == 1 else 0
			if run >= 2 * r + 1:
				result[(y - r) * w + x] = 1
	return result


## The dialog frame: everything inside the border, away from the rounded corners, becomes the fill colour.
static func _fill_interior(img: Image, spec: Dictionary) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var border := Color(str(spec.border_rgb))
	var bw := int(spec.border_width)
	var skip := int(spec.corner_skip)
	var fill := Color(str(spec.fill))
	var left := -1
	var right := -1
	var top := -1
	var bottom := -1
	for x in w:
		if _near(img.get_pixel(x, h / 2), border):
			if left < 0:
				left = x
			right = x
	for y in h:
		if _near(img.get_pixel(w / 2, y), border):
			if top < 0:
				top = y
			bottom = y
	if left < 0 or top < 0 or right - left < 4 * (bw + skip) or bottom - top < 4 * (bw + skip):
		return {}
	var before := img.duplicate() as Image
	# Two rectangles: full width between the corner rows, full height between the corner columns.
	img.fill_rect(Rect2i(left + bw, top + bw + skip, right - left - 2 * bw + 1, bottom - top - 2 * (bw + skip) + 1), fill)
	img.fill_rect(Rect2i(left + bw + skip, top + bw, right - left - 2 * (bw + skip) + 1, bottom - top - 2 * bw + 1), fill)
	var changed := 0
	var a := before.get_data()
	var b := img.get_data()
	for i in range(0, a.size(), 4):
		if a[i] != b[i] or a[i + 1] != b[i + 1] or a[i + 2] != b[i + 2] or a[i + 3] != b[i + 3]:
			changed += 1
	return {"image": img, "changed": changed, "leftover": 0}


static func _near(c: Color, ref: Color) -> bool:
	return c.a8 == 255 and absi(c.r8 - ref.r8) <= 2 and absi(c.g8 - ref.g8) <= 2 and absi(c.b8 - ref.b8) <= 2


## Linear filtering reads colour from clear texels too: extend colours into them, keep every covered texel.
static func _padded_for_filtering(image: Image) -> Image:
	var padded: Image = image.duplicate()
	padded.fix_alpha_edges()
	padded.blit_rect_mask(image, image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i.ZERO)
	return padded


static func _source_of(r: Dictionary) -> Dictionary:
	var options: Array = [{"name": str(r.source), "rect": r.rect}]
	options.append_array(r.get("alternatives", []).map(func(a: Dictionary) -> Dictionary:
		return {"name": str(a.source), "rect": a.rect}))
	for option: Dictionary in options:
		var original := ImageSource.resolve(option.name, true)
		if not original.is_empty():
			option.path = original.path
			option.stamp = original.stamp
			return option
	return {}


static func _load_recipes() -> void:
	if _loaded:
		return
	_loaded = true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(RECIPES))
	if typeof(parsed) == TYPE_DICTIONARY and int(parsed.get("format", 0)) == FORMAT:
		for r: Dictionary in parsed.get("bases", []):
			_recipes[str(r.id)] = r
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(OUT_DIR.path_join("manifest.json"))) \
		if FileAccess.file_exists(OUT_DIR.path_join("manifest.json")) else null
	if typeof(manifest) == TYPE_DICTIONARY:
		_manifest = manifest


static func _save_manifest() -> void:
	_write_cache_file(OUT_DIR.path_join("manifest.json"), JSON.stringify(_manifest).to_utf8_buffer())


static func _write_cache_file(path: String, bytes: PackedByteArray) -> bool:
	var temporary := "%s.%d.tmp" % [path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var saved := file.store_buffer(bytes)
	file.close()
	if saved and DirAccess.rename_absolute(temporary, path) == OK:
		return true
	DirAccess.remove_absolute(temporary)
	return false


## Forgets built textures (a changed installation, tests). Cached files stay; their stamps decide reuse.
static func release() -> void:
	_textures.clear()
	_loaded = false
	_recipes.clear()
	_manifest.clear()
