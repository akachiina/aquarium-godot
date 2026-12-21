extends RefCounted
## Caches the PC-style square outline and dark interior as one glyph image.

const Limits := preload("res://presentation/resource_limits.gd")
const OUTLINE_RADIUS := 2
# At reduced viewport sizes a one-pixel source outline can disappear on downsampling.
const READING_OUTLINE_RADIUS := 3
const NARRATION_INK := Color(0.12, 0.12, 0.12)
const GRADIENTS := [Vector2i.ZERO, Vector2i(128, 0), Vector2i(64, -64), Vector2i(0, -128)]
const WHITE_RGB := Vector3i(255, 255, 255)

var _font: FontFile
var _face: FontFile
var _size: Vector2i
var _weight := 0
var _gradient := Vector2i.ZERO
var _outline := OUTLINE_RADIUS
var _shadow := 0
var _reading_outline := Color.WHITE
var _reading_style := false
var _glyphs := {}
var _ramps := {} # ink -> the shade of each coverage
var _used := {} # [ink, codepoint], least recently used first


func _init(font: FontFile, height: int) -> void:
	_font = font
	_face = font
	_font.oversampling = 1.0
	_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	_size = Vector2i(height, 0)


## Keep the glyph cache object the same: lookahead holds it while the player changes the font.
func set_face(face: FontFile) -> void:
	var selected := face if face != null else _font
	if _face == selected:
		return
	_face = selected
	_face.oversampling = 1.0
	_face.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	_clear_glyphs()


## A platform font can cover only one alphabet; ask its own face, not a platform fallback.
func face_for(character: int, height: int) -> FontFile:
	if _face != _font and TextServerManager.get_primary_interface().font_get_glyph_index(
			_face.get_rids()[0], height, character, 0) > 0:
		return _face
	return _font


## Both the message window and the CONFIG sample use these original style rows.
func apply_style(settings: Object) -> void:
	set_weight(clampi(int(settings.value("text_bold", 269)) - 269, 0, 2))
	set_gradient(int(settings.value("text_gradient", 265)) - 265)
	set_halo(clampi(int(settings.value("text_outline", 274)) - 272, 0, 2),
		clampi(int(settings.value("text_shadow", 275)) - 275, 0, 2))


## Boldness changes only this cache's glyph masks, not the shared font or its metrics.
func set_weight(weight: int) -> void:
	if _weight == weight:
		return
	_weight = weight
	_clear_glyphs()


## Top and bottom RGB deltas, in the order of the CONFIG buttons (FUN_0067cc90).
func set_gradient(choice: int) -> void:
	var gradient: Vector2i = GRADIENTS[choice] if choice >= 0 and choice < GRADIENTS.size() else Vector2i.ZERO
	if _gradient == gradient:
		return
	_gradient = gradient
	_clear_glyphs()


func set_halo(outline: int, shadow: int) -> void:
	if _outline == outline and _shadow == shadow:
		return
	_outline = outline
	_shadow = shadow
	_clear_glyphs()


func set_reading_style(enabled: bool, outline_color: Color) -> void:
	if enabled == _reading_style and (not enabled or outline_color == _reading_outline):
		return
	_reading_style = enabled
	_reading_outline = outline_color if enabled else Color.WHITE
	_clear_glyphs()
	_ramps.clear()


func _clear_glyphs() -> void:
	_glyphs.clear()
	_used.clear()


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
	var rid := face_for(character, _size.x).get_rids()[0]
	var index := server.font_get_glyph_index(rid, _size.x, character, 0)
	server.font_render_glyph(rid, _size, index)
	var texture_index := server.font_get_glyph_texture_idx(rid, _size, index)
	if texture_index < 0:
		return {}
	var atlas := server.font_get_texture_image(rid, _size, texture_index)
	var region := Rect2i(server.font_get_glyph_uv_rect(rid, _size, index))
	var padding := Vector2i.ONE * _outline_radius()
	var mask_size := region.size + padding * 2 + Vector2i(_weight + _shadow, _shadow)
	var mask := Image.create_empty(mask_size.x, mask_size.y, false, atlas.get_format())
	mask.blit_rect(atlas, region, padding)
	var image := _outlined(mask, ink)
	return {
		"texture": ImageTexture.create_from_image(image),
		"offset": server.font_get_glyph_offset(rid, _size, index) - Vector2(padding),
	}


