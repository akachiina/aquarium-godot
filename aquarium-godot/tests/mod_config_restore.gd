extends SceneTree
## Exercises the shared CONFIG header with the original logical tab geometry.
const Scene := preload("res://config/config_screen.tscn")
const AtlasButton := preload("res://presentation/atlas_button.gd")
const Settings := preload("res://config/settings.gd")

var failures := 0


func _initialize() -> void:
	var screen := Scene.instantiate()
	screen._settings = Settings.new("user://config-restore-%d.cfg" % OS.get_process_id())
	var tabs: Control = screen.get_node("Tabs")
	for index in 9:
		var button := AtlasButton.new()
		button.position = Vector2(250 + 159 * index, 26)
		button.size = Vector2(148, 68)
		tabs.add_child(button)
		screen._tab_buttons.append(button)
	var restore := AtlasButton.new()
	restore.position = Vector2(1702, 40)
	restore.size = Vector2(194, 40)
	tabs.add_child(restore)
	screen._native_reset = restore
	var original_rect := restore.get_rect()
	var calls := {"restore": 0, "mount": 0}
	screen.mod_config_pages.assign([
		{"id": "test.qol", "caption": "QoL", "restore": func() -> bool:
			calls.restore += 1
			return true},
		{"id": "test.other", "caption": "Other", "restore": Callable()},
	])
	screen.mod_config_page_factory = func(_id: String) -> Control:
		calls.mount += 1
		return Control.new()
	screen._build_extension_tab()
	var mod_tab: Button = screen.get_node("Tabs/ModConfigTab")
	check(restore.get_rect() == original_rect, "Restore stays in the native slot")
	var edge := 0.0
	for button: AtlasButton in screen._tab_buttons:
		check(button.position.x >= edge, "Native tabs don't overlap")
		edge = button.position.x + button.size.x * button.scale.x
	check(edge < mod_tab.position.x and mod_tab.get_rect().end.x < restore.position.x,
			"The mod tab fits between the last native tab and Restore")

	screen._tab = screen.EXTENSION_TAB
	screen._extension_body = VBoxContainer.new()
	screen.add_child(screen._extension_body)
	screen._mount_extension_page("test.qol")
	check(restore.visible, "Opted-in mod uses header Restore")
	var callback: Callable = screen._extension_restore()
	screen._restore_extension("test.qol", callback)
	check(calls == {"restore": 1, "mount": 2}, "Only the selected page gets restored and rebuilt")
	screen._mount_extension_page("test.other")
	check(not restore.visible, "No Restore is shown for a mod without a callback")
	screen._restore_extension("test.qol", callback)
	check(calls == {"restore": 1, "mount": 3}, "A stale confirmation can't restore the previous mod")
	screen.free()
	print("CONFIG mod Restore: %d failures" % failures)
	quit(int(failures > 0))


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", label)
