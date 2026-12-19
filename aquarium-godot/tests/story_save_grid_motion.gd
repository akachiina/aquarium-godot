extends SceneTree
## Each native Save/Load slot has its own delay; opacity is quantized to 256ths.
const Settings := preload("res://config/settings.gd")
const Menu := preload("res://story/story_save_menu.gd")
var _failures := 0


func _initialize() -> void:
	var settings := Settings.new("user://test-save-grid-motion.cfg")
	var menu := Menu.new()
	menu._settings = settings
	for data: Array in [[0, 32, 22, 54], [50, 16, 11, 27], [100, 1, 1, 2]]:
		settings.set_value("menu_animation_speed", data[0])
		menu._begin_card_entrance()
		_check(menu._card_duration() == data[1] and menu._card_delay(11) == data[2],
			"speed %d uses the original min/ramp ticks" % data[0])
		menu._opening_ticks = data[3] - 0.5
		_check(menu._card_open_progress(11) < 1.0, "the last card does not settle early")
		menu._opening_ticks = data[3]
		_check(menu._card_open_progress(11) == 1.0, "last card is full at the authored speed")
	menu.free()
	print("SAVE/LOAD grid motion: %d failures" % _failures)
	quit(int(_failures > 0))


func _check(ok: bool, note: String) -> void:
	if not ok:
		_failures += 1
		push_error(note)
