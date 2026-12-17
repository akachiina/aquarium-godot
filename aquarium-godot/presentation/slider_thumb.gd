extends RefCounted
## The printed track is separate; the same artwork moves in both slider UIs.

const Pages := preload("res://presentation/sprite_pages.gd")

static func center(origin: Vector2, width: float, ratio: float) -> Vector2:
	return origin + Vector2(width * ratio, 0)


static func draw(canvas: CanvasItem, atlas: Pages, origin: Vector2, width: float, ratio: float) -> void:
	atlas.draw_page(canvas, atlas.first_page(0), center(origin, width, ratio), 1)
