extends SceneTree
## The CONFIG text sample uses the story's ink settings. Needs the installed PC data and a display.

const Settings := preload("res://config/settings.gd")
const Layout := preload("res://config/config_layout.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Config := preload("res://config/config_screen.tscn")
const Driver := preload("res://tests/ui_driver.gd")
const Preview := preload("res://config/text_preview.gd")

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/config/configsamplemessage.dat"):
		printerr("config_text_preview: needs a display and a disposable installed profile")
		quit(2)
		return
	for language: String in ["jp", "en"]:
		await _check_language(language)
	await _check_switch()
	print("config_text_preview: ", "FAILED" if _failed else "OK")
	quit(1 if _failed else 0)


func _check_language(language: String) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(820, 76)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var settings := Settings.new("user://config-text-preview-test.cfg")
	settings.set_values({"ui_language": language, "text_speed": 100, "text_font_family": ""})
	var preview := Preview.new()
	preview.size = Vector2(820, 76)
	preview.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	preview.add_theme_font_size_override("font_size", 36)
	viewport.add_child(preview)
	preview.setup(settings, "user://game")
	settings.set_values({"text_gradient": 265, "text_outline": 274, "text_shadow": 275, "text_bold": 269})
	var none := await _frame(preview, viewport)
	# The source message class uses the same 36×40 cells and one-pixel tracking as dialogue.
	# Both installed messages end with punctuation. Its ink must reach the last cell,
	# rather than moving left as earlier narrow glyphs are accumulated proportionally.
	var cell := 37 if language == "jp" else 19
	var last := 22 + (preview.text.length() - 1) * cell
	var last_ink := 0
	for y in range(15, 61):
		for x in range(last, last + cell):
			last_ink += int(none.get_pixel(x, y).get_luminance() < 0.84)
	if last_ink < 2:
		_failed = true
		printerr("%s: last glyph missing from its authored cell" % language)
	settings.set_value("text_gradient", 266)
	var light := await _frame(preview, viewport)
	var brighter := 0
	var darker := 0
	for y in range(12, 64):
		for x in range(20, 790):
			var delta := light.get_pixel(x, y).get_luminance() - none.get_pixel(x, y).get_luminance()
			brighter += int(delta > 0.03)
			darker += int(delta < -0.01)
	if brighter == 0 or darker != 0:
		_failed = true
		printerr("%s: Light should only brighten the sample; %d brighter, %d darker" % [language, brighter, darker])
	settings.set_value("text_gradient", 265)
	var restored := await _frame(preview, viewport)
	if restored.get_data() != none.get_data():
		_failed = true
		printerr("%s: turning the gradient off did not restore the original ink" % language)
	# Compare the very same glyph over time, not just the number of visible glyphs.
	settings.set_values({"text_speed": 50, "auto_speed": 50})
	preview.preview()
	var ramp := false
	var full := _ink(none)
	for frame in 14:
		await process_frame
		await RenderingServer.frame_post_draw
		var ink := _ink(viewport.get_texture().get_image())
		if ink > full * 0.04 and ink < full * 0.96:
			ramp = true
	if not ramp:
		_failed = true
		printerr("%s: first glyph popped from blank to fully drawn" % language)
	# Fast AUTO advances the sample messages, not the glyph clock. Slow AUTO holds them.
	settings.set_values({"text_speed": 100, "auto_speed": 100})
	preview.preview()
	var standard := preview.text
	var cycled := false
	for frame in 20:
		await process_frame
		cycled = cycled or preview.text != standard
	if not cycled:
		_failed = true
		printerr("%s: preview never advanced to the next installed sample" % language)
	settings.set_value("auto_speed", 0)
	preview.preview()
	for frame in 20:
		await process_frame
		if preview.text != standard:
			_failed = true
			printerr("%s: slow AUTO did not hold the complete sample" % language)
			break
	viewport.queue_free()
	await process_frame


func _frame(preview: Preview, viewport: SubViewport) -> Image:
	preview.preview()
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()

## A narrow strip inside the first glyph, clear of the rounded border and the next glyph.
func _ink(image: Image) -> float:
	var energy := 0.0
	for y in range(16, 60):
		for x in range(24, 35):
			energy += 1.0 - image.get_pixel(x, y).get_luminance()
	return energy


func _check_switch() -> void:
	root.size = Vector2i(1920, 1080)
	var driver := Driver.new(self)
	var settings := Settings.new("user://config-text-switch-test.cfg")
	settings.set_values({"ui_language": "en", "text_speed": 100, "auto_speed": 0,
		"text_sample_shown": true, "tooltips": 192})
	var layout := Layout.new()
	if not layout.load_assets("user://game", "en"):
		_failed = true
		return
	var screen := Config.instantiate()
	screen.setup(layout, Assets.new("user://game"), settings, false)
	root.add_child(screen)
	await create_timer(0.5).timeout
	await driver.press((screen.get_node("Tabs/Row110") as BaseButton).get_global_rect().get_center())
	var preview := screen.get_node("%TextPreview") as Label
	var center := preview.get_global_rect().get_center()
	var before := await _strip(preview)
	await driver.press(center)
	var hidden := await _strip(preview)
	await driver.press(center)
	var again := await _strip(preview)
	if before == hidden or before != again:
		_failed = true
		printerr("The native sample rectangle must hide and restore its glyphs on click")
	screen.queue_free()
	await process_frame


func _strip(preview: Label) -> PackedByteArray:
	await process_frame
	await RenderingServer.frame_post_draw
	var area := Rect2i(Vector2i(preview.global_position) + Vector2i(24, 16), Vector2i(72, 46))
	return root.get_texture().get_image().get_region(area).get_data()
