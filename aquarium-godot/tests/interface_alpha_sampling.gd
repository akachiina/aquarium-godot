extends SceneTree
## A filtered transparent edge must not pick up the stored black RGB.

const Assets := preload("res://presentation/game_assets.gd")
const INPUT := "user://ui-alpha-test/system/configmenubutton.png"
const PAGE := "user://ui-alpha-test/system/configmenu02.png"
const Config := preload("res://config/config_screen.tscn")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("This test requires a rendered viewport.")
		quit(2)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	var original := Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)
	original.set_pixel(0, 0, Color(0, 0, 0, 0))
	original.set_pixel(1, 0, Color.WHITE)
	original.set_pixel(0, 1, Color8(45, 87, 135, 12))
	original.set_pixel(1, 1, Color.WHITE)
	DirAccess.make_dir_recursive_absolute(INPUT.get_base_dir())
	if original.save_png(INPUT) != OK or original.save_png(PAGE) != OK:
		quit(2)
		return
	Assets.prefetch([INPUT])
	var picture := Assets.ui_image(INPUT)
	var corrected := picture.get_image()
	var preserved := corrected.get_pixel(0, 0).a == 0.0 		and corrected.get_pixel(1, 0) == original.get_pixel(1, 0) 		and corrected.get_pixel(0, 1) == original.get_pixel(0, 1) 		and corrected.get_pixel(1, 1) == original.get_pixel(1, 1)
	var canvas := Control.new()
	canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	canvas.draw.connect(func() -> void:
		canvas.draw_rect(Rect2(0, 0, 20, 20), Color.WHITE)
		canvas.draw_rect(Rect2(9, 0, 5, 20), Color.BLACK)
		canvas.draw_texture_rect(picture, Rect2(0, 0, 3, 20), false))
	root.add_child(canvas)
	var config := Config.instantiate()
	var material: Material = config.get_node("Page").material
	config.free()
	var page := Assets.load_image(PAGE)
	_draw_page(canvas, page, material, 5.0, 1.0)
	_draw_page(canvas, page, material, 10.0, 0.5)
	await process_frame
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	var sampled := frame.get_pixel(1, 2)
	var page_edge := frame.get_pixel(6, 2)
	var faded := frame.get_pixel(11, 2)
	var ok := preserved and sampled.r >= 0.99 and sampled.g >= 0.99 and sampled.b >= 0.99
	ok = ok and page_edge.is_equal_approx(Color.WHITE) and absf(faded.r - 0.25) < 0.015
	print("Linear edge over white: ", sampled, "; covered texels preserved: ", preserved)
	print("Premultiplied page edge over white: ", page_edge, "; with half fade over black: ", faded)
	if not ok:
		push_error("Filtering a white edge over white must not draw a grey line.")
	DirAccess.remove_absolute(INPUT)
	DirAccess.remove_absolute(PAGE)
	DirAccess.remove_absolute(INPUT.get_base_dir())
	DirAccess.remove_absolute(INPUT.get_base_dir().get_base_dir())
	quit(0 if ok else 1)


func _draw_page(parent: Control, texture: Texture2D, material: Material, x: float, opacity: float) -> void:
	var page := TextureRect.new()
	page.texture = texture
	page.material = material
	page.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	page.position = Vector2(x, 0)
	page.size = Vector2(3, 20)
	page.modulate.a = opacity
	parent.add_child(page)