func _outline_radius() -> int:
	return maxi(_outline, READING_OUTLINE_RADIUS) if _reading_style else _outline


## The glyph's coverage painted in `ink`, over a contrasting square outline: each pixel is as opaque as the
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
	# FUN_0067cc90 adds one or two copies of the mask shifted right before applying its outline.
	if _weight > 0:
		for y in height:
			var row := y * width
			for x in range(width - 1, 0, -1): # right to left keeps the unmodified source pixels
				var coverage := int(cover[row + x])
				for shift in range(1, mini(x, _weight) + 1):
					coverage += int(cover[row + x - shift])
				cover[row + x] = mini(255, coverage)
	# Native CONFIG radii are 0, 1 and 2. Only the opt-in reading palette uses the
	# additional radius. Expand horizontally first, then sample those rows vertically.
	var radius := _outline_radius()
	var across := cover
	if radius > 0:
		across = PackedByteArray()
		across.resize(width * height)
		for y in height:
			var lo := y * width
			var hi := lo + width - 1
			for at in range(lo, hi + 1):
				var peak := maxi(cover[at], maxi(cover[maxi(lo, at - 1)], cover[mini(hi, at + 1)]))
				if radius >= 2 and peak != 255:
					peak = maxi(peak, maxi(cover[maxi(lo, at - 2)], cover[mini(hi, at + 2)]))
				if radius == 3 and peak != 255:
					peak = maxi(peak, maxi(cover[maxi(lo, at - 3)], cover[mini(hi, at + 3)]))
				across[at] = peak
	var shaded := _gradient != Vector2i.ZERO and not _reading_style
	var shades := PackedByteArray() if shaded else _shades(ink)
	var top := Vector3i.ZERO
	var ramp := Vector3i.ZERO
	if shaded:
		var rgb := Vector3i(ink.r8, ink.g8, ink.b8)
		top = (rgb + Vector3i.ONE * _gradient.x).min(WHITE_RGB)
		ramp = (rgb + Vector3i.ONE * _gradient.y).max(Vector3i.ZERO) - top
	var painted := PackedByteArray()
	painted.resize(width * height * 4)
	var halo := PackedByteArray()
	if _shadow > 0:
		halo.resize(width * height)
	for y in height:
		# The native colour ramp spans the whole padded bitmap and divides by height, not height - 1.
		var row_ink := top + ramp * y / height if shaded else top
		var row := y * width
		var up := maxi(0, y - 1) * width
		var down := mini(height - 1, y + 1) * width
		var far_up := maxi(0, y - 2) * width
		var far_down := mini(height - 1, y + 2) * width
		var outer_up := maxi(0, y - 3) * width
		var outer_down := mini(height - 1, y + 3) * width
		for x in width:
			var index := row + x
			var most := int(across[index])
			if radius > 0 and most != 255:
				most = maxi(most, maxi(across[up + x], across[down + x]))
				if radius >= 2 and most != 255:
					most = maxi(most, maxi(across[far_up + x], across[far_down + x]))
				if radius == 3 and most != 255:
					most = maxi(most, maxi(across[outer_up + x], across[outer_down + x]))
			if _shadow > 0:
				# Native FUN_0067cc90 unions diagonal copies of the outline, never of the shadow itself.
				halo[index] = most
				for shift in range(1, mini(_shadow, mini(x, y)) + 1):
					most = maxi(most, halo[index - shift * (width + 1)])
			if most == 0:
				continue
			var at := index * 4
			var coverage := int(cover[index])
			if shaded:
				var pixel := (WHITE_RGB * (255 - coverage) + row_ink * coverage) / 255
				painted[at] = pixel.x
				painted[at + 1] = pixel.y
				painted[at + 2] = pixel.z
			else:
				var shade := coverage * 3
				painted[at] = shades[shade]
				painted[at + 1] = shades[shade + 1]
				painted[at + 2] = shades[shade + 2]
			painted[at + 3] = most
	return Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, painted)


## Outline to `ink` by coverage (white in Original), using the same native colour rounding.
func _shades(ink: Color) -> PackedByteArray:
	if not _ramps.has(ink):
		var ramp := Image.create_empty(256, 1, false, Image.FORMAT_RGB8)
		for covered in 256:
			ramp.set_pixel(covered, 0, _reading_outline.lerp(ink, covered / 255.0))
		_ramps[ink] = ramp.get_data()
	return _ramps[ink]
