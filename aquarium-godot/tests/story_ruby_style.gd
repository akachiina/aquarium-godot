extends SceneTree
## The rendered reading above the Japanese text must respond to the same ink options as its base.

const Dialogue := preload("res://story/dialogue_view.gd")
const Library := preload("res://story/story_library.gd")
const Settings := preload("res://config/settings.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const RUBY_AREA := Rect2i(700, 838, 780, 34)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var font := UiFont.menu_font("user://game")
	if font == null or DisplayServer.get_name() == "headless":
		printerr("story_ruby_style: needs a disposable installed profile and a display")
		quit(2)
		return
	var scene: Dictionary = Library.read("jp", "aqu_01_02")
	var line: Dictionary = {}
	for node: Dictionary in scene.get("nodes", []):
		if node.get("id") == "aqu_01_02:0032":
			line = node
			break
	if line.get("ruby", []).is_empty():
		printerr("story_ruby_style: the installed scene has no reading at the expected beat")
		quit(2)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var canvas := Control.new()
	canvas.size = Vector2(1920, 1080)
	viewport.add_child(canvas)
	var settings := Settings.new("user://story-ruby-style-test.cfg")
	settings.set_values({"text_gradient": 265, "text_outline": 274, "text_bold": 269, "text_shadow": 275})
	var view := Dialogue.new()
	view.setup(font, [], settings, canvas, func() -> Dictionary: return line)
	view.begin_reveal()
	view.finish_reveal()
	var wrapped := view.rendered_lines()
	var end := view.reveal_end
	canvas.draw.connect(func() -> void: view.paint(canvas, true))
	var none := await _reading(canvas, viewport)
	settings.set_value("text_gradient", 266)
	var light := await _reading(canvas, viewport)
	var changed := light != none
	settings.set_value("text_gradient", 265)
	var restored := await _reading(canvas, viewport)
	var ok := changed and none == restored and view.rendered_lines() == wrapped and view.reveal_end == end
	print("story_ruby_style: ", "OK" if ok else "FAIL: ink should change without moving or retiming the text")
	viewport.queue_free()
	await process_frame
	quit(0 if ok else 1)


func _reading(canvas: Control, viewport: SubViewport) -> PackedByteArray:
	canvas.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image().get_region(RUBY_AREA).get_data()
