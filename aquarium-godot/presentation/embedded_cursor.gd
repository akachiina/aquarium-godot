extends RefCounted
## Embedded windows have their own canvases, above even the root's highest
## CanvasItem. Mirror the same pointer into those canvases without taking input.
const LAYER_NAME := "AquariumPointerLayer"


static func sync(viewport: Viewport, cursor: TextureRect) -> void:
	var windows := viewport.get_embedded_subwindows()
	if windows.is_empty():
		return
	var drawn := cursor.visible and cursor.texture != null
	var screen_xform := Transform2D.IDENTITY
	if drawn:
		screen_xform = cursor.get_viewport().get_screen_transform() * cursor.get_global_transform_with_canvas()
	_sync_windows(windows, cursor, drawn, screen_xform)


static func _sync_windows(windows: Array[Window], cursor: TextureRect, drawn: bool, screen_xform: Transform2D) -> void:
	for window: Window in windows:
		var layer := window.get_node_or_null(LAYER_NAME) as CanvasLayer
		var local_xform := Transform2D.IDENTITY
		var visible_here := false
		if drawn:
			local_xform = window.get_screen_transform().affine_inverse() * screen_xform
			visible_here = window.get_visible_rect().intersects(local_xform * Rect2(Vector2.ZERO, cursor.size))
		if visible_here and layer == null:
			layer = CanvasLayer.new()
			layer.name = LAYER_NAME
			layer.layer = 100
			layer.add_child(TextureRect.new())
			var overlay := layer.get_child(0) as TextureRect
			overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
			overlay.focus_mode = Control.FOCUS_NONE
			overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			window.add_child(layer)
		if layer != null:
			layer.visible = visible_here
			if visible_here:
				var overlay := layer.get_child(0) as TextureRect
				if overlay.texture != cursor.texture:
					overlay.texture = cursor.texture
				overlay.self_modulate = cursor.modulate * cursor.self_modulate
				overlay.position = local_xform.origin
				overlay.scale = local_xform.get_scale()
				overlay.size = cursor.size
		_sync_windows(window.get_embedded_subwindows(), cursor, drawn, screen_xform)
