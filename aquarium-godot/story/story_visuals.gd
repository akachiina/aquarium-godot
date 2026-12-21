extends RefCounted

const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
## Draws a stage picture from the PC's visual rows and sprite files.
## Camera, verified against the original: cam = row base + script (x, y) x the row's movement scale
## (columns 5 and 6, percent), and the zoom is applied about the image centre, so the visible region
## starts at centre + (cam - centre) / zoom.

const ImageSource := preload("res://presentation/image_source.gd")
const Table := preload("res://config/button_table.gd")
const Cache := preload("res://presentation/asset_cache.gd")
const Limits := preload("res://presentation/resource_limits.gd")
const SpritePages := preload("res://presentation/sprite_pages.gd")
const MovieFrames := preload("res://presentation/movie_frames.gd")
const StandView := preload("res://story/story_stand_view.gd")
const SCREEN := Vector2(1920, 1080)
const SCREEN_TARGET := -999 # same value as the stage's whole-picture jitter
const LARGE_BACKGROUND_PIXELS := 4096 * 1024
## Mode 3 colors the luma with the native shader's constants at the authored strength 100.
const WARM_LUMA := Color(1.0, 15.0 / 16.0, (25.0 / 32.0) * (200.0 / 255.0))

static var _cache: Cache # one for the whole game

var _rows: Array = []
var _root := ""
var _views := {} # visual row -> what it is made of (no pixels)
var _rules := {}
var _sprites := {}
var _object_images := {}
var _held := {} # canvas -> {frame, textures}: what is on a canvas outlives the cache's dropping it
var _stand_view := StandView.new()
var _movies := MovieFrames.new()


static func cache() -> Cache:
	if _cache == null:
		_cache = Cache.new(Limits.image_bytes())
	return _cache


## Both sizes use the original face atlases and the same bounded cache as stage pictures.
static func portrait(file: String) -> Texture2D:
	if file.is_empty() or file != file.get_file() or not file.ends_with(".png"):
		return null
	var path := "face/" + file
	return cache().load_now(path, ImageSource.image.bind(path))


## Forgets what was last drawn on each canvas, so that dropping from the cache frees it.
func let_go(canvas: CanvasItem = null) -> void:
	if canvas != null:
		_held.erase(canvas.get_instance_id())
	else:
		_held.clear()
	_movies.close(canvas)


func capture_movie_frames(source: CanvasItem, outgoing: CanvasItem, layers: Dictionary) -> void:
	_movies.snapshot(source, outgoing, layers)


## Waits for the pictures being built and drops all of them.
static func release() -> void:
	if _cache != null:
		_cache.shutdown()
		_cache = null


## Loads the tables and checks that the files of whichever pictures are asked for are there.
func setup(root: String, pictures: Array = []) -> bool:
	if _rows.is_empty() or _root != root:
		var table := Table.new().load_table(root.path_join("config/visual.dat"))
		if not table.ok:
			return false
		_root = root
		_movies.setup(root)
		_rows = table.rows
		_views.clear()
		_sprites.clear()
		_object_images.clear()
	for picture: Dictionary in pictures:
		var stands: Dictionary = picture.get("stands", {})
		if not stands.is_empty() and not (_stand_view.setup(root, cache().working_images) and _stand_view.ready(stands)):
			return false
		if picture.background != null and _view(picture.background.row).is_empty():
			return false
		for layer: Dictionary in picture.layers.values():
			if (layer.kind == "cg" and _view(layer.row).is_empty()) or (layer.kind == "spm" and _sprite(layer.name) == null):
				return false
	return true


## What drawing `picture` takes from the cache, as [key, build] pairs.
func needs(picture: Dictionary) -> Array:
	var wanted: Array = []
	var background: Variant = picture.background
	if background != null:
		_need_view(wanted, background.row, background.gray)
	var sheets := {}
	for layer: Dictionary in picture.layers.values():
		if layer.kind == "cg":
			_need_view(wanted, layer.row, layer.get("warm", false))
		elif layer.kind == "spm":
			_collect_sheets(layer, sheets)
		elif layer.kind == "object" and not layer.get("packed_texture", false):
			wanted.append(_object_image(layer.name))
	for plane: Dictionary in picture.get("planes", {}).values():
		wanted.append_array(needs(plane))
	for mark: Dictionary in picture.get("groups", []):
		_collect_sheets(mark, sheets)
	var stands: Dictionary = picture.get("stands", {})
	if not stands.is_empty() and _stand_view.setup(_root, cache().working_images):
		for sprite: Dictionary in StandView.order(stands):
			wanted.append_array(_stand_view.needs(sprite))
	for image: String in sheets:
		wanted.append(_sheet(image))
	return wanted


