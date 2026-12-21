extends RefCounted
## Rasterizes TITLE captions from the two OFL fonts used by the baked MOD art.
## This is a bounded, one-time CPU render, not a shader or viewport per button.

const Art := preload("res://installation/ui/installer_art.gd")
const HEIGHT := 124
const TOP := 30
const SUBTITLE_TOP := 75
const RIGHT_PAD := 26
const MAX_WIDTH := 512
const MAX_CHARS := 96
const CACHE_LIMIT := 24
const RASTER_SIZE := 80
const NORMAL := Color8(245, 135, 170)
const HIGHLIGHT := Color8(85, 180, 231)

static var _latin: FontVariation
static var _subtitle: FontVariation
static var _cache: Dictionary = {}


static func build(caption: String, subtitle: String, width: int) -> Array[ImageTexture]:
	var canvas_width := clampi(width, 2 * RIGHT_PAD + 1, MAX_WIDTH)
	caption = caption.left(MAX_CHARS + 1)
	subtitle = subtitle.left(MAX_CHARS + 1)
	var key := [caption, subtitle, canvas_width]
	if _cache.has(key):
		return _cache[key]
	var room := canvas_width - 2 * RIGHT_PAD
	var main := _fitted(caption, false, room)
	var sub := _fitted(subtitle, true, room)
	if main == null and sub == null:
		return []
	var widest := maxi(main.get_width() if main != null else 0, sub.get_width() if sub != null else 0)
	var extent := Vector2i(widest + 2 * RIGHT_PAD, HEIGHT if sub != null else 86)
	var ink := Image.create_empty(extent.x, extent.y, false, Image.FORMAT_L8)
	_paste(ink, main, TOP)
	_paste(ink, sub, SUBTITLE_TOP)
	var base := ink.get_data()
	# The reference combines a thin white rim and a much wider, softer bloom.
	# Three inexpensive box passes approximate the reference Gaussian.
	var rim := _box(_spread(base, extent, 1), extent, 1)
	var bloom := _spread(base, extent, 7)
	for radius: int in [6, 6, 7]:
		bloom = _box(bloom, extent, radius)
	var colors := [NORMAL, HIGHLIGHT]
	var layers: Array[PackedByteArray] = [PackedByteArray(), PackedByteArray()]
	for layer in 2:
		layers[layer].resize(base.size() * 4)
		# White transparent texels keep the white fringe under linear filtering.
		layers[layer].fill(255)
	for i in base.size():
		var glyph := base[i]
		var halo := 255 - (255 - rim[i]) * (255 - bloom[i]) / 255
		var alpha := glyph + halo * (255 - glyph) / 255
		var pixel := i * 4
		layers[0][pixel + 3] = alpha
		layers[1][pixel + 3] = alpha
		if glyph == 0:
			continue
		var pale := (alpha - glyph) * 255
		for layer in 2:
			var color: Color = colors[layer]
			layers[layer][pixel] = (color.r8 * glyph + pale) / alpha
			layers[layer][pixel + 1] = (color.g8 * glyph + pale) / alpha
			layers[layer][pixel + 2] = (color.b8 * glyph + pale) / alpha
	var result: Array[ImageTexture] = []
	for rgba: PackedByteArray in layers:
		result.append(ImageTexture.create_from_image(
			Image.create_from_data(extent.x, extent.y, false, Image.FORMAT_RGBA8, rgba)))
	if _cache.size() >= CACHE_LIMIT:
		_cache.erase(_cache.keys()[0])
	_cache[key] = result
	return result


static func _face(small: bool) -> Font:
	if _latin == null:
		_latin = FontVariation.new()
		var japanese := Art.font("GenJyuuGothic-P-Heavy.ttf")
		var rounded := Art.font("MPLUSRounded1c-Black.ttf")
		_latin.base_font = Art.font("Fredoka.ttf")
		_latin.variation_opentype = {&"weight": 700}
		_latin.fallbacks = [japanese, rounded, ThemeDB.fallback_font]
		_subtitle = FontVariation.new()
		_subtitle.base_font = japanese
		_subtitle.fallbacks = [rounded, ThemeDB.fallback_font]
	return _subtitle if small else _latin


static func _fitted(raw: String, small: bool, room: int) -> Image:
	var text := raw.replace("\r", " ").replace("\n", " ").strip_edges()
	if text.is_empty():
		return null
	if text.length() > MAX_CHARS:
		text = text.left(MAX_CHARS).strip_edges() + "…"
	var face := _face(small)
	var target_height := 17 if small else 30
	var mask := _mask(text, face)
	if mask == null:
		mask = _mask("?", face)
	if mask == null:
		return null
	# Calibrate the two faces once against the reference ink aspect (MOD/モッド
	# are 99×30 / 54×17). Long labels then shrink uniformly, not horizontally.
	# Measure ink, not the advance box, so both right edges actually line up.
	var em_width := (1.175 if small else 1.132) * target_height
	var natural := mask.get_width() * em_width / mask.get_height()
	if natural * 0.75 > room:
		var end := maxi(0, floori(text.length() * room / (natural * 0.75)) - 1)
		var boundaries := TextServerManager.get_primary_interface().string_get_character_breaks(text, "")
		while natural * 0.75 > room:
			if not boundaries.is_empty():
				while end > 0 and not boundaries.has(end):
					end -= 1
			mask = _mask(text.left(end).strip_edges() + "…", face)
			if mask == null:
				return null
			natural = mask.get_width() * em_width / mask.get_height()
			if end == 0:
				break
			end = maxi(0, mini(end - 1, floori(end * room / (natural * 0.75))))
	var factor := minf(1.0, float(room) / maxf(1.0, natural))
	mask.resize(maxi(1, roundi(natural * factor)), maxi(1, roundi(target_height * factor)), Image.INTERPOLATE_LANCZOS)
	return mask


