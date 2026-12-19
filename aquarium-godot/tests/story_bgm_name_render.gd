extends SceneTree
## Exercise actual glyph pixels, including native window origins and the static hold.

const Name := preload("res://story/story_bgm_name.gd")
const Settings := preload("res://config/settings.gd")
const StoryFont := preload("res://presentation/story_font.gd")

var failures := 0
var paints := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


func frame(vp: SubViewport) -> Image:
	RenderingServer.force_draw(false)
	return vp.get_texture().get_image()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("Requires a graphical Godot renderer")
		quit(2)
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(1000, 100)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var settings := Settings.new("user://bgm-title-render-test.cfg")
	for language in ["jp", "en"]:
		var name := Name.new()
		check(name.setup("user://game", language, StoryFont.resolve("user://game", ""), settings), "fixture")
		vp.add_child(name)
		name.position.x = -920
		name.size = Vector2(1920, 1080)
		name.draw.connect(func(): paints += 1)
		name.present(15, true)
		name.set_process(false)
		await process_frame
		var start := frame(vp)
		var bounds := start.get_used_rect()
		check(bounds.size.x > 25, "note and title painted in " + language)
		for i in 8:
			name._process(1.0 / 60.0)
		await process_frame
		var settle := frame(vp)
		var end := settle.get_used_rect()
		check(end.position.x == bounds.position.x + 32, "32px horizontal slide")
		# Compare the last half of the title only (exclude the independently animated note).
		var w := maxi(1, bounds.size.x / 2)
		var a := start.get_region(Rect2i(bounds.end.x - w, 1, w, 65))
		var b := settle.get_region(Rect2i(bounds.end.x - w + 32, 0, w, 65))
		check(a.get_used_rect().has_area() and a.get_data() == b.get_data(), "title settles up 1px at unchanged alpha")
		for i in 62:
			name._process(1.0 / 60.0)
		await process_frame
		frame(vp)
		var count_before := paints
		for i in 90:
			name._process(1.0 / 60.0)
		await process_frame
		check(frame(vp).get_data() == settle.get_data() and paints == count_before, "static hold reuses drawing at age 160")
		name._process(1.0 / 60.0)
		await process_frame
		check(not frame(vp).get_used_rect().has_area(), "no exit fade after age 160")
		name.free()
	print("Music Title rendered JP/EN: %d failures" % failures)
	quit(int(failures > 0))