func _collect_sheets(layer: Dictionary, sheets: Dictionary) -> void:
	var sprite: SpritePages = _sprite(layer.name)
	if sprite == null:
		return
	var images := sprite.page_images(sprite.cell_page(layer.page, layer.cell)) if layer.has("cell") \
		else sprite.sequence_images(layer.page)
	for image: String in images:
		sheets[image] = true


## Whether `picture` can be drawn without building anything on the main thread.
func ready(picture: Dictionary) -> bool:
	return needs(picture).all(func(need: Array) -> bool: return cache().has(need[0]) or cache().failed(need[0]))


## Asks the workers for what `picture` takes; returns the keys.
func request(picture: Dictionary, priority := 0) -> Array:
	var keys: Array = []
	for need: Array in needs(picture):
		cache().request(need[0], need[1], priority)
		keys.append(need[0])
	return keys


## Only the card's background can use a cropped upload; all other assets keep the story's keys.
func _thumbnail_needs(picture: Dictionary) -> Array:
	var all := needs(picture)
	var background: Variant = picture.background
	if background == null or all.is_empty() or not picture.get("planes", {}).is_empty():
		return all
	var view := _view(background.row)
	if view.is_empty() or view.key.is_empty():
		return all
	var full := _view_need(view, background.gray)
	if all[0][0] == full[0]:
		var offset: Vector2 = picture.get("offsets", {}).get(SCREEN_TARGET, Vector2.ZERO)
		var area := _visual_area(background.row, Vector2(background.x, background.y),
			Vector2.ONE * zoom_factor(background.zoom), offset, picture.get("screen_zoom", 1.0))
		all[0] = _thumbnail_need(view, background.gray, area)
	return all


func thumbnail_ready(picture: Dictionary) -> bool:
	return _thumbnail_needs(picture).all(func(need: Array) -> bool: return cache().has(need[0]) or cache().failed(need[0]))


enum ThumbnailState { READY, PENDING, UNAVAILABLE }


func thumbnail_state(picture: Dictionary) -> ThumbnailState:
	var required := _thumbnail_needs(picture)
	var assets := cache()
	var ready_assets := false
	for need: Array in required:
		if assets.has(need[0]):
			ready_assets = true
		elif not assets.failed(need[0]):
			return ThumbnailState.PENDING
	if ready_assets:
		return ThumbnailState.READY
	# Native movies and packed mod textures have their own reader. Do not
	# hide those pictures just because a separate atlas could not be read.
	for layer: Dictionary in picture.layers.values():
		if layer.kind == "movie" or layer.get("packed_texture", false):
			return ThumbnailState.READY
	# A deliberately empty/black story picture needs no textures. An
	# unresolved background or entirely failed texture set is different.
	if not required.is_empty() or picture.background != null:
		return ThumbnailState.UNAVAILABLE
	return ThumbnailState.READY


func request_thumbnail(picture: Dictionary, priority := 1) -> void:
	for need: Array in _thumbnail_needs(picture):
		cache().request(need[0], need[1], priority)


