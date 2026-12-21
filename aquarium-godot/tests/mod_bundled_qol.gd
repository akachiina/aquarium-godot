extends SceneTree
## A package staged by the exporter must not mount until explicitly enabled.
const Runtime := preload("res://mods/mod_runtime.gd")
const ID := "io.github.akachiina.aquarium_qol"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() == 2 and args[0] == "--restore-probe":
		var reopened := Runtime.new(args[1])
		var ok: bool = reopened.boot() and not reopened.story_touch_policy().has("touch_targets")
		if ok:
			reopened.mark_boot_ready()
		quit(int(not ok))
		return
	if args.size() != 1:
		printerr("Supply the external QoL package ZIP after --")
		quit(2)
		return
	var directory := "user://qol-bundle-test-%d" % randi()
	var offered := directory.path_join("offered")
	if DirAccess.make_dir_recursive_absolute(offered) != OK 			or DirAccess.copy_absolute(args[0], offered.path_join("qol.zip")) != OK:
		printerr("Could not stage bundle fixture")
		quit(1)
		return
	var root_path := directory.path_join("profile")
	var first := Runtime.new(root_path)
	var seen := first.seed_bundled_packages(offered)
	var fresh := first.list_packages()
	if seen != PackedStringArray(["AQUARIUM QoL"]) or fresh.size() != 1 or fresh[0].enabled or fresh[0].icon == null 			or not first.boot() or first.has_active_mods():
		printerr("Bundled QoL did not remain disabled")
		quit(1)
		return
	var removed := first.remove_package(ID)
	var next := Runtime.new(root_path)
	if not removed or not next.seed_bundled_packages(offered).is_empty() or not next.list_packages().is_empty():
		printerr("A removed bundled package was reinstalled")
		quit(1)
		return
	var enabled := Runtime.new(directory.path_join("opt_in"))
	if enabled.seed_bundled_packages(offered).size() != 1 or not enabled.set_enabled(ID, true) 			or not enabled.boot() or not enabled.mark_boot_ready() or enabled.config_pages().size() != 1:
		printerr("Explicit activation did not load the external package")
		quit(1)
		return
	var restore: Callable = enabled.config_pages()[0].restore
	var host_page := enabled.create_config_page(ID, "en")
	var fallback_page := enabled.create_settings_page(ID)
	var valid := restore.is_valid() and host_page != null and fallback_page != null \
			and not _has_caption(host_page, "Restore defaults") \
			and _has_caption(fallback_page, "Restore defaults")
	valid = valid and not _has_caption(host_page, "Layout") and not _has_caption(host_page, "Left")
	var stock_targets := _button(host_page, "Original") if host_page != null else null
	if stock_targets != null:
		stock_targets.pressed.emit()
	valid = valid and stock_targets != null and not enabled.story_touch_policy().has("touch_targets")
	# Packs stay mounted for the lifetime of Godot; reboot in a fresh process.
	var probe_output := []
	var persisted := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/mod_bundled_qol.gd", "--", "--restore-probe", directory.path_join("opt_in")],
		probe_output, true) == 0
	valid = valid and persisted
	if host_page != null:
		host_page.free()
	if fallback_page != null:
		fallback_page.free()
	if not valid or not restore.call() or enabled.story_touch_policy().get("touch_targets") != "roomy":
		printerr("CONFIG Restore did not delegate to the external package")
		quit(1)
		return
	print("Bundled QoL: disabled, removal preserved, explicit activation, persistence and Restore OK")
	quit()


func _has_caption(node: Node, caption: String) -> bool:
	return _button(node, caption) != null


func _button(node: Node, caption: String) -> Button:
	if node is Button and node.text == caption:
		return node
	for child: Node in node.get_children():
		var found := _button(child, caption)
		if found != null:
			return found
	return null
