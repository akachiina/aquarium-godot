extends SceneTree
## Uses the installed original SPM and PNGs, not a mocked button shape or redistributed art.
const ButtonView := preload("res://title/title_button.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const SYSTEM := "user://game/system"
const MARGIN := Vector2(12, 12)
# title.bin bank6 and the integer cosine in FUN_006a3930, in native 0..255 white units.
const SAMPLES := [[0, 0], [10, 20], [15, 40], [22, 67], [30, 81], [45, 40], [60, 0], [75, 40]]

var _failures := 0
var _atlas := Pages.new()
var _images := {}


func _initialize() -> void:
	await process_frame
	if not _atlas.open(SYSTEM.path_join("title_button.spm")):
		printerr("Install the original game in a disposable profile")
		quit(1)
		return
	for name: String in _atlas.image_names():
		var image := Image.load_from_file(SYSTEM.path_join(name.to_lower()))
		if image == null or image.is_empty():
			printerr("Missing installed title sheet: " + name)
			quit(1)
			return
		_images[name] = image
		_atlas.set_texture(name, ImageTexture.create_from_image(image))
	for page: int in [6, 2]:
		await _exercise(page)
	print("Title hover: %d failures" % _failures)
	quit(int(_failures != 0))


func _exercise(page: int) -> void:
	var viewport := SubViewport.new()
	var bounds := _atlas.bounds(page)
	viewport.size = Vector2i(bounds.size + MARGIN * 2.0)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var backdrop := ColorRect.new()
	backdrop.color = Color8(29, 47, 89)
	backdrop.size = Vector2(viewport.size)
	backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	viewport.add_child(backdrop)
	var button := ButtonView.new()
	button.setup(_atlas, page, "START" if page == 6 else "EXTRA")
	button.set_entry_tick(30.0)
	button.position = MARGIN
	button.disabled = false
	backdrop.add_child(button)
	root.add_child(viewport)
	var graphics := DisplayServer.get_name() != "headless"
	var off: Image
	if graphics:
		off = await _snapshot(viewport)
	button.set_selected(true)
	# Manually advance whole and fractional ticks without wall-clock/driver timing in the oracle.
	button.set_process(false)
	var previous := 0
	for entry: Array in SAMPLES:
		if entry[0] > previous and button.has_method("_process"):
			button._process((float(entry[0] - previous) - 0.25) / 60.0)
			button._process(0.125 / 60.0)
			button._process(0.126 / 60.0)
		previous = entry[0]
		var label := "%s tick %d" % [button.action, entry[0]]
		var overlay: Variant = button.get_node_or_null("Highlight")
		var amount := -1.0
		if overlay != null and overlay.material is ShaderMaterial:
			amount = overlay.material.get_shader_parameter("white_level")
		_check(is_equal_approx(amount, entry[1] / 255.0), label + " has the native cosine strength")
		if graphics:
			await _verify(viewport, off, page, bounds, entry[1] / 255.0, label)
	button.set_selected(false)
	button.set_process(false)
	if graphics:
		var left := await _snapshot(viewport)
		_check(left.get_data() == off.get_data(), button.action + " pointer exit restores an identical OFF frame")
	button.set_selected(true)
	button.set_process(false)
	if graphics:
		await _verify(viewport, off, page, bounds, 0.0, button.action + " hover re-entry resets the clock")
	button.flash_selection() # scope guard: ordinary untinted ON art on activation.
	if graphics:
		# Stop only the fixture's wall clock before its first click frame is sampled.
		button._hover_animation.pause()
		await _verify(viewport, off, page, bounds, 0.0, button.action + " click is not white-tinted")
	viewport.free()


func _snapshot(viewport: SubViewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()


func _verify(viewport: SubViewport, off: Image, page: int, bounds: Rect2, amount: float, label: String) -> void:
	var image := await _snapshot(viewport)
	var opaque := 0
	var translucent := 0
	var outside := 0
	var errors := 0
	for y in range(2, image.get_height(), 5):
		for x in range(2, image.get_width(), 5):
			var point := Vector2(x, y) + Vector2(0.5, 0.5) + bounds.position - MARGIN
			var base := off.get_pixel(x, y)
			var expected := base
			var alpha := 0.0
			for chip: Dictionary in _atlas.regions(page + 9):
				var rect := _atlas._rect(chip.dst_rect)
				if not rect.has_point(point):
					continue
				var source := _atlas._rect(chip.src_rect)
				var pos := Vector2i(source.position + (point - rect.position) / rect.size * source.size)
				var name: String = _atlas.image_names()[int(chip.image_index)]
				var sample: Color = _images[name].get_pixelv(pos)
				# PC mode 2 brightens the ON art, with the original texture's alpha.
				expected = expected.lerp(sample.lerp(Color.WHITE, amount), sample.a)
				alpha = maxf(alpha, sample.a)
			var rendered := image.get_pixel(x, y)
			errors += int(maxf(absf(rendered.r - expected.r),
				maxf(absf(rendered.g - expected.g), absf(rendered.b - expected.b))) > 2.0 / 255.0)
			opaque += int(alpha == 1.0)
			translucent += int(alpha > 0.0 and alpha < 1.0)
			outside += int(alpha == 0.0)
	_check(errors == 0 and opaque > 50 and translucent > 10 and outside > 50,
		"%s: %d mismatches (%d opaque, %d translucent, %d outside)" % [label, errors, opaque, translucent, outside])


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error(message)
