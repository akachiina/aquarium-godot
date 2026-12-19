extends SceneTree
## Font selection changes the face of each supported glyph, not message layout or its cache owner.
const Glyphs := preload("res://story/narration_glyphs.gd")
const DialogueView := preload("res://story/dialogue_view.gd")
const Library := preload("res://story/story_library.gd")
const Settings := preload("res://config/settings.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const PREFS := "user://story-text-face.cfg"
const FAMILY := "text_font_family"
const LATIN := "A"
const JAPANESE := "水"

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var original := UiFont.menu_font("user://game")
	if original == null:
		print("(skipped: no installed game font)")
		quit()
		return
	var host := Control.new()
	root.add_child(host)
	var settings := Settings.new(PREFS)
	settings.reset([FAMILY, "text_font", "text_bold", "text_gradient", "text_outline", "text_shadow"])
	var line := Library._markup("Aquarium test. 水槽の文字。")
	var view := DialogueView.new()
	view.setup(original, [], settings, host, func() -> Dictionary: return line)
	view.begin_reveal()
	view.reveal_ticks = 5.0
	var cache := view.glyphs
	var end := view.reveal_end
	var wrapping := view.rendered_lines()
	var original_latin := _metrics(cache, LATIN)
	var original_japanese := _metrics(cache, JAPANESE)
	_check(not original_latin.is_empty() and not original_japanese.is_empty(), "The installed original has both glyphs")
	var choice := _latin_only_face(original, original_latin)
	if choice.is_empty():
		print("(no Latin-only system face available; testing bundled face fallback separately)")
	else:
		settings.set_value(FAMILY, choice.family)
		print("Testing requested system face: ", choice.family)
		_check(view.glyphs == cache and not cache.has_all(LATIN + JAPANESE), "Live selection clears the same lookahead cache")
		_check(_metrics(cache, LATIN) == choice.metrics and choice.metrics != original_latin, "The typing line uses the selected system face")
		_check(_metrics(cache, JAPANESE) == original_japanese, "A missing Japanese glyph falls back to the original face")
		_check(view.reveal_ticks == 5.0 and view.reveal_end == end and view.rendered_lines() == wrapping,
			"Changing the face preserves the current beat's reveal progress and fixed cells")
		if cache.has_method("face_for"):
			var ruby_font: FontFile = cache.call("face_for", LATIN.unicode_at(0), view.RUBY_SIZE)
			_check(ruby_font.get_font_name().nocasecmp_to(choice.family) == 0
				and cache.call("face_for", JAPANESE.unicode_at(0), view.RUBY_SIZE) == original,
				"Ruby uses the same choice and per-codepoint fallback at its own size")
		else:
			_check(false, "Ruby can resolve a preferred or fallback glyph")
		settings.set_values({"text_bold": 271, "text_gradient": 268, "text_outline": 273, "text_shadow": 277})
		var styled_latin := _metrics(cache, LATIN)
		var styled_japanese := _metrics(cache, JAPANESE)
		_check(not styled_latin.is_empty() and not styled_japanese.is_empty()
			and styled_latin[1] == choice.metrics[1] + Vector2(2, 0)
			and styled_japanese[1] == original_japanese[1] + Vector2(2, 0),
			"Weight, gradient, outline and shadow still apply to both the selected and fallback glyph")
		settings.reset(["text_bold", "text_gradient", "text_outline", "text_shadow"])
		var reopened := Settings.new(PREFS)
		_check(reopened.value(FAMILY) == choice.family, "The selected family is persisted in the real settings store")
		var restored := DialogueView.new()
		restored.setup(original, [], reopened, host, func() -> Dictionary: return line)
		_check(_metrics(restored.glyphs, LATIN) == choice.metrics
			and _metrics(restored.glyphs, JAPANESE) == original_japanese, "Reopening loads the family and its fallback")
	settings.set_value(FAMILY, "AQUARIUM regression: no such system face")
	_check(_metrics(cache, LATIN) == original_latin and _metrics(cache, JAPANESE) == original_japanese,
		"An unavailable family restores the original Latin and Japanese glyphs")
	_check(view.font == original and original == UiFont.menu_font("user://game"), "The shared UI font is never replaced")

	# Test fallback independently of the machine's list without adding a font to the port.
	var fixture := FontFile.new()
	var loaded := fixture.load_dynamic_font("res://installation/fonts/Fredoka.ttf") == OK
	var probe := Glyphs.new(original, view.TEXT_SIZE)
	var capable := loaded and probe.has_method("set_face")
	_check(capable, "Can select the port's already bundled Latin-only font for a deterministic fallback test")
	if capable:
		probe.call("set_face", fixture)
		_check(probe.call("face_for", LATIN.unicode_at(0), view.TEXT_SIZE) == fixture
			and probe.call("face_for", JAPANESE.unicode_at(0), view.TEXT_SIZE) == original,
			"Face selection is per codepoint, independent of the OS's fallback")
	host.free()
	print("Story text face: %d failures" % _failures)
	quit(int(_failures > 0))


func _latin_only_face(original: FontFile, original_latin: Array) -> Dictionary:
	var names := PackedStringArray(["DejaVu Sans", "Liberation Sans", "Arial", "Helvetica"])
	names.append_array(OS.get_system_fonts())
	for family in names:
		var path := OS.get_system_font_path(family, 900) # The Windows message renderer requests this weight.
		if path.is_empty():
			continue
		var face := FontFile.new()
		if face.load_dynamic_font(path) != OK or face.get_font_name().nocasecmp_to(family) != 0 \
			or face.get_font_name() == original.get_font_name():
			continue
		var server := TextServerManager.get_primary_interface()
		var rid := face.get_rids()[0]
		if server.font_get_glyph_index(rid, DialogueView.TEXT_SIZE, LATIN.unicode_at(0), 0) <= 0 \
			or server.font_get_glyph_index(rid, DialogueView.TEXT_SIZE, JAPANESE.unicode_at(0), 0) > 0:
			continue
		var metrics := _metrics(Glyphs.new(face, DialogueView.TEXT_SIZE), LATIN)
		if not metrics.is_empty() and metrics != original_latin:
			return {"family": family, "metrics": metrics}
	return {}


func _metrics(cache: Glyphs, text: String) -> Array:
	cache.prepare(text, Color.BLACK)
	var glyph: Dictionary = cache.get("_glyphs")[Color.BLACK][text.unicode_at(0)]
	return [glyph.offset, glyph.texture.get_size()] if glyph.has("texture") else []


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		printerr("FAIL: ", message)