## Draws `picture` (a stage's picture or state) into `destination`. `outer` is the transform the caller
## draws with, restored before returning.
func draw_picture(canvas: CanvasItem, picture: Dictionary, destination: Rect2, opacity := 1.0,
		outer := Transform2D.IDENTITY, thumbnail := false) -> void:
	var offsets: Dictionary = picture.get("offsets", {})
	var base := outer * Transform2D(0.0, destination.size / SCREEN, 0.0, destination.position)
	var zoom: float = picture.get("screen_zoom", 1.0)
	if zoom != 1.0:
		base *= Transform2D(0.0, Vector2.ONE * zoom, 0.0, SCREEN / 2.0 * (1.0 - zoom))
	var screen_offset: Vector2 = offsets.get(SCREEN_TARGET, Vector2.ZERO)
	# The screen zoom is the camera's: pictures show a larger or smaller part of themselves, while
	# what stands in front is scaled about the screen's centre.
	var full := outer * Transform2D(0.0, destination.size / SCREEN, 0.0, destination.position)
	canvas.draw_set_transform_matrix(full)
	canvas.draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(Color.BLACK, opacity))
	var background: Variant = picture.background
	if background != null:
		var camera := Vector2(background.x, background.y)
		var scale := Vector2.ONE * zoom_factor(background.zoom)
		var white := clampf(float(background.get("white_level", 0)) / 255.0, 0.0, 1.0)
		if thumbnail and picture.get("planes", {}).is_empty():
			_draw_thumbnail_background(canvas, background, camera, scale, screen_offset, opacity, zoom, white)
		else:
			_draw_visual(canvas, background.row, camera, scale, screen_offset, opacity, background.gray, zoom,
				white, background.get("warm", false))
	var ids: Array = picture.layers.keys()
	ids.sort()
	# Picture layers, then the standing sprites, then the effects (the emotion marks) over them.
	var stands: Dictionary = picture.get("stands", {})
	ids.sort_custom(func(a: int, b: int) -> bool:
		var effect_a: bool = not _below_stands(picture.layers[a])
		var effect_b: bool = not _below_stands(picture.layers[b])
		return effect_b if effect_a != effect_b else a < b)
	var stands_drawn := stands.is_empty()
	for id: int in ids:
		var layer: Dictionary = picture.layers[id]
		if not stands_drawn and not _below_stands(layer):
			_draw_stands(canvas, stands, base, screen_offset + world_offset(picture), opacity)
			stands_drawn = true
		var offset: Vector2 = Vector2(layer.x, layer.y) + offsets.get(id, Vector2.ZERO) + screen_offset
		var alpha: float = layer.alpha * opacity
		var scale := Vector2(layer.scale_x, layer.scale_y)
		if layer.get("mirror_x", false):
			scale.x = -scale.x
		if layer.get("mirror_y", false):
			scale.y = -scale.y
		if layer.kind == "cg":
			canvas.draw_set_transform_matrix(full)
			var warm: bool = layer.get("warm", false)
			_draw_visual(canvas, layer.row, Vector2.ZERO, scale, offset, alpha, warm, zoom, 0.0, warm)
			continue
		if layer.kind == "movie":
			_draw_movie(canvas, id, layer, full, offset, alpha, scale, thumbnail)
			continue
		if layer.kind == "object":
			if not layer.mask: # a mask is drawn by nobody: the plane view shows its plane through it
				var texture := _object_texture(layer, canvas)
				if texture != null:
					# A picture is flipped about its own middle, so it stays where it was.
					var size := texture.get_size() * scale.abs()
					var pivot := offset + Vector2(size.x if scale.x < 0.0 else 0.0, size.y if scale.y < 0.0 else 0.0)
					canvas.draw_set_transform_matrix(full * Transform2D(deg_to_rad(layer.angle), scale, 0.0, pivot))
					canvas.draw_texture(texture, Vector2.ZERO, Color(1, 1, 1, alpha))
					if FidelityTrace.enabled and alpha > 0.0:
						FidelityTrace.record("draw_submitted", str(layer.name), {"type": "object"}, true)
			continue
		# Effects are placed in the camera's world; the exclamation mark shows it on a shifted picture.
		if not layer.get("screen", false):
			offset += world_offset(picture)
		var sprite: SpritePages = _sprite(layer.name)
		if sprite != null:
			var shown: int = sprite.cell_page(layer.page, layer.cell) if layer.has("cell") \
				else sprite.page_at(layer.page, layer.get("age", -1.0))
			for image: String in sprite.page_images(shown):
				sprite.set_texture(image, _fetch(_sheet(image), canvas))
			if layer.has("wave") and layer.wave.amplitude > 0 and layer.angle == 0.0 \
					and scale.x > 0.0 and scale.y > 0.0 and sprite.regions(shown).size() == 1:
				# Native raster works on the 1920×1080 stage, after the object and camera,
				# but before the viewport transform. Sprite scale uses 8.8 fixed point.
				var native_scale := (scale * 256.0).floor() / 256.0
				var logical := Transform2D(0.0, Vector2.ONE * zoom, 0.0, SCREEN / 2.0 * (1.0 - zoom)) \
					* Transform2D(0.0, native_scale, 0.0, offset)
				canvas.draw_set_transform_matrix(full)
				sprite.draw_page_native_raster(canvas, shown, logical, alpha, layer.wave, int(SCREEN.y))
			else:
				canvas.draw_set_transform_matrix(base * Transform2D(deg_to_rad(layer.angle), scale, 0.0, offset))
				if layer.has("wave"):
					sprite.draw_page_waved(canvas, shown, Vector2.ZERO, alpha, layer.wave)
				else:
					sprite.draw_page(canvas, shown, Vector2.ZERO, alpha)
			sprite.clear_textures()
	if not stands_drawn:
		_draw_stands(canvas, stands, base, screen_offset + world_offset(picture), opacity)
	_draw_marks(canvas, picture, base, screen_offset + world_offset(picture), opacity)
	canvas.draw_set_transform_matrix(full)
	var cover: float = picture.get("fade", 0.0)
	if cover > 0.0:
		canvas.draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(Color.BLACK, cover * opacity))
	var glare: float = picture.get("flash", 0.0)
	if glare > 0.0:
		canvas.draw_rect(Rect2(Vector2.ZERO, SCREEN), Color(Color.WHITE, minf(glare, 1.0) * opacity))
	canvas.draw_set_transform_matrix(outer)
	_movies.prune(canvas, picture.layers)


