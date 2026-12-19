extends SceneTree
## Native synthetic bold only changes glyph coverage, not the fixed message cells.
const DialogueView := preload("res://story/dialogue_view.gd")
const Library := preload("res://story/story_library.gd")
const Settings := preload("res://config/settings.gd")
const UiFont := preload("res://presentation/ui_font.gd")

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
	var settings := Settings.new("user://story-text-weight.cfg")
	settings.reset(["text_bold"])
	var line := Library._markup("Aquarium test. 水槽の文字。")
	var view := DialogueView.new()
	view.setup(font, [], settings, host, func() -> Dictionary: return line)
	view.begin_reveal()
	var default_tick := view.reveal_end
	var default_lines := view.rendered_lines()
	var default_light := _mask_map(view)
	var width_en := _texture_width(view, "A")
	var width_jp := _texture_width(view, "水")
	_check(width_en > 0 and width_jp > 0, "The original font supplies both Latin and Japanese glyphs")
	for weight in [1, 2]:
		settings.set_value("text_bold", 269 + weight)
		_check(_mask_map(view) == _mask_map_for_weight(view, weight), "Weight %d uses the native coverage sum" % weight)
		_check(_texture_width(view, "A") == width_en + weight and _texture_width(view, "水") == width_jp + weight,
			"Weight %d expands both localised glyphs' bitmaps without changing atlas metrics" % weight)
		view.begin_reveal()
		_check(view.reveal_end == default_tick and view.rendered_lines() == default_lines,
			"Weight %d leaves the cell wrap and reveal timing unchanged" % weight)
	settings.reset(["text_bold"])
	_check(_mask_map(view) == default_light and _texture_width(view, "A") == width_en
		and _texture_width(view, "水") == width_jp, "Reset restores the default mask and glyphs without stale cached weight")
	host.free()
	print("Story text weight: %d failures" % _failures)
	quit(int(_failures > 0))


func _texture_width(view: DialogueView, character: String) -> int:
	view.glyphs.prepare(character, Color.BLACK)
	var glyph: Dictionary = view.glyphs.get("_glyphs")[Color.BLACK][character.unicode_at(0)]
	return glyph.texture.get_width() if glyph.has("texture") else 0


func _mask(values: PackedByteArray) -> Image:
	var mask := Image.create_empty(10, 5, false, Image.FORMAT_RGBA8)
	for index in values.size():
		mask.set_pixel(2 + index, 2, Color(0, 0, 0, values[index] / 255.0))
	return mask


func _mask_map(view: DialogueView) -> PackedByteArray:
	return view.glyphs.call("_outlined", _mask(PackedByteArray([96, 80, 200])), Color.BLACK).get_data()


func _mask_map_for_weight(view: DialogueView, weight: int) -> PackedByteArray:
	# Compare the configured raster to a normal raster fed the expected native saturated mask.
	var values := PackedByteArray([96, 176, 255, 200]) if weight == 1 \
		else PackedByteArray([96, 176, 255, 255, 200])
	var neutral: RefCounted = view.glyphs.get_script().new(view.font, view.TEXT_SIZE)
	return neutral.call("_outlined", _mask(values), Color.BLACK).get_data()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", reason)
