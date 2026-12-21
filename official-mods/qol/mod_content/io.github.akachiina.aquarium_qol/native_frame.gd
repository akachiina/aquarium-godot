extends RefCounted
## Arrange the installed TITLE logo's own glyphs and ornaments into separate panels.
## See ORIGINS.md. No original pixels are shipped with this mod.
const PAPER := Color("#fffafc")
const MARK := Vector2i(533, 261)
const CHARACTERS := [
	Rect2i(46, 92, 76, 85), Rect2i(123, 92, 65, 85), Rect2i(188, 92, 77, 85),
	Rect2i(265, 92, 71, 85), Rect2i(337, 92, 65, 85), Rect2i(405, 97, 75, 80),
	Rect2i(480, 145, 24, 31),
]
const CREST := Rect2i(166, 28, 201, 59)
const BUBBLES_BLUE := Rect2i(120, 51, 32, 34)
const BUBBLES_PINK := Rect2i(441, 63, 32, 33)
const STAR_BLUE := Rect2i(394, 50, 21, 25)
const STAR_PINK := Rect2i(75, 65, 20, 25)


static func style(api: RefCounted, cache := {}) -> Dictionary:
	var source: Texture2D = api.load_texture("original:title.logo")
	if source == null:
		# A startup or a repair may not have made the source available yet.
		# An empty lookup must not disable the theme for the rest of the session.
		return {}
	var plate: Texture2D = api.load_texture("port:installer/checkwindow.png")
	var logo_id := source.get_instance_id()
	var plate_id := plate.get_instance_id() if plate != null else 0
	if cache.get("logo_id") == logo_id and cache.get("plate_id") == plate_id:
		return cache.style
	var rule := Color.TRANSPARENT
	if plate != null and Vector2i(plate.get_size()) == Vector2i(840, 380):
		rule = plate.get_image().get_pixel(420, 53)
	var logo := _title_image(source)
	var built := _title_art(logo, rule) if logo != null else {}
	cache.merge({"logo_id": logo_id, "plate_id": plate_id, "style": built}, true)
	return built


static func _title_image(source: Texture2D) -> Image:
	if source.get_width() > 2048 or source.get_height() > 2048:
		return null
	var raw := source.get_image()
	if raw == null or raw.is_empty():
		return null
	var bounds := raw.get_used_rect()
	if not bounds.has_area() or absf(bounds.size.aspect() - Vector2(MARK).aspect()) > 0.035:
		return null
	var logo := raw.get_region(bounds)
	logo.convert(Image.FORMAT_RGBA8)
	if logo.get_size() != MARK:
		logo.resize(MARK.x, MARK.y, Image.INTERPOLATE_LANCZOS)
	return logo


static func _title_art(logo: Image, rule: Color) -> Dictionary:
	for sample: Rect2i in CHARACTERS:
		if _cut(logo, sample).get_used_rect().get_area() < 50:
			return {}

	var spine := _empty(Vector2i(128, 620))
	for i in CHARACTERS.size():
		var period := i == CHARACTERS.size() - 1
		_stamp(spine, logo, CHARACTERS[i], Vector2i(80 if period else 64, 119 + i * 60),
			Vector2i(46, 45) if not period else Vector2i(16, 18))
	_stamp(spine, logo, BUBBLES_BLUE, Vector2i(76, 42), Vector2i(22, 24))
	_stamp(spine, logo, STAR_PINK, Vector2i(42, 74), Vector2i(14, 17))
	_stamp(spine, logo, BUBBLES_PINK, Vector2i(46, 552), Vector2i(23, 25))
	_stamp(spine, logo, STAR_BLUE, Vector2i(80, 582), Vector2i(16, 20))

	var badge := _empty(Vector2i(128, 620))
	_stamp(badge, logo, CREST, Vector2i(64, 304), Vector2i(125, 45))
	_stamp(badge, logo, BUBBLES_BLUE, Vector2i(82, 252), Vector2i(30, 30))
	_stamp(badge, logo, BUBBLES_PINK, Vector2i(45, 365), Vector2i(28, 29))
	_stamp(badge, logo, STAR_PINK, Vector2i(40, 227), Vector2i(13, 20))
	_stamp(badge, logo, STAR_BLUE, Vector2i(89, 394), Vector2i(17, 21))

	var heading := _empty(Vector2i(450, 190))
	_stamp(heading, logo, Rect2i(29, 30, 476, 148), Vector2i(225, 95), Vector2i(430, 152))
	var keel := _empty(Vector2i(450, 120))
	_stamp(keel, logo, CREST, Vector2i(225, 60), Vector2i(201, 59))
	_stamp(keel, logo, BUBBLES_PINK, Vector2i(99, 79), Vector2i(25, 25))
	_stamp(keel, logo, BUBBLES_BLUE, Vector2i(353, 43), Vector2i(27, 29))

	return {"color": PAPER, "inner_edge": rule, "panels": {
		"left": _texture(spine), "right": _texture(badge),
		"top": _texture(heading), "bottom": _texture(keel),
	}}


static func _empty(extent: Vector2i) -> Image:
	return Image.create_empty(extent.x, extent.y, false, Image.FORMAT_RGBA8)


## Fade the white backing out while keeping the gradients of the printed marks.
static func _cut(logo: Image, region: Rect2i) -> Image:
	var ink := logo.get_region(region)
	for y in ink.get_height():
		for x in ink.get_width():
			var c := ink.get_pixel(x, y)
			var saturation := maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b))
			c.a *= smoothstep(0.026, 0.085, saturation)
			ink.set_pixel(x, y, c)
	return ink


static func _stamp(paper: Image, logo: Image, sample: Rect2i, center: Vector2i, limit: Vector2i) -> void:
	var ink := _cut(logo, sample)
	var bounds := ink.get_used_rect()
	if not bounds.has_area():
		return
	ink = ink.get_region(bounds)
	var ratio := minf(float(limit.x) / bounds.size.x, float(limit.y) / bounds.size.y)
	var shown := (Vector2(bounds.size) * ratio).round()
	ink.resize(int(shown.x), int(shown.y), Image.INTERPOLATE_LANCZOS)
	paper.blend_rect(ink, Rect2i(Vector2i.ZERO, ink.get_size()), center - ink.get_size() / 2)


static func _texture(image: Image) -> ImageTexture:
	image.fix_alpha_edges()
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
