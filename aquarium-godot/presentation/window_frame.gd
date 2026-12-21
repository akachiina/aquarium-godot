extends Control
## Paints only the four bands outside the fitted game rectangle, also used in the SDK preview.
const GAME := Vector2(1920, 1080)
const MAX_TEXTURE_EDGE := 2048
const SIDES := ["top", "bottom", "left", "right"]

var _style := {}
var _area := Rect2()
var _decorations := Rect2()
var _live := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_process_input(false)
	resized.connect(queue_redraw)


static func fitted(bounds: Rect2) -> Rect2:
	if not bounds.has_area():
		return Rect2()
	var ratio := minf(bounds.size.x / GAME.x, bounds.size.y / GAME.y)
	var fitted_size := GAME * ratio
	return Rect2(bounds.get_center() - fitted_size / 2.0, fitted_size)


static func bands(bounds: Rect2, game: Rect2) -> Array[Rect2]:
	if not game.has_area():
		return []
	return [
		Rect2(bounds.position, Vector2(bounds.size.x, game.position.y - bounds.position.y)),
		Rect2(Vector2(bounds.position.x, game.end.y), Vector2(bounds.size.x, bounds.end.y - game.end.y)),
		Rect2(Vector2(bounds.position.x, game.position.y), Vector2(game.position.x - bounds.position.x, game.size.y)),
		Rect2(Vector2(game.end.x, game.position.y), Vector2(bounds.end.x - game.end.x, game.size.y)),
	]


static func normalize(style: Dictionary) -> Dictionary:
	var color: Variant = style.get("color", Color.BLACK)
	if not color is Color or not is_finite(color.r) or not is_finite(color.g) or not is_finite(color.b):
		return {}
	color = Color(clampf(color.r, 0, 1), clampf(color.g, 0, 1), clampf(color.b, 0, 1), 1)
	var result := {"color": color}
	var edge: Variant = style.get("inner_edge")
	if edge != null:
		if not edge is Color or not is_finite(edge.r) or not is_finite(edge.g) \
				or not is_finite(edge.b) or not is_finite(edge.a):
			return {}
		result["inner_edge"] = Color(clampf(edge.r, 0, 1), clampf(edge.g, 0, 1),
			clampf(edge.b, 0, 1), clampf(edge.a, 0, 1))
	var texture: Variant = style.get("texture")
	if texture != null:
		if not _valid_texture(texture):
			return {}
		result["texture"] = texture
		result["fit"] = "tile" if style.get("fit") == "tile" else "cover"
	var panels: Variant = style.get("panels", {})
	if not panels is Dictionary or panels.size() > SIDES.size():
		return {}
	if not panels.is_empty():
		var checked := {}
		for side: Variant in panels:
			if side not in SIDES or not _valid_texture(panels[side]):
				return {}
			checked[side] = panels[side]
		result["panels"] = checked
	return result


static func _valid_texture(texture: Variant) -> bool:
	if not (texture is ImageTexture or texture is CompressedTexture2D):
		return false
	var extent: Vector2 = texture.get_size()
	return extent.x > 0 and extent.y > 0 and maxf(extent.x, extent.y) <= MAX_TEXTURE_EDGE


## Panels are centered, never cropped, stretched or drawn outside their assigned band.
static func panel_rect(band: Rect2, extent: Vector2) -> Rect2:
	var area := band.size * 0.92
	var shown := extent * minf(area.x / extent.x, area.y / extent.y)
	return Rect2(band.get_center() - shown * 0.5, shown)


## A fine rule on the margin side only, clipped to avoid bleeding into the image.
static func edge_rect(band: Rect2, game: Rect2, side: int, width: float) -> Rect2:
	match side:
		0: return band.intersection(Rect2(game.position.x, game.position.y - width, game.size.x, width))
		1: return band.intersection(Rect2(game.position.x, game.end.y, game.size.x, width))
		2: return band.intersection(Rect2(game.position.x - width, game.position.y, width, game.size.y))
		3: return band.intersection(Rect2(game.end.x, game.position.y, width, game.size.y))
	return Rect2()


func configure(style: Dictionary, game := Rect2(), decoration_area := Rect2()) -> void:
	_style = style
	_area = game
	_decorations = decoration_area
	_live = game.has_area()
	queue_redraw()


func _draw() -> void:
	var bounds := Rect2(Vector2.ZERO, size)
	var game := _area if _live else fitted(bounds)
	if not _live:
		draw_rect(game, Color("#183950"))
	if _style.is_empty():
		return
	var texture: Texture2D = _style.get("texture")
	var panels: Dictionary = _style.get("panels", {})
	var frame_bands := bands(bounds, game)
	var source_start := Vector2.ZERO
	var factor := 1.0
	if texture != null and _style.get("fit") != "tile" and bounds.has_area():
		var extent := texture.get_size()
		factor = maxf(bounds.size.x / extent.x, bounds.size.y / extent.y)
		source_start = (extent - bounds.size / factor) * 0.5
	for index in frame_bands.size():
		var band := frame_bands[index]
		if band.size.x < 0.01 or band.size.y < 0.01:
			continue
		draw_rect(band, _style.color)
		if texture != null:
			if _style.get("fit") == "tile":
				draw_texture_rect(texture, band, true)
			else:
				# Sample one continuous image across the full window.
				var source := Rect2(source_start + (band.position - bounds.position) / factor, band.size / factor)
				draw_texture_rect_region(texture, band, source)
		var panel: Texture2D = panels.get(SIDES[index])
		var panel_area := band.intersection(_decorations) if _decorations.has_area() else band
		if panel != null and minf(panel_area.size.x, panel_area.size.y) >= 14.0:
			draw_texture_rect(panel, panel_rect(panel_area, panel.get_size()), false)
		if _style.has("inner_edge"):
			var rule := edge_rect(band, game, index, maxf(1.0, game.size.y * (3.0 / GAME.y)))
			if rule.has_area():
				draw_rect(rule, _style.inner_edge)
