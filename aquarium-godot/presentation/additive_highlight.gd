extends Control

var atlas
var page: int
var offset: Vector2


func _draw() -> void:
	if atlas != null:
		atlas.draw_page(self, page, offset, 1.0)
