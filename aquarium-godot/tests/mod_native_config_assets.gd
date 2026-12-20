extends SceneTree
## Optional local-assets check. Fits a synthetic marker into a real CONFIG
## atlas using the installed SPM; the licensed image stays read-only.
const Layout := preload("res://config/config_layout.gd")
const Source := preload("res://presentation/image_source.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const Regions := preload("res://mods/ui/mod_ui_regions.gd")
const TabGroup := preload("res://presentation/pc_tab_group.gd")
const ID := "org.example.configlocal"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("pass a local installed game asset root")
		return
	var install := args[0]
	Source.layers = [install]
	for language: String in ["jp", "en"]:
		var stock := Layout.new()
		if not stock.load_assets(install, language):
			_fail("read the real CONFIG atlas and tables: " + language)
			return
		var row: Array = stock.rows[107]
		var button := TabGroup.create_button(stock.atlases.tabbar, row, Vector2.ZERO, 107)
		if button == null:
			_fail("native tab geometry")
			return
		var original_rect := button.get_rect()
		button.free()
		var pages = stock.atlases.tabbar
		var chips: Array = pages.regions(pages.first_page(int(row[3])))
		if chips.is_empty():
			_fail("native active tab references a visible SPM chip")
			return
		var chip: Dictionary = chips.back()
		var filename: String = pages.image_names()[int(chip.image_index)]
		var logical := Localized.image(install, language, filename.to_lower())
		var path: String = Source.resolve(logical).get("path", "")
		var hash := FileAccess.get_sha256(path)
		var before := Image.load_from_file(path)
		var at := Vector2i(chip.src_rect[0] + 4, chip.src_rect[1] + 4)
		var marker := Color(0.13, 0.23, 0.77, 1.0)
		var edits := Regions.normalize(hash, [{"rect": Rect2i(at, Vector2i(4, 4)), "mode": "replace", "resource": "synthetic.png"}])
		var patched := Regions.compose(path, hash, edits, func(_name: String, extent: Vector2i):
			var image := Image.create_empty(extent.x, extent.y, false, Image.FORMAT_RGBA8)
			image.fill(marker)
			return image)
		if not patched.ok or not Source.register_skin(ID, path, patched.image):
			_fail("patch matches the installed atlas")
			return
		Assets.invalidate_image(logical)
		var localized := Layout.new()
		if not localized.load_assets(install, language):
			_fail("native CONFIG loads the localized sheet")
			return
		var locale_button := TabGroup.create_button(localized.atlases.tabbar, row, Vector2.ZERO, 107)
		if locale_button == null or locale_button.get_rect() != original_rect:
			_fail("the installed CONFIG hitbox changed")
			return
		var rendered := false
		if DisplayServer.get_name().to_lower() != "headless":
			var viewport := SubViewport.new()
			viewport.size = Vector2i(locale_button.size.ceil()) + Vector2i(20, 20)
			viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			root.add_child(viewport)
			locale_button.position = Vector2(10.0, 10.0)
			locale_button.active = true
			viewport.add_child(locale_button)
			await process_frame
			await RenderingServer.frame_post_draw
			var frame := viewport.get_texture().get_image()
			if frame != null and not frame.is_empty():
				for y in frame.get_height():
					for x in frame.get_width():
						var pixel := frame.get_pixel(x, y)
						if absf(pixel.r - marker.r) < 0.02 and absf(pixel.g - marker.g) < 0.02 and absf(pixel.b - marker.b) < 0.02:
							rendered = true
							break
					if rendered:
						break
			viewport.queue_free()
			if not rendered:
				_fail("native CONFIG button must actually draw the localized pixel")
				return
		else:
			locale_button.free()
		var actual := Assets.ui_image(logical).get_image().get_pixelv(at)
		if absf(actual.b - marker.b) > 0.01 or FileAccess.get_sha256(path) != hash \
				or Source.image(path).get_pixelv(at + Vector2i(4, 0)) != before.get_pixelv(at + Vector2i(4, 0)):
			_fail("patch pixel, preserved neighboring pixel or original-file integrity")
			return
		Source.remove_skins(ID)
		Assets.invalidate_image(logical)
		print("Native CONFIG atlas localization OK: ", language, " rendered=", rendered)
	quit()

func _fail(reason: String) -> void:
	printerr("FAIL: ", reason)
	quit(1)
