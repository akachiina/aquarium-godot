extends RefCounted
## Hit testing for stock or enlarged native controls.


static func hit(rects: Array[Rect2], point: Vector2, halo: Vector2) -> int:
	var nearest := -1
	var distance := INF
	for index in rects.size():
		var rect := rects[index]
		if not rect.has_area():
			continue
		if rect.has_point(point):
			return index
		var extra := rect.grow_individual(halo.x, halo.y, halo.x, halo.y)
		if extra.has_point(point):
			var d := rect.get_center().distance_squared_to(point)
			if d < distance:
				distance = d
				nearest = index
	return nearest
