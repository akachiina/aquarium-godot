extends SceneTree
## Local QA. Run "install" and "verify" in separate Godot processes; a mounted
## PCK cannot be unloaded. Only the disposable profile is written.
const Runtime := preload("res://mods/mod_runtime.gd")
const Source := preload("res://presentation/image_source.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Installer := preload("res://installation/ui/installer_art.gd")
const Ui := preload("res://presentation/ui_locale.gd")
const Notice := preload("res://presentation/system_notice.gd")
const Sample := preload("res://config/text_preview.gd")
const Settings := preload("res://config/settings.gd")
const ModMenu := preload("res://mods/ui/mod_menu.gd")
const History := preload("res://story/story_back_history.gd")
const ID := "org.example.pseudo-ui"
const EXPECTED := Color8(79, 21, 167)

class Plate extends Control:
	var atlas: RefCounted
	var page: int
	var offset: Vector2
	func _draw() -> void:
		atlas.draw_page(self, page, offset, 1.0)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 5 or args[0] not in ["install", "verify", "disabled"]:
		_fail("Pass install|verify|disabled GAME_ROOT PROFILE_DIR PACKAGE.zip WITNESSES.json")
		return
	var mode := args[0]
	var install := args[1]
	var profile := args[2]
	if not profile.is_absolute_path() or profile == install or (mode == "install" and DirAccess.dir_exists_absolute(profile)):
		_fail("Use a new, dedicated profile outside the game")
		return
	var rt := Runtime.new(profile, install)
	Source.layers = [install]
	if mode == "install":
		if not rt.import_package(args[3]).ok or not rt.set_enabled(ID, true) or not rt.boot() or not rt.mark_boot_ready() \
				or not rt.set_locale_preference("ui", "qaa-probe"):
			_fail("install, activate, select external qaa-probe")
			return
		print("Pseudo UI: installed; the locale applies on next boot.")
		quit()
		return
	if not rt.boot() or not rt.mark_boot_ready():
		_fail("boot the saved profile")
		return
	var tag := rt.locale_preference("ui", "")
	Ui.select(rt.locales, tag)
	if mode == "disabled":
		if not tag.is_empty() or Source.image("system/titlebutton_off").get_data() != Image.load_from_file(install.path_join("system/titlebutton_off.png")).get_data() or \
				Source.resolve("system/titlebutton_off").get("stamp", "").contains("|regions|"):
			_fail("disabled package must restore stock assets and language")
			return
		print("Pseudo UI: disabled/restarted; stock locale and title atlas restored.")
		quit()
		return
	if tag != "qaa-probe" or not rt.list_packages()[0].get("issue", "").is_empty():
		_fail("all requested sheets must apply without diagnostic: " + str(rt.list_packages()))
		return
	var ledger: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[4]))
	if not ledger is Dictionary or ledger.get("sheets", {}).is_empty():
		_fail("missing generated recipe ledger")
		return
	var messages: Dictionary = ledger.get("messages", {})
	if messages.is_empty():
		_fail("missing synthetic UI catalog")
		return
	for key: String in messages:
		if Ui.text(key, "MISSING") != str(messages[key]):
			_fail("public mod registration did not supply expected message: " + key)
			return
	var regions := 0
	var whole_bytes := 0
	for key: String in ledger.sheets:
		var path := Installer.DIR + key.get_file() if key.begins_with("port:") else key.trim_prefix("original:")
		var pixel := Source.image(path)
		if pixel == null:
			_fail("read installed recipe: " + key)
			return
		whole_bytes += pixel.get_width() * pixel.get_height() * 4
		for anchor: Array in ledger.sheets[key]:
			if not pixel.get_pixel(int(anchor[0]), int(anchor[1])).is_equal_approx(EXPECTED):
				_fail("localized source region not presented to its reader: " + key)
				return
			regions += 1
	var draw_count := 0
	if DisplayServer.get_name().to_lower() != "headless":
		for witness: Dictionary in ledger.witnesses:
			if not await _render(install, witness):
				_fail("missing actual rendered marker: %s / %s" % [witness.group, witness.language])
				return
			draw_count += 1
	var settings := Settings.new(profile.path_join("sample-settings.cfg"))
	var sample := Sample.new()
	root.add_child(sample)
	for base in ["en", "jp"]:
		settings.set_value("ui_language", base)
		sample.setup(settings, install)
		if sample.sample_text() != "QA game" or History.previous_message(base) != "QA previous":
			_fail("synthetic native CONFIG sample or story message/" + base)
			return
	# A failed or changed installation must not keep the previous table's
	# translated content, even if an earlier preview had scheduled a tick.
	sample.setup(settings, profile.path_join("no-installed-sample-table"))
	sample.preview()
	sample._process(2.0)
	if not sample.sample_text().is_empty() or not sample.text.is_empty():
		_fail("missing CONFIG table retained the previous installation's sample")
		return
	sample.free()
	var menu := ModMenu.new()
	menu.translate_mod_ui = func(key: String, fallback: String): return Ui.text(key, fallback)
	menu.configure([], true)
	root.add_child(menu)
	if menu.find_children("*", "Control", true, false).all(func(node): return not "text" in node or node.text != "QA mods") \
			or menu.find_children("*", "Control", true, false).all(func(node): return not "text" in node or node.text != "QA packs 0"):
		_fail("visible MOD MENU title/count did not pick the external locale")
		return
	menu.free()
	if not rt.set_enabled(ID, false):
		_fail("deactivation")
		return
	print("Pseudo UI: %d registered synthetic messages, %d localized sheets, %d marked regions, %.1f MiB combined atlas size, %d sampled rendered SPM states; native dynamic controls OK." % [
		messages.size(), ledger.sheets.size(), regions, whole_bytes / 1048576.0, draw_count])
	quit()

func _render(install: String, w: Dictionary) -> bool:
	var atlas := Pages.new()
	if not atlas.open(install.path_join(w.spm)):
		return false
	var page := int(w.page)
	var chip: Dictionary = atlas.regions(page)[int(w.chip)]
	var key: String = w.key
	var leaf := str(atlas.image_names()[int(chip.image_index)]).to_lower()
	atlas.set_texture(leaf, Assets.ui_image(key.trim_prefix("original:")))
	var src: Array = chip.src_rect
	var dst: Array = chip.dst_rect
	if int(dst[2]) <= 0 or int(dst[3]) <= 0:
		return false
	var mapped := Vector2(dst[0], dst[1]) + (Vector2(w.marker[0], w.marker[1])-Vector2(src[0],src[1])) \
			* Vector2(dst[2],dst[3])/Vector2(src[2],src[3])
	var view := SubViewport.new()
	view.size = Vector2i(48,48)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var plate := Plate.new()
	plate.page = page
	plate.atlas = atlas
	plate.offset = Vector2(12,12)-mapped
	plate.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.add_child(plate)
	await process_frame
	await RenderingServer.frame_post_draw
	var pixels := view.get_texture().get_image()
	var found := false
	if pixels != null:
		for y in range(10,24):
			for x in range(10,24):
				var pixel := pixels.get_pixel(x,y)
				if absf(pixel.r-EXPECTED.r)<0.01 and absf(pixel.g-EXPECTED.g)<0.01 and absf(pixel.b-EXPECTED.b)<0.01:
					found = true
	view.free()
	return found

func _fail(message: String) -> void:
	printerr("FAIL: ", message)
	quit(1)