static func _below_stands(layer: Dictionary) -> bool:
	return layer.kind == "cg" or layer.get("behind_sprites", false)


func _object_texture(layer: Dictionary, canvas: CanvasItem) -> Texture2D:
	if not layer.get("packed_texture", false):
		return _fetch(_object_image(layer.name), canvas)
	# Imported textures are Godot resources, not decoded original PNGs.
	# Keep exactly what the canvas uses; release with other stage textures.
	var texture := ResourceLoader.get_cached_ref(layer.name) as Texture2D
	if texture == null:
		texture = ResourceLoader.load(layer.name, "Texture2D") as Texture2D
	if texture != null:
		_hold(texture, canvas)
	return texture


## The picture file of a plane's mask object (alpha is what shows), or null.
func mask_of(plane: Dictionary, canvas: CanvasItem) -> Dictionary:
	for layer: Dictionary in plane.layers.values():
		if layer.kind == "object" and layer.mask:
			var texture := _fetch(_object_image(layer.name), canvas)
			return {"texture": texture, "alpha": layer.alpha, "x": layer.x, "y": layer.y} if texture != null else {}
	return {}


## A movie object: placed on the screen, not in the camera's world. NMV rows are stored bottom-up, so
## the transform turns the picture over; a render scale of 200 shows the file at twice its size.
func _draw_movie(canvas: CanvasItem, slot: int, layer: Dictionary, full: Transform2D, offset: Vector2, alpha: float,
		scale: Vector2, thumbnail := false) -> void:
	if thumbnail and alpha <= 0.0:
		return
	var texture := _movies.texture(canvas, layer, slot, thumbnail)
	# A full-screen clip owns its fill only when it can actually paint the still.
	# During thumbnail decoding keep the underlying scene instead of a white card.
	if layer.get("full", false) and (not thumbnail or texture != null):
		var tint: Array = layer.color
		canvas.draw_set_transform_matrix(full)
		canvas.draw_rect(Rect2(Vector2.ZERO, SCREEN), Color8(tint[0], tint[1], tint[2], 255))
	if texture == null:
		return
	canvas.draw_set_transform_matrix(full * Transform2D(deg_to_rad(layer.angle), scale, 0.0, offset))
	var size := Vector2(layer.w, layer.h) * float(layer.scale) / 100.0
	if FidelityTrace.enabled and alpha > 0.0 and size.x > 0.0 and size.y > 0.0:
		FidelityTrace.record("draw_submitted", str(layer.name), {"type": "movie", "slot": slot}, true)
	if layer.media == "nmv":
		canvas.draw_set_transform_matrix(full * Transform2D(deg_to_rad(layer.angle), scale, 0.0, offset)
			* Transform2D(0.0, Vector2(1.0, -1.0), 0.0, Vector2(0.0, size.y)))
		canvas.draw_texture_rect(texture, Rect2(Vector2.ZERO, size), false, Color(1, 1, 1, alpha))
	else:
		# The software output resamples into its negotiated image dimensions (e.g. 544×834
		# for a 544×804 movie); its extra rows contain picture, not trailing pitch padding.
		canvas.draw_texture_rect(texture, Rect2(Vector2.ZERO, size), false, Color(1, 1, 1, alpha))


