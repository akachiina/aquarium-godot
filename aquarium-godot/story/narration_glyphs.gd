extends RefCounted
## Caches the PC-style square outline and dark interior as one glyph image.

const Limits := preload("res://presentation/resource_limits.gd")
const OUTLINE_RADIUS := 2
const NARRATION_INK := Color(0.12, 0.12, 0.12)

var _font: FontFile
var _size: Vector2i
var _glyphs := {}
var _ramps := {} # ink -> the shade of each coverage
var _used := {} # [ink, codepoint], least recently used first


func _init(font: FontFile, height: int) -> void:
	_font = font
	_font.oversampling = 1.0
	_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	_size = Vector2i(height, 0)


## Whether every glyph of `text` is there to be drawn.
func has_all(text: String, ink := NARRATION_INK) -> bool:
	var palette: Dictionary = _glyphs.get(ink, {})
	for character in text:
		if character != " " and character != "\n" and not palette.has(character.unicode_at(0)):
			return false
	return true


## Rasterizes the glyphs of `text`. With `until` (Time.get_ticks_usec) it stops there; true when done.
func prepare(text: String, ink := NARRATION_INK, until := 0) -> bool:
	if not _glyphs.has(ink):
		_glyphs[ink] = {}
	var palette: Dictionary = _glyphs[ink]
	var done := true
	for character in text:
		var codepoint := character.unicode_at(0)
		if character == " " or character == "\n":
			continue
		var made := not palette.has(codepoint)
		if made:
			palette[codepoint] = _rasterize(codepoint, ink)
		_touch(ink, codepoint)
		if made and until > 0 and Time.get_ticks_usec() >= until:
			done = false
			break
	_trim()
	return done


## How many letters are kept.
func size() -> int:
	return _used.size()


func draw(canvas: CanvasItem, character: int, baseline: Vector2, alpha: float, ink: Color) -> void:
	if not _glyphs.get(ink, {}).has(character):
		prepare(String.chr(character), ink)
	_touch(ink, character)
	var glyph: Dictionary = _glyphs[ink][character]
	if not glyph.is_empty():
		canvas.draw_texture(glyph.texture, baseline + glyph.offset, Color(1, 1, 1, alpha))


func _touch(ink: Color, codepoint: int) -> void:
	var key := [ink, codepoint]
	_used.erase(key)
	_used[key] = true


func _trim() -> void:
	while _used.size() > Limits.GLYPHS:
		for oldest: Array in _used: # the first, without listing them all
			_used.erase(oldest)
			_glyphs[oldest[0]].erase(oldest[1])
			break


func _rasterize(character: int, ink: Color) -> Dictionary:
	var server := TextServerManager.get_primary_interface()
	var rid := _font.get_rids()[0]
	var index := server.font_get_glyph_index(rid, _size.x, character, 0)
	server.font_render_glyph(rid, _size, index)
	var texture_index := server.font_get_glyph_texture_idx(rid, _size, index)
	if texture_index < 0:
		return {}
	var atlas := server.font_get_texture_image(rid, _size, texture_index)
	var region := Rect2i(server.font_get_glyph_uv_rect(rid, _size, index))
	var padding := Vector2i.ONE * OUTLINE_RADIUS
	var mask_size := region.size + padding * 2
	var mask := Image.create_empty(mask_size.x, mask_size.y, false, atlas.get_format())
	mask.blit_rect(atlas, region, padding)
	var image := _outlined(mask, ink)
	return {
		"texture": ImageTexture.create_from_image(image),
		"offset": server.font_get_glyph_offset(rid, _size, index) - Vector2(padding),
	}


## The glyph's coverage painted in `ink`, over a white square outline: each pixel is as opaque as the
## most opaque one within the radius. Worked on bytes, and the square's maximum in two passes: pixel by
## pixel this was the longest thing an advance did.
func _outlined(mask: Image, ink: Color) -> Image:
	mask.convert(Image.FORMAT_RGBA8)
	var width := mask.get_width()
	var height := mask.get_height()
	var source := mask.get_data()
	var cover := PackedByteArray()
	cover.resize(width * height)
	for index in width * height:
		cover[index] = source[index * 4 + 3]
	var across := PackedByteArray()
	across.resize(width * height)
	for y in height:
		var row := y * width
		for x in width:
			var most := 0
			for sx in range(maxi(0, x - OUTLINE_RADIUS), mini(width, x + OUTLINE_RADIUS + 1)):
				most = maxi(most, cover[row + sx])
			across[row + x] = most
	var shades := _shades(ink)
	var painted := PackedByteArray()
	painted.resize(width * height * 4)
	for y in height:
		for x in width:
			var most := 0
			for sy in range(maxi(0, y - OUTLINE_RADIUS), mini(height, y + OUTLINE_RADIUS + 1)):
				most = maxi(most, across[sy * width + x])
			if most == 0:
				continue
			var at := (y * width + x) * 4
			var shade := cover[y * width + x] * 3
			painted[at] = shades[shade]
			painted[at + 1] = shades[shade + 1]
			painted[at + 2] = shades[shade + 2]
			painted[at + 3] = most
	return Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, painted)


## White to `ink` by coverage, as the engine itself rounds a colour into a pixel.
func _shades(ink: Color) -> PackedByteArray:
	if not _ramps.has(ink):
		var ramp := Image.create_empty(256, 1, false, Image.FORMAT_RGB8)
		for covered in 256:
			ramp.set_pixel(covered, 0, Color.WHITE.lerp(ink, covered / 255.0))
		_ramps[ink] = ramp.get_data()
	return _ramps[ink]
