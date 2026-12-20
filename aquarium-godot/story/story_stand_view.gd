extends RefCounted
## Draws the standing sprites of a stage picture. Position, zoom centre and draw order are measured on
## or read from the original.

const ImageSource := preload("res://presentation/image_source.gd")
const Catalog := preload("res://installation/stand_catalog.gd")
const SpmReader := preload("res://presentation/spm_reader.gd")
const ZOOM_CENTRE := Vector2(0, -900) # from the place plus the offset
const TURN_CENTRE := Vector2(0, -360) # not yet compared with the original

const WorkingSet := preload("res://presentation/image_working_set.gd")

var _pixels: WorkingSet
var _root := ""
var _places: Array = []
var _models := {} # file -> parsed spm
var _pages := {} # "file#page" -> {key, chips, bounds} (no pixels)


func setup(root: String, pixels: WorkingSet = null) -> bool:
	if pixels != null:
		_pixels = pixels
	if _root == root and not _places.is_empty():
		return true
	var catalog: Dictionary = Catalog.load_catalog(root)
	if not catalog.ok:
		push_warning("Standing sprites: " + catalog.reason)
		return false
	if _pixels == null:
		_pixels = WorkingSet.new()
	_root = root
	_places = catalog.places
	_models.clear()
	_pages.clear()
	return true


## A composed expression for mod-owned scenes. Uses the same source chips
## and blending as the story stage, without allocating a parallel atlas.
func sprite_frame(file: String, index: int) -> Dictionary:
	var frame := _page(file, index)
	if frame.is_empty():
		return {}
	var pixels := _page_pixels(_pixels, frame)
	if pixels == null or pixels.is_empty():
		return {}
	return {"texture": ImageTexture.create_from_image(pixels), "origin": frame.bounds.position}


## True when every sprite of the table can be drawn: its files are there. Pictures are composed only
## when drawn, so that opening a scene does not wait for all of them.
func ready(stands: Dictionary) -> bool:
	return stands.values().all(func(sprite: Dictionary) -> bool:
		return sprite.place >= 0 and sprite.place < _places.size() and not _chips(sprite.file, sprite.page).is_empty())


## Where a sprite stands without zoom or turn, in screen pixels.
func rect(sprite: Dictionary) -> Rect2:
	var page := _page(sprite.file, sprite.page)
	if page.is_empty():
		return Rect2()
	return Rect2(_feet(sprite) + Vector2(page.bounds.position), page.bounds.size)


## Takes points measured from the zoom centre to the screen.
func transform(sprite: Dictionary) -> Transform2D:
	var feet := _feet(sprite)
	var zoomed := Transform2D(0.0, Vector2(sprite.scale_x, sprite.scale_y), 0.0, feet + ZOOM_CENTRE)
	var angle: float = sprite.get("angle", 0.0)
	if angle == 0.0:
		return zoomed
	var turn := feet + TURN_CENTRE
	return Transform2D(0.0, turn) * Transform2D(deg_to_rad(angle), Vector2.ZERO) * Transform2D(0.0, -turn) * zoomed


## Back to front: the engine's key grows with the place.
static func order(stands: Dictionary) -> Array:
	var sprites := stands.values()
	sprites.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.place < b.place)
	return sprites


## `fetch` turns a [key, build] pair into its texture.
func draw(canvas: CanvasItem, stands: Dictionary, base: Transform2D, offset: Vector2, opacity: float,
		fetch: Callable) -> void:
	for sprite: Dictionary in order(stands):
		var page := _page(sprite.file, sprite.page)
		if page.is_empty():
			continue
		var placed := transform(sprite)
		placed.origin += offset
		canvas.draw_set_transform_matrix(base * placed)
		var alpha: float = sprite.get("alpha", 1.0) * opacity
		if sprite.has("previous"):
			var share := weights(sprite.mix)
			var old := _page(sprite.previous.file, sprite.previous.page)
			if not old.is_empty():
				var parts: Texture2D = fetch.call(_mix_need(old, page))
				var size := Vector2(old.bounds.size)
				_draw_part(canvas, parts, Rect2(Vector2.ZERO, size), old.bounds, alpha * share.under)
				_draw_part(canvas, parts, Rect2(Vector2(size.x, 0), size), old.bounds, alpha * share.rest)
			alpha *= share["new"]
		var texture: Texture2D = fetch.call(_page_need(page))
		if texture != null:
			_draw_part(canvas, texture, Rect2(Vector2.ZERO, texture.get_size()), page.bounds, alpha)


## What drawing a sprite takes from the cache, as [key, build] pairs.
func needs(sprite: Dictionary) -> Array:
	var page := _page(sprite.file, sprite.page)
	if page.is_empty():
		return []
	var wanted: Array = [_page_need(page)]
	if sprite.has("previous"):
		var old := _page(sprite.previous.file, sprite.previous.page)
		if not old.is_empty():
			wanted.append(_page_need(old))
			wanted.append(_mix_need(old, page))
	return wanted


