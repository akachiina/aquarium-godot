extends SceneTree
## CONFIG's vertical ink ramp follows the glyph bitmap, without changing its outline or bearings.
const DialogueView := preload("res://story/dialogue_view.gd")
const Library := preload("res://story/story_library.gd")
const Settings := preload("res://config/settings.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const INK := Color8(40, 100, 220)
const SAMPLE := "Aquarium test. 水槽の文字。"
const AT_TOP := [Vector3i(168, 228, 255), Vector3i(104, 164, 255), Vector3i(40, 100, 220)]
const AT_MIDDLE := [Vector3i(104, 164, 238), Vector3i(52, 100, 206), Vector3i(20, 50, 156)]
const AT_BOTTOM := [Vector3i(62, 122, 226), Vector3i(18, 58, 173), Vector3i(7, 17, 114)]

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var font := UiFont.menu_font("user://game")
	if font == null:
		print("(skipped: no installed game font)")
		quit()
		return
	var host := Control.new()
	root.add_child(host)
	var settings := Settings.new("user://story-text-gradient.cfg")
	settings.reset(["text_gradient"])
	var line := Library._markup(SAMPLE)
	var view := DialogueView.new()
	view.setup(font, [], settings, host, func() -> Dictionary: return line)
	view.begin_reveal()
	var before := _ink_mask(view)
	var lines := view.rendered_lines()
	var end := view.reveal_end
	var glyphs := _bearings(view)
	_check((_rgb(before, 2, 0) - Vector3i(40, 100, 220)).length_squared() <= 3
		and _rgb(before, 2, 5) == _rgb(before, 2, 0),
		"Default None leaves the starting ink flat from top to bottom")
	for index in 3:
		settings.set_value("text_gradient", 266 + index)
		_check(not view.glyphs.has_all("A水", INK), "Changing the gradient invalidates cached glyph colours")
		var mask := _ink_mask(view)
		_check(_rgb(mask, 2, 0) == AT_TOP[index] and _rgb(mask, 2, 3) == AT_MIDDLE[index]
			and _rgb(mask, 2, 5) == AT_BOTTOM[index], "Setting %d has the exact original vertical gradient" % (266 + index))
		_check(_alpha(mask) == _alpha(before) and _rgb(mask, 0, 3) == Vector3i(255, 255, 255),
			"Gradient does not change outline colour or glyph coverage")
		var partial: Vector3i = (Vector3i.ONE * (255 * 159) + AT_MIDDLE[index] * 96) / 255
		_check(_rgb(mask, 3, 3) == partial, "Partial glyph coverage keeps the outline blend")
		view.begin_reveal()
		_check(view.rendered_lines() == lines and view.reveal_end == end and _bearings(view) == glyphs,
			"Gradient does not alter Latin/Japanese bitmap bearings, wrap or reveal timing")
	settings.reset(["text_gradient"])
	_check(_ink_mask(view).get_data() == before.get_data(), "Reset gives back the exact default bitmap")
	settings.set_value("text_bold", 271)
	var heavy := _ink_mask(view)
	settings.set_value("text_gradient", 267)
	_check(_alpha(_ink_mask(view)) == _alpha(heavy) and _ink_mask(view).get_data() != heavy.get_data(),
		"A gradient colours a heavy glyph without changing the weight mask")
	host.free()
	print("Story text gradient: %d failures" % _failures)
	quit(int(_failures > 0))


func _bearings(view: DialogueView) -> Array:
	var out := []
	view.glyphs.prepare("A水", INK)
	for ch in "A水":
		var glyph: Dictionary = view.glyphs.get("_glyphs")[INK][ch.unicode_at(0)]
		if glyph.has("texture"):
			out.append([glyph.offset, glyph.texture.get_size()])
	_check(out.size() == 2, "The installed font supplies Latin and Japanese test glyphs")
	return out


func _ink_mask(view: DialogueView) -> Image:
	var mask := Image.create_empty(7, 6, false, Image.FORMAT_RGBA8)
	for y in 6:
		mask.set_pixel(2, y, Color8(0, 0, 0, 255))
		mask.set_pixel(3, y, Color8(0, 0, 0, 96))
	return view.glyphs.call("_outlined", mask, INK)


func _rgb(image: Image, x: int, y: int) -> Vector3i:
	var data := image.get_data()
	var i := (y * image.get_width() + x) * 4
	return Vector3i(data[i], data[i + 1], data[i + 2])


func _alpha(image: Image) -> PackedByteArray:
	var data := image.get_data()
	var coverage := PackedByteArray()
	for index in range(3, data.size(), 4):
		coverage.append(data[index])
	return coverage


func _check(ok: bool, reason: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", reason)
