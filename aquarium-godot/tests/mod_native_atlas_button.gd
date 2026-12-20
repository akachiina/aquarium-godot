extends SceneTree
## Render a translated synthetic SPM through the *native* button and prove
## that selected art and hitboxes retain the existing atlas geometry.
const Pages := preload("res://presentation/sprite_pages.gd")
const Atlas := preload("res://presentation/atlas_button.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Source := preload("res://presentation/image_source.gd")
const Regions := preload("res://mods/ui/mod_ui_regions.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var path := "user://mod-native-atlas-button-%d.png" % OS.get_process_id()
	var original := Image.create_empty(24, 8, false, Image.FORMAT_RGBA8)
	original.fill(Color.RED)
	if original.save_png(path) != OK:
		_fail("write synthetic native atlas")
		return
	var before := Assets.ui_image(path)
	var edits := Regions.normalize(FileAccess.get_sha256(path), [
		{"rect": Rect2i(8, 0, 8, 8), "mode": "replace", "resource": "selected.png"},
		{"rect": Rect2i(16, 0, 8, 8), "mode": "replace", "resource": "focus.png"}
	])
	var recipe := Regions.compose(path, FileAccess.get_sha256(path), edits, func(leaf: String, extent: Vector2i):
		var patch := Image.create_empty(extent.x, extent.y, false, Image.FORMAT_RGBA8)
		patch.fill(Color.BLUE if leaf == "selected.png" else Color.GREEN)
		return patch)
	if not recipe.ok or not Source.register_skin("org.example.button", path, recipe.image):
		_fail("compose and install synthetic localization")
		return
	Assets.invalidate_image(path)
	var actual := Assets.ui_image(path)
	if before.get_image().get_pixel(10, 4) != Color.RED or actual.get_image().get_pixel(10, 4) != Color.BLUE:
		_fail("updated native cached texture")
		return
	var pages := Pages.new()
	var cells := []
	for i in 3:
		cells.append({"chips": [{"image_index": 0, "src_rect": [i * 8, 0, 8, 8], "dst_rect": [0, 0, 8, 8]}]})
	pages.open_model({"pages": cells, "images": ["probe.png"], "sequences": [[1], [0], [2]]})
	pages.set_texture("probe.png", actual)
	var button := Atlas.new()
	if not button.setup(pages, [0, 1, 2], Vector2(14, 16)) or button.get_rect() != Rect2(14, 16, 8, 8):
		_fail("native SPM hitbox must not move")
		return
	var view := SubViewport.new()
	view.size = Vector2i(40, 40)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	view.add_child(button)
	if DisplayServer.get_name().to_lower() == "headless":
		print("Native atlas button: geometry OK; rendered pixels not checked in headless mode")
	else:
		for state in ["normal", "active", "focus"]:
			button.active = state != "normal"
			button.set_process(false)
			button.highlight_opacity = 1.0 if state == "focus" else 0.0
			button.queue_redraw()
			await RenderingServer.frame_post_draw
			var expected: Color = {"normal": Color.RED, "active": Color.BLUE, "focus": Color.GREEN}[state]
			if view.get_texture().get_image().get_pixel(17, 19) != expected:
				_fail("native button pixel: " + state)
				return
		print("Native atlas button: rendered normal, active and focused states with the same hitbox")
	DirAccess.remove_absolute(path)
	quit()

func _fail(message: String) -> void:
	printerr("FAIL: ", message)
	quit(1)