func _draw_stands(canvas: CanvasItem, stands: Dictionary, base: Transform2D, offset: Vector2, opacity: float) -> void:
	if _stand_view.setup(_root, cache().working_images):
		_stand_view.draw(canvas, stands, base, offset, opacity, _fetch.bind(canvas))


## How far the camera has moved what stands in front of the background.
static func world_offset(picture: Dictionary) -> Vector2:
	var background: Variant = picture.get("background")
	return -Vector2(background.x, background.y) if background != null else Vector2.ZERO


## A background's zoom as the engine keeps it: in 256ths, rounded down (measured: 105 % shows 268/256).
static func zoom_factor(percent: float) -> float:
	return floorf(percent * 256.0 / 100.0) / 256.0


## The region seen under a screen zoom: the same centre, 1 / zoom as large.
static func zoomed_out(seen: Rect2, zoom: float) -> Rect2:
	var size := seen.size / zoom
	return Rect2(seen.get_center() - size / 2.0, size)


## A transition's rule image (system/ruleNN.fil: width, height, one grey byte per pixel).
func rule(number: int) -> Texture2D:
	if not _rules.has(number):
		var path := _root.path_join("system/rule%02d.fil" % number)
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() < 8 or bytes.size() != 8 + bytes.decode_u32(0) * bytes.decode_u32(4):
			push_error("Not a rule image: " + path)
			return null
		_rules[number] = ImageTexture.create_from_image(Image.create_from_data(
			bytes.decode_u32(0), bytes.decode_u32(4), false, Image.FORMAT_L8, bytes.slice(8)))
	return _rules[number]


## The region of a row's image that a camera sees, in image pixels.
func crop(row: int, camera: Vector2, zoom: Vector2) -> Rect2:
	var view := _view(row)
	if view.is_empty() or view.key.is_empty() or zoom.x <= 0.0 or zoom.y <= 0.0:
		return Rect2()
	var centre: Vector2 = view.size / 2.0
	var origin: Vector2 = view.origin
	var travel: Vector2 = view.travel
	return Rect2(centre + (origin + camera * travel - centre) / zoom, SCREEN / zoom)


## Draws one visual row, seen by a camera, onto the 1920x1080 screen.
func _draw_visual(canvas: CanvasItem, row: int, camera: Vector2, zoom: Vector2, offset: Vector2,
		opacity: float, gray := false, screen_zoom := 1.0, white := 0.0, warm := false) -> void:
	var seen := _visual_area(row, camera, zoom, offset, screen_zoom)
	if not seen.has_area():
		return
	var view := _view(row)
	var texture := _fetch(_view_need(view, gray), canvas)
	if texture != null:
		if FidelityTrace.enabled and opacity > 0.0:
			FidelityTrace.record("draw_submitted", "visual.dat:%d" % row, {"type": "visual"}, true)
		var tint: Color = WARM_LUMA if warm else view.tint
		_draw_cropped(canvas, texture, seen, Color(tint, opacity), white)


func _visual_area(row: int, camera: Vector2, zoom: Vector2, offset: Vector2, screen_zoom: float) -> Rect2:
	var seen := crop(row, camera, zoom)
	if not seen.has_area():
		return seen
	seen.position -= offset / zoom
	return zoomed_out(seen, screen_zoom)