## Opacities that make the three drawings a straight mix of the old picture and the new one.
static func weights(mix: float) -> Dictionary:
	return {"under": 1.0, "rest": 1.0 - mix, "new": mix}


## The old picture in two: what the new one will cover (under), and what it leaves (rest).
## `shift` is where the new picture starts, in the old one's pixels.
static func split(old: Image, fresh: Image, shift: Vector2i) -> Dictionary:
	var area := Rect2i(Vector2i.ZERO, old.get_size())
	var mask := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBA8)
	mask.blit_rect(fresh, Rect2i(Vector2i.ZERO, fresh.get_size()), shift)
	var under := Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBA8)
	under.blit_rect_mask(old, mask, area, Vector2i.ZERO)
	var rest: Image = old.duplicate()
	rest.blit_rect_mask(Image.create_empty(area.size.x, area.size.y, false, Image.FORMAT_RGBA8), mask, area,
		Vector2i.ZERO)
	return {"under": under, "rest": rest}


func _draw_part(canvas: CanvasItem, texture: Texture2D, source: Rect2, bounds: Rect2i, alpha: float) -> void:
	if alpha > 0.0 and texture != null:
		canvas.draw_texture_rect_region(texture, Rect2(Vector2(bounds.position) - ZOOM_CENTRE, bounds.size), source,
			Color(1, 1, 1, alpha))


func _feet(sprite: Dictionary) -> Vector2:
	return Vector2(_places[sprite.place].at) + Vector2(sprite.get("x", 0.0), sprite.get("y", 0.0))


## The pieces of a page, each with the path of its image; empty, with a warning, when a file is missing.
func _chips(file: String, page: int) -> Array:
	var folder := _root.path_join("stand")
	if not _models.has(file):
		if not FileAccess.file_exists(folder.path_join(file)):
			push_warning("Missing standing sprite: " + file)
			return []
		_models[file] = SpmReader.new().read(folder.path_join(file))
	var model: Dictionary = _models[file]
	if not model.get("ok", false) or page < 0 or page >= model.sequences.size() or model.sequences[page].is_empty():
		push_warning("No page %d in %s" % [page, file])
		return []
	var chips: Array = []
	for chip: Dictionary in model.pages[model.sequences[page][0]].chips:
		var path := "stand/" + str(model.images[int(chip.image_index)]).to_lower()
		if not ImageSource.has(path):
			push_warning("Missing standing sprite image: " + path.get_file())
			return []
		chips.append({"path": path, "source": _whole(chip.src_rect), "target": _whole(chip.dst_rect)})
	return chips


## One page as a single picture (body and face are separate chips, which must fade as one): its pieces
## and its rectangle around the sprite's own origin. {} when a file is missing.
func _page(file: String, page: int) -> Dictionary:
	var key := "%s#%d" % [file, page]
	if _pages.has(key):
		return _pages[key]
	var chips := _chips(file, page)
	var bounds := Rect2i()
	for chip: Dictionary in chips:
		bounds = chip.target if not bounds.has_area() else bounds.merge(chip.target)
	if not bounds.has_area():
		return {}
	_pages[key] = {"key": key, "chips": chips, "bounds": bounds, "source_key": _root.path_join(key)}
	return _pages[key]


func _page_need(page: Dictionary) -> Array:
	return ["stand:" + page.key, _page_pixels.bind(_pixels, page)]


## The old picture's two parts (see split), side by side in one picture: under, then rest.
func _mix_need(old: Dictionary, fresh: Dictionary) -> Array:
	return ["mix:%s>%s" % [old.key, fresh.key], _compose_mix.bind(_pixels, old, fresh)]


## Runs on a worker thread.
static func _compose(chips: Array, bounds: Rect2i) -> Image:
	var composed := Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
	var sheets := {}
	for chip: Dictionary in chips:
		if not sheets.has(chip.path):
			var image := ImageSource.image(chip.path)
			if image == null:
				return null
			image.convert(Image.FORMAT_RGBA8)
			sheets[chip.path] = image
		composed.blend_rect(sheets[chip.path], chip.source, chip.target.position - bounds.position)
	return composed


## Runs on a worker thread.
static func _page_pixels(pixels: WorkingSet, page: Dictionary) -> Image:
	return pixels.obtain(page.source_key, _compose.bind(page.chips, page.bounds))


static func _compose_mix(pixels: WorkingSet, old: Dictionary, fresh: Dictionary) -> Image:
	var from := _page_pixels(pixels, old)
	var to := _page_pixels(pixels, fresh)
	if from == null or to == null:
		return null
	var parts := split(from, to, fresh.bounds.position - old.bounds.position)
	var size := from.get_size()
	var packed := Image.create_empty(size.x * 2, size.y, false, Image.FORMAT_RGBA8)
	packed.blit_rect(parts.under, Rect2i(Vector2i.ZERO, size), Vector2i.ZERO)
	packed.blit_rect(parts.rest, Rect2i(Vector2i.ZERO, size), Vector2i(size.x, 0))
	return packed


static func _whole(values: Array) -> Rect2i:
	return Rect2i(int(values[0]), int(values[1]), int(values[2]), int(values[3]))
