extends SceneTree
## Run with two ordinary external packages: QoL and the example provider from the SDK docs.
const Runtime := preload("res://mods/mod_runtime.gd")
const Api := preload("res://mods/mod_api.gd")
const Frame := preload("res://presentation/window_frame.gd")
const SettingsPage := "io.github.akachiina.aquarium_qol"
const Provider := "test.window_frame.provider"
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--reopen":
		var next := Runtime.new(args[1])
		var ok := next.boot() and next.window_frame_style().get("texture") is ImageTexture
		if ok:
			next.mark_boot_ready()
		quit(int(not ok))
		return
	if args.size() == 2 and args[0] in ["--legacy-title-art", "--missing-title-art"]:
		var game := args[1].path_join("game") if args[0] == "--legacy-title-art" else args[1].path_join("absent-game")
		var next := Runtime.new(args[1], game)
		var ok := next.boot()
		if ok:
			var style := next.window_frame_style()
			ok = (style.get("panels", {}).size() == 4) if args[0] == "--legacy-title-art" else style.is_empty()
			ok = next.mark_boot_ready() and ok
		quit(int(not ok))
		return
	if args.size() != 2:
		printerr("Provide the QoL and example frame provider ZIP files")
		quit(2)
		return
	var directory := "user://frame-mod-test-%d" % randi()
	var game := directory.path_join("game")
	var system := game.path_join("system")
	DirAccess.make_dir_recursive_absolute(system)
	var logo := Image.load_from_file(ProjectSettings.globalize_path("res://installation/original_art/logo.png"))
	var padded := Image.create_empty(640, 400, false, Image.FORMAT_RGBA8)
	if logo != null:
		logo.convert(Image.FORMAT_RGBA8)
		padded.blit_rect(logo, Rect2i(Vector2i.ZERO, logo.get_size()), Vector2i(43, 61))
	var runtime := Runtime.new(directory, game)
	for i in args.size():
		var id: String = [SettingsPage, Provider][i]
		var installed := runtime.import_package(args[i])
		if not installed.get("ok", false) or not runtime.set_enabled(id, true):
			printerr("Import failed: ", installed)
			quit(2)
			return
	if not runtime.boot() or not runtime.mark_boot_ready():
		quit(2)
		return
	check(runtime.window_frame_style().is_empty(), "QoL starts with the original black frame")
	var config := runtime.create_config_page(SettingsPage, "en")
	if config == null:
		quit(2)
		return
	root.add_child(config)
	var strip := config.find_child("QoLSections", true, false) as HBoxContainer
	check(strip != null and strip.get_child_count() == 4, "Four settings sections share one selector")
	if strip != null:
		for i in strip.get_child_count():
			var button := strip.get_child(i) as Button
			button.pressed.emit()
			for j in strip.get_child_count():
				var sibling := strip.get_child(j) as Button
				check(sibling.button_pressed == (i == j) and sibling.button_group == button.button_group,
					"Selecting a section keeps exactly one active state")
	_press(config, "Frames")
	_press(config, "Theme")
	check(runtime.window_frame_style().is_empty(), "Theme waits while original artwork is unavailable")
	check(logo != null and padded.save_png(system.path_join("title_logo.png")) == OK,
		"The original logo crop, padded like an atlas, is supplied separately from the package")
	check(runtime.window_frame_style().get("panels", {}).size() == 4,
		"Theme recovers without reselecting or restarting when the source becomes available")
	var picker := _find(config, func(node: Node) -> bool: return node is OptionButton) as OptionButton
	check(picker != null and picker.item_count == 2, "One list contains all QoL themes plus another mod")
	if picker != null:
		var own := 0
		for i in picker.item_count:
			if str(picker.get_item_metadata(i)).begins_with(SettingsPage + "/"):
				picker.select(i)
				picker.item_selected.emit(i)
				var theme := runtime.window_frame_style()
				var key := str(picker.get_item_metadata(i)).get_slice("/", 1)
				if key == "title_art":
					var panels: Dictionary = theme.get("panels", {})
					check(panels.size() == 4 and panels.values().all(func(t): return t is ImageTexture),
						"The original artwork is reassembled into four static, fitted panels")
					check(theme.get("inner_edge") == Color8(245, 135, 170),
						"The separator uses the original confirmation plate rule")
					check(theme.get("panels", {}).get("left") == runtime.window_frame_style().get("panels", {}).get("left"),
						"Preview and live sizing reuse the same derived texture")
				else:
					check(theme.get("texture") is CompressedTexture2D and theme.get("fit") == "cover",
						"Gradient themes use a continuous, static background")
				own += 1
		check(own == 1, "All bundled themes apply through the same selector")
		for i in picker.item_count:
			if picker.get_item_metadata(i) == Provider + "/reef":
				picker.select(i)
				picker.item_selected.emit(i)
	check(runtime.window_frame_style().get("color") == Color("#247570"), "A third-party theme applies without a second controller")
	check(Api._resolve_frame_selection({"theme": "missing/reef"}, {}).is_empty(), "Unavailable themes fall back to black")
	_press(config, "Color")
	var field := _find(config, func(node: Node) -> bool: return node is LineEdit) as LineEdit
	if field != null:
		field.text = "#59387f"
		field.text_submitted.emit(field.text)
	check(runtime.window_frame_style().get("color") == Color("#59387f"), "Custom hex color is applied")
	_press(config, "Image")
	var local := ProjectSettings.globalize_path(directory.path_join("fixture.png"))
	var original := Image.create_empty(1700, 1200, false, Image.FORMAT_RGBA8)
	original.fill(Color("#8ca7d2e0"))
	check(original.save_png(local) == OK, "Synthetic image can be created")
	_choose_file(config, local)
	var style := runtime.window_frame_style()
	var texture := style.get("texture") as ImageTexture
	check(texture != null and texture.get_width() == 1024 and texture.get_height() < 1024,
		"Selected image is reduced proportionally and cached")
	check(runtime.window_frame_style().get("texture") == texture, "Resize/preview requests reuse the same texture")
	DirAccess.remove_absolute(local)
	var jpeg := ProjectSettings.globalize_path(directory.path_join("fixture.jpeg"))
	check(original.save_jpg(jpeg, 0.8) == OK, "Synthetic JPEG can be created")
	_choose_file(config, jpeg)
	texture = runtime.window_frame_style().get("texture") as ImageTexture
	check(texture != null and texture.get_width() == 1024, "JPEG header and decode path are supported")
	DirAccess.remove_absolute(jpeg)
	var oversized := directory.path_join("invalid.png")
	var file := FileAccess.open(oversized, FileAccess.WRITE)
	file.store_buffer("89504e470d0a1a0a0000000d494844520000ffff0000ffff".hex_decode())
	file.close()
	_choose_file(config, ProjectSettings.globalize_path(oversized))
	check(runtime.window_frame_style().get("texture") == texture, "Oversized PNG does not replace an existing frame")
	var log := []
	var reopened := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/mod_window_frames.gd", "--", "--reopen", directory], log, true) == 0
	check(reopened, "A new process reloads the private image even after the original is removed")
	var restore: Callable = runtime.config_pages()[0].restore
	check(restore.call() and runtime.window_frame_style().is_empty(), "Restore clears the custom frame")
	var legacy_path := directory.path_join("data").path_join(SettingsPage).path_join("data.bin")
	var legacy := FileAccess.open(legacy_path, FileAccess.WRITE)
	check(legacy != null, "Can seed the prior experimental theme")
	if legacy != null:
		for old: String in ["folio", "ribbon", "config_waves", "seaside"]:
			legacy.store_string(JSON.stringify({"schema": 3, "frame_mode": "theme",
				"frame_theme": SettingsPage + "/" + old}))
			legacy.close()
			for mode: String in ["--legacy-title-art", "--missing-title-art"]:
				var reopened_title := OS.execute(OS.get_executable_path(), ["--headless", "--path",
					ProjectSettings.globalize_path("res://"), "--script", "res://tests/mod_window_frames.gd",
					"--", mode, directory], log, true) == 0
				check(reopened_title, "A prior choice loads local title art, or stock black if missing")
			if old != "seaside":
				legacy = FileAccess.open(legacy_path, FileAccess.WRITE)
				if legacy == null:
					check(false, "Can seed the second prior theme")
					break

	var a := Api.new("test.policy.a", "user://no_game")
	var b := Api.new("test.policy.b", "user://no_game")
	var conflict := Runtime.new(directory.path_join("conflict"))
	a._surfaces = weakref(conflict.surfaces)
	b._surfaces = weakref(conflict.surfaces)
	check(a.register_window_frame_policy("frame", func(): return {"color": Color.RED}) and
		b.register_window_frame_policy("frame", func(): return {"color": Color.BLUE}), "Two mods may offer exclusive frame policies")
	conflict.surfaces.seal(["test.policy.a", "test.policy.b"], {"test.policy.a": "a", "test.policy.b": "b"}, ConfigFile.new())
	check(conflict.window_frame_style().is_empty() and not conflict.surfaces.diagnostics("test.policy.a").is_empty(),
		"Unresolved frame control conflicts fall back to black")
	config.free()
	print("External window frames: %d failures" % failures)
	quit(int(failures > 0))


func _choose_file(node: Node, path: String) -> void:
	_press(node, "Choose image…")
	var dialog := _find(node, func(child: Node) -> bool: return child is FileDialog and not child.is_queued_for_deletion()) as FileDialog
	if dialog == null:
		check(false, "Image import uses the Godot file picker")
		return
	dialog.file_selected.emit(path)


func _press(node: Node, label: String) -> void:
	var button := _find(node, func(child: Node) -> bool: return child is Button and child.text == label) as Button
	check(button != null, "Expected button: " + label)
	if button != null:
		button.pressed.emit()


func _find(node: Node, predicate: Callable) -> Node:
	if predicate.call(node):
		return node
	for child: Node in node.get_children():
		var match_node := _find(child, predicate)
		if match_node != null:
			return match_node
	return null


func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)