func _draw_thumbnail_background(canvas: CanvasItem, background: Dictionary, camera: Vector2, scale: Vector2,
		offset: Vector2, opacity: float, screen_zoom: float, white: float) -> void:
	var area := _visual_area(background.row, camera, scale, offset, screen_zoom)
	if not area.has_area():
		return
	var view := _view(background.row)
	var need := _thumbnail_need(view, background.gray, area)
	var texture := _fetch(need, canvas)
	if texture != null:
		area.position -= Vector2(need[2])
		var tint: Color = WARM_LUMA if background.get("warm", false) else view.tint
		_draw_cropped(canvas, texture, area, Color(tint, opacity), white)


## Draws the part of a texture which falls inside `area`, given in the texture's pixels.
func _draw_cropped(canvas: CanvasItem, texture: Texture2D, area: Rect2, tint: Color, white := 0.0) -> void:
	var region := Rect2(Vector2.ZERO, texture.get_size()).intersection(area)
	if not region.has_area():
		return
	var scale := SCREEN / area.size
	var destination := Rect2((region.position - area.position) * scale, region.size * scale)
	if white <= 0.0:
		canvas.draw_texture_rect_region(texture, destination, region, tint)
		return
	# The story's FlashVisual targets opaque visual row 412. Composite its white mix over just
	# the cropped background. The opacity correction keeps this exact when that picture is fading.
	var white_alpha := white * tint.a
	if white_alpha < 1.0:
		canvas.draw_texture_rect_region(texture, destination, region,
			Color(tint, (tint.a - white_alpha) / (1.0 - white_alpha)))
	canvas.draw_rect(destination, Color(Color.WHITE, white_alpha))


func _view(row: int) -> Dictionary:
	if _views.has(row):
		return _views[row]
	if row < 0 or row >= _rows.size():
		push_error("visual.dat has no row %d" % row)
		return {}
	var data: Array = _rows[row]
	var base := str(data[8]).to_lower()
	var overlay := str(data[9]).to_lower()
	var size := Vector2.ZERO
	var paths: Array = []
	if not base.is_empty():
		for name: String in [base, overlay]:
			if name.is_empty():
				continue
			var path := "visual/" + name
			if not ImageSource.has(path):
				push_error("Missing visual: " + name)
				return {}
			paths.append(path)
		size = Vector2(ImageSource.size(paths[0]))
	_views[row] = {"paths": paths, "at": Vector2i(data[10], data[11]), "size": size,
		"key": "" if base.is_empty() else "view:%s+%s@%d,%d" % [base, overlay, data[10], data[11]],
		"origin": Vector2(data[3], data[4]), "travel": Vector2(data[5], data[6]) / 100.0,
		"tint": Color8(data[0], data[1], data[2])}
	return _views[row]


func _need_view(wanted: Array, row: int, gray: bool) -> void:
	var view := _view(row)
	if not view.is_empty() and not view.key.is_empty():
		wanted.append(_view_need(view, gray))


func _view_need(view: Dictionary, gray: bool) -> Array:
	return [view.key + (":gray" if gray else ""), _compose.bind(view.paths, view.at, gray)]


## Integer crop with a one-texel filtering margin. Keep original texels and camera coordinates.
## The case is useful only for a large background when the card can discard at least a quarter.
func _thumbnail_need(view: Dictionary, gray: bool, area: Rect2) -> Array:
	var full := _view_need(view, gray)
	var whole := Rect2(Vector2.ZERO, view.size)
	var seen := whole.intersection(area)
	var first := (seen.position.floor() - Vector2.ONE).clamp(Vector2.ZERO, view.size)
	var last := (seen.end.ceil() + Vector2.ONE).clamp(Vector2.ZERO, view.size)
	var region := Rect2i(Vector2i(first), Vector2i(last - first))
	if whole.get_area() < LARGE_BACKGROUND_PIXELS or not seen.has_area() \
			or region.get_area() * 4 >= whole.get_area() * 3 or cache().has(full[0]):
		return [full[0], full[1], Vector2i.ZERO]
	var key := "%s:card:%d,%d,%d,%d" % [full[0], region.position.x, region.position.y, region.size.x, region.size.y]
	var build := _compose_crop.bind(view.paths, view.at, gray, region)
	return [key, build, region.position]


