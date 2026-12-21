extends SceneTree
## Isolated geometry, render pixels and input routing for the window gutters.
const Frame := preload("res://presentation/window_frame.gd")
const Host := preload("res://presentation/window_frame_host.gd")
const CONTENT := Color("#34567a")
const MARGIN := Color("#ee688d")
var failures := 0

class InputProbe extends Control:
	var touches := 0
	func _input(event: InputEvent) -> void:
		if event is InputEventScreenTouch:
			touches += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	for bounds: Rect2 in [Rect2(0, 0, 1920, 1080), Rect2(0, 0, 2520, 1080), Rect2(0, 0, 1080, 1920),
			Rect2(51, 37, 1901, 834)]:
		var game := Frame.fitted(bounds)
		check(bounds.grow(0.01).encloses(game) and is_equal_approx(game.size.aspect(), 16.0 / 9), "16:9 fits the available area")
		var area := game.get_area()
		var bands := Frame.bands(bounds, game)
		for side in bands.size():
			var band: Rect2 = bands[side]
			check(not band.intersects(game), "Frame never covers game")
			var edge := Frame.edge_rect(band, game, side, 3.0)
			check(not edge.has_area() or (band.grow(0.001).encloses(edge) and not edge.intersects(game)),
				"The separator is fully contained in the spare area")
			area += band.get_area()
		check(is_equal_approx(area, bounds.get_area()), "The four bands and picture cover the window")
	var outer := Rect2(0, 0, 2400, 1080)
	var safe := Host.safe_bounds(outer, Vector2(2400, 1080), Rect2(95, 0, 2280, 1047))
	check(safe == Rect2(95, 0, 2280, 1047), "Asymmetric notch and navigation insets are retained")
	check(safe.grow(0.01).encloses(Frame.fitted(safe)), "The safe area can constrain decorations")
	check(Host.safe_bounds(outer, Vector2.ZERO, Rect2()) == outer, "A size handoff never yields an invalid area")
	check(Host.safe_bounds(outer, Vector2(2400, 1080), Rect2()) == outer, "Missing platform insets fail safely")
	check(Frame.normalize({"texture": GradientTexture2D.new()}).is_empty(), "Dynamic texture types are not a frame contract")
	check(Frame.normalize({"color": Color(0, 1, 0, 0)}).color.a == 1.0, "Solid margins are opaque")
	check(Frame.normalize({"inner_edge": Color.HOT_PINK}).inner_edge == Color.HOT_PINK and
		Frame.normalize({"inner_edge": "pink"}).is_empty(), "Only a finite Color can provide the inner rule")
	var art := ImageTexture.create_from_image(Image.create_empty(120, 600, false, Image.FORMAT_RGBA8))
	var panel := Frame.panel_rect(Rect2(30, 0, 80, 720), Vector2(120, 600))
	check(is_equal_approx(panel.size.aspect(), 0.2) and panel.get_center().is_equal_approx(Vector2(70, 360)),
		"Decorations are centered and keep their own proportions")
	check(Rect2(30, 0, 80, 720).encloses(panel), "A decorative panel never touches the game")
	check(Frame.normalize({"panels": {"left": art}}).panels.left == art,
		"Valid panels can be offered without a backdrop texture")
	check(Frame.normalize({"panels": {"center": art}}).is_empty() and
		Frame.normalize({"panels": {"top": GradientTexture2D.new()}}).is_empty(),
		"Panels are limited to static textures on the four outer sides")

	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_size = Vector2i(1920, 1080)
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	root.size = Vector2i(1260, 540)
	var game_root := InputProbe.new()
	# Match app/main.tscn: the content grows about its center on both axes.
	game_root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	game_root.grow_vertical = Control.GROW_DIRECTION_BOTH
	root.add_child(game_root)
	game_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var fill := ColorRect.new()
	fill.color = CONTENT
	game_root.add_child(fill)
	fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var stock := root.get_final_transform() * game_root.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, game_root.size)
	var frame := Host.new()
	frame.attach(root, game_root)
	frame.apply({"color": MARGIN})
	await process_frame
	if DisplayServer.get_name() != "headless":
		var framed := root.get_final_transform() * game_root.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, game_root.size)
		check(framed.position.distance_to(stock.position) <= 1.0 and framed.size.distance_to(stock.size) <= 1.0,
			"The game keeps the same on-screen rectangle with and without a frame: %s → %s (root %s)" % [stock, framed, root.size])
	check(frame is CanvasLayer and frame._painter.size == root.get_visible_rect().size,
		"The frame is painted on an independent canvas sized to the window")
	check(frame._area == Frame.fitted(Rect2(Vector2.ZERO, root.get_visible_rect().size)),
		"The picture always fits the drawable canvas rather than shifting with decorations")
	check(root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND, "Custom frame uses the outer canvas")
	check(game_root.size == Vector2(1920, 1080) and game_root.scale.x == game_root.scale.y, "Game keeps original logical dimensions and uniform scaling")
	check(game_root.position.is_equal_approx(frame._area.position), "Centered-growth root is aligned with the fitted frame")
	var outside := Vector2(10, frame._area.get_center().y)
	var inside := frame._area.get_center()
	root.push_input(touch(outside, true), true)
	root.push_input(touch(inside, false), true)
	check(game_root.touches == 0, "A touch starting in the frame is never delivered to the game")
	root.push_input(touch(inside, true), true)
	root.push_input(touch(outside, false), true)
	check(game_root.touches == 2, "A game-started touch can release outside to clear capture")
	var swatch := Image.create_empty(36, 36, false, Image.FORMAT_RGBA8)
	swatch.fill(Color("#fdf5ed"))
	var tile := ImageTexture.create_from_image(swatch)
	if DisplayServer.get_name() != "headless":
		await pixels(Vector2i(1260, 540), true)
		frame.apply({"color": MARGIN, "panels": {"left": tile, "right": tile}})
		await RenderingServer.frame_post_draw
		var themed := root.get_texture().get_image()
		check(close_color(themed.get_pixel(75, 270), Color("#fdf5ed")), "Theme art appears on the live window, not just the preview")
		check(close_color(themed.get_pixel(630, 270), CONTENT), "A live theme leaves the picture untouched")
		root.size = Vector2i(672, 864)
		await create_timer(0.3).timeout
		await pixels(Vector2i(672, 864), false)
		check(game_root.position.is_equal_approx(frame._area.position), "Resize does not shift the content origin")
		root.size = Vector2i(960, 540)
		await create_timer(0.3).timeout
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		check(close_color(image.get_pixel(3, 3), CONTENT), "At 16:9 the frame has no painted pixels")
	frame.apply({"color": Color.LIGHT_BLUE})
	await process_frame
	check(game_root.position.is_equal_approx(frame._area.position), "Changing a live style does not move the game")
	frame.notification(NOTIFICATION_APPLICATION_RESUMED)
	check(game_root.position.is_equal_approx(frame._area.position), "Resume preserves the fitted origin")
	frame.apply({})
	check(root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_KEEP and game_root.scale == Vector2.ONE
		and game_root.position.is_zero_approx() and game_root.grow_horizontal == Control.GROW_DIRECTION_BOTH
		and not game_root.clip_contents and not frame.visible, "Black restores the original canvas settings")
	frame.free()
	game_root.free()
	print("Window frame: %d failures" % failures)
	quit(int(failures > 0))


func pixels(expected: Vector2i, wide: bool) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var extent := image.get_size()
	check(extent == expected, "Root renders the full window when custom frames are active")
	check(close_color(image.get_pixelv(extent / 2), CONTENT), "No tint or texture enters the game")
	var a := Vector2i(4, extent.y / 2) if wide else Vector2i(extent.x / 2, 4)
	var b := Vector2i(extent.x - 5, extent.y / 2) if wide else Vector2i(extent.x / 2, extent.y - 5)
	check(close_color(image.get_pixelv(a), MARGIN) and close_color(image.get_pixelv(b), MARGIN), "Both exterior bands are visible")
	var edge := Vector2i(151, extent.y / 2) if wide else Vector2i(extent.x / 2, 244)
	check(close_color(image.get_pixelv(edge), CONTENT), "The expected picture edge isn't cropped")


func close_color(value: Color, expected: Color) -> bool:
	return absf(value.r - expected.r) < 0.02 and absf(value.g - expected.g) < 0.02 and absf(value.b - expected.b) < 0.02


func touch(point: Vector2, down: bool) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.pressed = down
	return event


func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
