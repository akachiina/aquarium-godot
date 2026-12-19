extends SceneTree
## The message halo follows CONFIG's square outline and its diagonal shadow copies.
const DialogueView := preload("res://story/dialogue_view.gd")
const Library := preload("res://story/story_library.gd")
const Settings := preload("res://config/settings.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const PREFS := "user://story-text-halo.cfg"
const SAMPLE := "Aquarium test. 水槽の文字。"
const INK := Color8(40, 100, 220)
const POINTS := {Vector2i(3, 3): 96, Vector2i(4, 4): 192}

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
	var settings := Settings.new(PREFS)
	settings.reset(["text_outline", "text_shadow", "text_bold", "text_gradient"])
	var line := Library._markup(SAMPLE)
	var view := DialogueView.new()
	view.setup(font, [], settings, host, func() -> Dictionary: return line)
	view.begin_reveal()
	var before := _ink_mask(view)
	var before_bearings := _bearings(view)
	var lines := view.rendered_lines()
	var end := view.reveal_end
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(before.get_data())
	print("Default halo mask: ", digest.finish().hex_encode())
	for radius in 3:
		for shadow in 3:
			settings.set_values({"text_outline": 272 + radius, "text_shadow": 275 + shadow})
			_check(_alpha_matches(_ink_mask(view), radius, shadow), "Outline %d and shadow %d max-alpha mask" % [radius, shadow])
			var bearings := _bearings(view)
			var grow := 2 * (radius - 2) + shadow
			for i in bearings.size():
				_check(bearings[i][0] == before_bearings[i][0] + Vector2.ONE * (2 - radius)
					and bearings[i][1] == before_bearings[i][1] + Vector2.ONE * grow,
					"Outline %d/shadow %d adds the right padding and preserves the bearing" % [radius, shadow])
			view.begin_reveal()
			_check(view.rendered_lines() == lines and view.reveal_end == end,
				"Outline %d/shadow %d leaves wrap and reveal unchanged" % [radius, shadow])
	settings.set_values({"text_outline": 272, "text_shadow": 277, "text_bold": 271, "text_gradient": 268})
	var combined := _ink_mask(view)
	_check(_alpha_matches(combined, 0, 2, 2), "Heavy weight and gradient preserve the diagonal shadow mask")
	_check(combined.get_pixel(6, 6) == Color8(255, 255, 255, 192), "Shadow-only pixels use outline white, not fill or black")
	var reopened := Settings.new(PREFS)
	var loaded := DialogueView.new()
	loaded.setup(font, [], reopened, host, func() -> Dictionary: return line)
	_check(reopened.value("text_outline") == 272 and reopened.value("text_shadow") == 277
		and _ink_mask(loaded).get_data() == combined.get_data(), "Both CONFIG options persist when reopened")
	settings.reset(["text_outline", "text_shadow", "text_bold", "text_gradient"])
	_check(_ink_mask(view).get_data() == before.get_data() and _bearings(view) == before_bearings,
		"Reset restores the exact default r2/s0 mask and bearings, including cached glyphs")
	host.free()
	print("Story text halo: %d failures" % _failures)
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
	var mask := Image.create_empty(9, 9, false, Image.FORMAT_RGBA8)
	for point: Vector2i in POINTS:
		mask.set_pixelv(point, Color8(0, 0, 0, POINTS[point]))
	return view.glyphs.call("_outlined", mask, INK)


func _alpha_matches(image: Image, radius: int, shadow: int, weight := 0) -> bool:
	var ink := {}
	for point: Vector2i in POINTS:
		for step in weight + 1:
			var shifted := point + Vector2i(step, 0)
			ink[shifted] = mini(255, ink.get(shifted, 0) + POINTS[point])
	var data := image.get_data()
	var width := image.get_width()
	for y in image.get_height():
		for x in width:
			var alpha := 0
			for point: Vector2i in ink:
				for offset in shadow + 1:
					var diff := (point + Vector2i.ONE * offset - Vector2i(x, y)).abs()
					if diff.x <= radius and diff.y <= radius:
						alpha = maxi(alpha, ink[point])
			if data[(y * width + x) * 4 + 3] != alpha:
				return false
	return true


func _check(ok: bool, reason: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", reason)