static func _compose_crop(paths: Array, at: Vector2i, gray: bool, region: Rect2i) -> Image:
	var image := _compose(paths, at, false)
	if image == null:
		return null
	var part := image.get_region(region)
	return _grayscale(part) if gray else part


## A row's picture. Its overlay is composed into it once: drawn separately, filtering leaves outlines.
## Runs on a worker thread.
static func _compose(paths: Array, at: Vector2i, gray: bool) -> Image:
	var image := ImageSource.image(paths[0])
	if image == null:
		return null
	if paths.size() > 1:
		var top := ImageSource.image(paths[1])
		if top == null:
			return null
		image.convert(Image.FORMAT_RGBA8)
		top.convert(Image.FORMAT_RGBA8)
		image.blend_rect(top, Rect2i(Vector2i.ZERO, top.get_size()), at)
	return _grayscale(image) if gray else image


## The original's black and white uses the BT.601 luma weights (fitted on its own frame).
static func _grayscale(image: Image) -> Image:
	image.convert(Image.FORMAT_RGBA8)
	var data := image.get_data()
	for index in range(0, data.size(), 4):
		var luma := (data[index] * 299 + data[index + 1] * 587 + data[index + 2] * 114 + 500) / 1000
		data[index] = luma
		data[index + 1] = luma
		data[index + 2] = luma
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, data)


func _sheet(image: String) -> Array:
	var path := "system/" + image.to_lower()
	return ["sheet:" + image.to_lower(), _compose.bind([path], Vector2i.ZERO, false)]


## SetObject names files in the game's VFS. The installed images it uses come from System or Visual.
func _object_image(image: String) -> Array:
	var name := image.to_lower()
	if not _object_images.has(name):
		var visual := "visual/" + name
		_object_images[name] = _sheet(name)
		if not ImageSource.has("system/" + name) and ImageSource.has(visual):
			_object_images[name] = ["object:" + visual, _compose.bind([visual], Vector2i.ZERO, false)]
	return _object_images[name]


## The texture for a [key, build] pair, built here and now if nothing asked for it in time.
func _fetch(need: Array, canvas: CanvasItem) -> Texture2D:
	var texture := cache().load_now(need[0], need[1])
	if FidelityTrace.enabled:
		FidelityTrace.record("texture_ready" if texture != null else "texture_unavailable", str(need[0]), {}, true)
	if texture != null:
		_hold(texture, canvas)
	return texture


func _hold(texture: Texture2D, canvas: CanvasItem) -> void:
	var id := canvas.get_instance_id()
	var frame := Engine.get_process_frames()
	if not _held.has(id) or _held[id].frame != frame:
		_held[id] = {"frame": frame, "textures": []}
	_held[id].textures.append(texture)


## A sprite sheet's pages and pieces; its pictures come from the cache when it is drawn.
## The object groups' marks, over everything else of the stage.
func _draw_marks(canvas: CanvasItem, picture: Dictionary, base: Transform2D, offset: Vector2, opacity: float) -> void:
	for mark: Dictionary in picture.get("groups", []):
		var sprite: SpritePages = _sprite(mark.name)
		if sprite == null or mark.alpha <= 0.0:
			continue
		var shown := sprite.page_at(mark.page, float(mark.age))
		for image: String in sprite.page_images(shown):
			sprite.set_texture(image, _fetch(_sheet(image), canvas))
		canvas.draw_set_transform_matrix(base * Transform2D(deg_to_rad(mark.angle),
			Vector2(mark.scale_x, mark.scale_y), 0.0, offset + Vector2(mark.x, mark.y)))
		sprite.draw_page(canvas, shown, Vector2.ZERO, mark.alpha * opacity)
		sprite.clear_textures()


func _sprite(name: String) -> SpritePages:
	if not _sprites.has(name):
		var sprite := SpritePages.new()
		if not sprite.open(_root.path_join("system/" + name)):
			push_error("Missing sprite: " + name)
			return null
		for image: String in sprite.image_names():
			if not ImageSource.has("system/" + image.to_lower()):
				push_error("Missing sprite image: " + image)
				return null
		_sprites[name] = sprite
	return _sprites[name]