static func _mask(text: String, face: Font) -> Image:
	var server := TextServerManager.get_primary_interface()
	var line := TextLine.new()
	line.add_string(text, face, RASTER_SIZE)
	var glyphs := server.shaped_text_get_glyphs(line.get_rid())
	var pen := 0.0
	var parts: Array[Dictionary] = []
	var bounds := Rect2i()
	for glyph: Dictionary in glyphs:
		var rid: RID = glyph.font_rid
		var cache_size := Vector2i(glyph.font_size, 0)
		var index: int = glyph.index
		if not rid.is_valid() or index == 0:
			pen += glyph.advance * glyph.repeat
			continue
		server.font_render_glyph(rid, cache_size, index)
		var uv := Rect2i(server.font_get_glyph_uv_rect(rid, cache_size, index))
		var page_index := server.font_get_glyph_texture_idx(rid, cache_size, index)
		if page_index < 0 or not uv.has_area():
			pen += glyph.advance * glyph.repeat
			continue
		var page := server.font_get_texture_image(rid, cache_size, page_index)
		if page == null or not Rect2i(Vector2i.ZERO, page.get_size()).encloses(uv):
			pen += glyph.advance * glyph.repeat
			continue
		var offset := server.font_get_glyph_offset(rid, cache_size, index)
		var glyph_size := Vector2i(server.font_get_glyph_size(rid, cache_size, index).round())
		if glyph_size.x <= 0 or glyph_size.y <= 0:
			pen += glyph.advance * glyph.repeat
			continue
		for repeated: int in glyph.repeat:
			var origin := Vector2i((Vector2(pen, 0.0) + (glyph.offset as Vector2) + offset).round())
			var rect := Rect2i(origin, glyph_size)
			bounds = bounds.merge(rect) if bounds.has_area() else rect
			parts.append({"image": page, "uv": uv, "rect": rect})
			pen += glyph.advance
	if not bounds.has_area():
		return null
	var pixels := PackedByteArray()
	pixels.resize(bounds.size.x * bounds.size.y)
	for part: Dictionary in parts:
		var bitmap: Image = part.image.get_region(part.uv)
		bitmap.convert(Image.FORMAT_RGBA8)
		var rect: Rect2i = part.rect
		if bitmap.get_size() != rect.size:
			bitmap.resize(rect.size.x, rect.size.y, Image.INTERPOLATE_BILINEAR)
		var rgba := bitmap.get_data()
		var dst := rect.position - bounds.position
		for y in rect.size.y:
			for x in rect.size.x:
				var i := (dst.y + y) * bounds.size.x + dst.x + x
				var alpha := rgba[(y * rect.size.x + x) * 4 + 3]
				pixels[i] = maxi(pixels[i], alpha)
	var used := Rect2i()
	for y in bounds.size.y:
		for x in bounds.size.x:
			if pixels[y * bounds.size.x + x] == 0:
				continue
			var point := Rect2i(x, y, 1, 1)
			used = used.merge(point) if used.has_area() else point
	if not used.has_area():
		return null
	return Image.create_from_data(bounds.size.x, bounds.size.y, false, Image.FORMAT_L8, pixels).get_region(used)


static func _paste(canvas: Image, mask: Image, top: int) -> void:
	if mask == null:
		return
	canvas.blit_rect(mask, Rect2i(Vector2i.ZERO, mask.get_size()),
		Vector2i(canvas.get_width() - RIGHT_PAD - mask.get_width(), top))


static func _spread(data: PackedByteArray, extent: Vector2i, radius: int) -> PackedByteArray:
	var a := PackedByteArray()
	var b := PackedByteArray()
	a.resize(data.size())
	b.resize(data.size())
	# Only spread nonzero samples. Most of the canvas is transparent.
	for y in extent.y:
		for x in extent.x:
			var strength := data[y * extent.x + x]
			if strength == 0:
				continue
			for n in range(maxi(0, x - radius), mini(extent.x, x + radius + 1)):
				var index := y * extent.x + n
				a[index] = maxi(a[index], strength)
	for y in extent.y:
		for x in extent.x:
			var strength := a[y * extent.x + x]
			if strength == 0:
				continue
			for n in range(maxi(0, y - radius), mini(extent.y, y + radius + 1)):
				var index := n * extent.x + x
				b[index] = maxi(b[index], strength)
	return b


static func _box(data: PackedByteArray, extent: Vector2i, radius: int) -> PackedByteArray:
	var a := PackedByteArray()
	var b := PackedByteArray()
	a.resize(data.size())
	b.resize(data.size())
	var divisor := 2 * radius + 1
	for y in extent.y:
		var row := y * extent.x
		var total := 0
		for x in mini(radius, extent.x):
			total += data[row + x]
		for x in extent.x:
			if x + radius < extent.x:
				total += data[row + x + radius]
			a[row + x] = total / divisor
			if x >= radius:
				total -= data[row + x - radius]
	for x in extent.x:
		var total := 0
		for y in mini(radius, extent.y):
			total += a[y * extent.x + x]
		for y in extent.y:
			if y + radius < extent.y:
				total += a[(y + radius) * extent.x + x]
			b[y * extent.x + x] = total / divisor
			if y >= radius:
				total -= a[(y - radius) * extent.x + x]
	return b
