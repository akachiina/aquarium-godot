extends RefCounted
## What the commands about the window and the machine do, apart from any screen: screenshot and Fast Mode.
## Manual: the screenshot goes to a Screenshots folder (the port keeps it in the user data), Fast Mode lasts while
## the key is held. Fast Mode's factor is not measured: the original lifts the frame limit, which the port's
## delta-timed screens cannot, so time runs FAST_SCALE times quicker instead.

const FAST_SCALE := 4.0
const FOLDER := "user://screenshots"


## Saves the viewport as a PNG named by the moment; returns the path, or "" when it could not.
static func screenshot(viewport: Viewport) -> String:
	if DisplayServer.get_name() == "headless":
		return ""
	DirAccess.make_dir_recursive_absolute(FOLDER)
	var now := Time.get_datetime_dict_from_system()
	var path := "%s/aquarium_%04d%02d%02d_%02d%02d%02d_%03d.png" % [FOLDER, now.year, now.month, now.day,
		now.hour, now.minute, now.second, Time.get_ticks_msec() % 1000]
	var error := viewport.get_texture().get_image().save_png(path)
	if error != OK:
		push_warning("Could not save the screenshot: %s" % error_string(error))
		return ""
	return path


static func fast_mode(on: bool) -> void:
	Engine.time_scale = FAST_SCALE if on else 1.0
