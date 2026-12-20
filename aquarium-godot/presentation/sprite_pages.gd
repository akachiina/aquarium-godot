extends RefCounted
## Data-only bridge from SPM pages to Godot rectangles and textures.

const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
const Reader := preload("res://presentation/spm_reader.gd")

var _source := ""
var _pages: Array
var _images: Array
var _sequences: Array
var _timings: Array = [] # per sequence, how many engine frames each of its frames lasts
var _textures := {}
var _page_images := {}
var _sequence_images := {}


func open(path: String) -> bool:
	var model := Reader.new().read(path)
	if not model.get("ok", false):
		return false
	_page_images.clear()
	_sequence_images.clear()
	_source = path.get_file().to_lower()
	_pages = model.pages
	_images = model.images
	_sequences = model.sequences
	_timings = model.sequence_records.map(func(record: Dictionary) -> Array:
		return record.frames.map(func(frame: Dictionary) -> float: return frame.timing))
	_textures.clear()
	return not _pages.is_empty()


func save_catalog(path: String) -> bool:
	var temporary := "%s.%d.partial" % [path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null or not file.store_string(JSON.stringify({"pages": _pages, "images": _images})):
		return false
	file.close()
	return DirAccess.rename_absolute(temporary, path) == OK


func open_catalog(path: String) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var opened := open_model(JSON.parse_string(FileAccess.get_file_as_string(path)))
	if opened:
		_source = path.get_file().to_lower()
	return opened


## The same data as a catalog file, already parsed (the installer builds its own before there is a game).
func open_model(model: Variant) -> bool:
	if not model is Dictionary or not model.get("pages") is Array or not model.get("images") is Array:
		return false
	_source = ""
	_pages = model.pages
	_images = model.images
	_page_images.clear()
	_sequence_images.clear()
	_timings.clear()
	_sequences = model.get("sequences", [])
	_textures.clear()
	return not _pages.is_empty()


func set_texture(filename: String, texture: Texture2D) -> void:
	_textures[filename.to_lower()] = texture


## Draw commands on the stage keep their own texture handles. Do not keep an old
## animation's atlases alive after the owning cache evicts them.
func clear_textures() -> void:
	_textures.clear()


func image_names() -> Array:
	return _images


## A catalog can contain both languages or several unrelated objects. Keep the pixel
## dependencies of a page/animation distinct from the inventory of the whole catalog.
func page_images(page: int) -> Array:
	if not _page_images.has(page):
		var found: Array = []
		for region: Dictionary in regions(page):
			var index := int(region.image_index)
			if index >= 0 and index < _images.size() and not found.has(_images[index]):
				found.append(_images[index])
		_page_images[page] = found
	return _page_images[page]


func sequence_images(sequence: int) -> Array:
	if not _sequence_images.has(sequence):
		var found: Array = []
		if sequence >= 0 and sequence < _sequences.size():
			for page: int in _sequences[sequence]:
				for image: String in page_images(page):
					if not found.has(image):
						found.append(image)
		_sequence_images[sequence] = found
	return _sequence_images[sequence]


func first_page(sequence: int) -> int:
	if sequence < 0 or sequence >= _sequences.size() or _sequences[sequence].is_empty():
		return -1
	return int(_sequences[sequence][0])


## The page a sequence shows `age` engine frames after it began; negative for one at rest.
func page_at(sequence: int, age: float) -> int:
	if sequence < 0 or sequence >= _timings.size() or _timings[sequence].is_empty():
		return first_page(sequence)
	return int(_sequences[sequence][frame_at(_timings[sequence], age)])


## Some native callers count the ending tick of each SPM cell as well as the starting tick.
func inclusive_timings(sequence: int) -> Array:
	if sequence < 0 or sequence >= _timings.size():
		return []
	return _timings[sequence].map(func(timing: float) -> float: return float(maxi(0, int(timing)) + 1))


## The page of one fixed entry of a sequence (SetSpriteObject); -1 when there is none.
func cell_page(sequence: int, cell: int) -> int:
	if sequence < 0 or sequence >= _sequences.size() or cell < 0 or cell >= _sequences[sequence].size():
		return -1
	return int(_sequences[sequence][cell])


## Which frame of a repeating sequence is up at `age`. At rest it is the last one, the one the
## blinking marks settle on.
static func frame_at(timings: Array, age: float) -> int:
	var total: float = timings.reduce(func(sum: float, timing: float) -> float: return sum + timing, 0.0)
	if age < 0.0 or total <= 0.0:
		return timings.size() - 1
	var left := fmod(age, total)
	for index in timings.size() - 1:
		left -= timings[index]
		if left < 0.0:
			return index
	return timings.size() - 1


func regions(index: int) -> Array:
	if index < 0 or index >= _pages.size():
		return []
	return _pages[index].chips


func bounds(index: int) -> Rect2:
	var result := Rect2()
	for region: Dictionary in regions(index):
		var destination := _rect(region.dst_rect)
		result = destination if not result.has_area() else result.merge(destination)
	return result


func region_texture(index: int) -> AtlasTexture:
	var chips := regions(index)
	if chips.is_empty():
		return null
	var chip: Dictionary = chips[0]
	var texture: Texture2D = _textures.get(str(_images[int(chip.image_index)]).to_lower())
	if texture == null:
		return null
	var region := AtlasTexture.new()
	region.atlas = texture
	region.region = _rect(chip.src_rect)
	return region


func draw_page(canvas: CanvasItem, index: int, offset: Vector2, alpha: float, tint := Color.WHITE) -> void:
	tint.a *= alpha
	for region: Dictionary in regions(index):
		var image_index := int(region.image_index)
		if image_index < 0 or image_index >= _images.size():
			continue
		var texture: Texture2D = _textures.get(str(_images[image_index]).to_lower())
		if texture == null:
			continue
		var destination := _rect(region.dst_rect)
		destination.position += offset
		canvas.draw_texture_rect_region(
			texture, destination, _rect(region.src_rect), tint
		)
		if FidelityTrace.enabled and tint.a > 0.0 and destination.has_area():
			FidelityTrace.record("draw_submitted", str(_images[image_index]).to_lower(),
				{"spm": _source, "page": index}, true)


## The page with every line moved sideways: line y by wave.amplitude * sin of
## (y * wave.frequency * 8 + wave.clock) / 65536 turns (the original's raster scroll).
func draw_page_waved(canvas: CanvasItem, index: int, offset: Vector2, alpha: float, wave: Dictionary) -> void:
	if wave.amplitude <= 0:
		draw_page(canvas, index, offset, alpha)
		return
	var tint := Color(1, 1, 1, alpha)
	for region: Dictionary in regions(index):
		var image_index := int(region.image_index)
		if image_index < 0 or image_index >= _images.size():
			continue
		var texture: Texture2D = _textures.get(str(_images[image_index]).to_lower())
		if texture == null:
			continue
		var destination := _rect(region.dst_rect)
		var source := _rect(region.src_rect)
		var step := source.size.y / destination.size.y
		for line in int(destination.size.y):
			var turn: float = ((destination.position.y + line) * wave.frequency * 8.0 + wave.clock) / 65536.0
			var shift: float = wave.amplitude * sin(TAU * turn)
			canvas.draw_texture_rect_region(texture,
				Rect2(destination.position + offset + Vector2(shift, line), Vector2(destination.size.x, 1.0)),
				Rect2(source.position + Vector2(0.0, line * step), Vector2(source.size.x, step)), tint)


## Native scaled RasterX (0x7cc8a0): the object supplies a single already-transformed
## page. The caller's draw transform here is only the final viewport presentation.
func draw_page_native_raster(canvas: CanvasItem, index: int, logical: Transform2D,
		alpha: float, wave: Dictionary, screen_height: int) -> void:
	var chip: Dictionary = regions(index)[0]
	var texture: Texture2D = _textures.get(str(_images[int(chip.image_index)]).to_lower())
	if texture == null:
		return
	var source := _rect(chip.src_rect)
	var baked := logical * _rect(chip.dst_rect)
	var width := int(baked.size.x)
	var height := int(baked.size.y)
	if width <= 0 or height <= 0:
		return
	var top := int(baked.position.y)
	var src_top := int(source.position.y)
	var src_height := int(source.size.y)
	var phase := int(wave.clock)
	var frequency := int(wave.frequency) * 8
	var amplitude := int(wave.amplitude)
	var tint := Color(1, 1, 1, alpha)
	for y in range(maxi(0, top), mini(screen_height, int(baked.end.y))):
		# Clipping the strip to the screen doesn't reset the source row accumulator.
		var source_y := src_top + (y - top) * src_height / height
		if source_y >= src_top + src_height:
			break
		var turn := TAU * ((phase + frequency * y) & 0xFFFF) / 65536.0
		var shift := -((amplitude * int(1024.0 * sin(turn)) + 512) >> 10)
		canvas.draw_texture_rect_region(texture,
			Rect2(baked.position.x + shift, y, width, 1.0),
			Rect2(source.position.x, source_y, source.size.x, 1.0), tint)


static func _rect(values: Array) -> Rect2:
	return Rect2(float(values[0]), float(values[1]), float(values[2]), float(values[3]))
