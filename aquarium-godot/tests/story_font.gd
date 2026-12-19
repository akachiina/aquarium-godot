extends SceneTree
## Portable face selection using only the installed original and the host's existing fonts.

const FontChoice := preload("res://presentation/story_font.gd")
const Settings := preload("res://config/settings.gd")
const UiFont := preload("res://presentation/ui_font.gd")
const Table := preload("res://config/button_table.gd")
const GAME := "user://game"
const UNKNOWN := "AQUARIUM missing test family (9d76a)"
const COLLECTION_FAMILY := "Noto Sans Mono CJK JP"

var failures := 0


func _initialize() -> void:
	var original := UiFont.menu_font(GAME)
	if original == null:
		printerr("This resolver test requires installed game assets")
		quit(1)
		return
	var table := Table.new().load_table(GAME.path_join("config/fontresource.dat"))
	var original_path := GAME.path_join("system/" + str(table.rows[0][0]).to_lower())
	var original_label := str(table.rows[0][1])
	check(FontChoice.resolve(GAME, "") == original, "The default returns the same imported FontFile")
	check(FontChoice.resolve_for(original, original_label) == original, "The original localized family uses the imported file")
	check(FontChoice.resolve_for(original, UNKNOWN) == original, "An unavailable named family falls back to the original")
	check(FontChoice._load_face(original_path, UNKNOWN) == null, "A real file for the wrong family is not accepted")
	check(FontChoice._load_face("", UNKNOWN) == null, "No system font path gives no alternate face")
	var families := FontChoice.families(GAME)
	check(not families.is_empty() and families[0].is_empty() and families.count("") == 1,
		"The original always has exactly one entry, even with no usable host fonts")
	var settings := Settings.new("user://story-font-test-%d.cfg" % OS.get_process_id())
	check(FontChoice.requested_family(settings).is_empty(), "Unset and legacy zero choose the original")
	settings.set_value("text_font", 3)
	check(FontChoice.requested_family(settings) == "monospace", "Legacy index still selects the monospace alias")
	settings.set_value("text_font_family", UNKNOWN)
	check(FontChoice.requested_family(settings) == UNKNOWN and FontChoice.resolve_for(original, UNKNOWN) == original,
		"An unavailable stored family is retained but does not hide the original")
	var server := TextServerManager.get_primary_interface()
	for character: String in ["A", "あ", "水", "。"]:
		check(server.font_has_char(original.get_rids()[0], character.unicode_at(0)),
			"The original fallback supplies " + character)
	if families.has(COLLECTION_FAMILY):
		var result := FontChoice.resolve_for(original, COLLECTION_FAMILY)
		check(result != original and result.get_font_name() == COLLECTION_FAMILY,
			"The selected CJK family is really loaded, not a similar name")
		if result != original:
			check(result.get_face_count() > 1 and result.get_face_index(0) > 0,
				"The TTC selects its named non-first member")
			check(server.font_has_char(result.get_rids()[0], "水".unicode_at(0)),
				"The selected TTC face supplies a primary Japanese glyph")
			check(FontChoice.resolve_for(original, COLLECTION_FAMILY) == result, "Repeated lookups reuse the selected face")
	else:
		check("--require-system" not in OS.get_cmdline_user_args(), "The host TTC test face must be available")
		print("(host TTC case unavailable; only the installed-font checks ran)")
	print("Story font resolution: %d failures" % failures)
	quit(int(failures != 0))


func check(result: bool, reason: String) -> void:
	if not result:
		failures += 1
		printerr("FAIL: " + reason)
