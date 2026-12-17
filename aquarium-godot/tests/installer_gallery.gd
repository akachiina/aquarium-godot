extends SceneTree
## Renders the installer's component gallery and saves PNGs. Needs a window (gamescope headless for
## pictures). Usage: godot --display-driver x11 --path aquarium-godot --script res://tests/installer_gallery.gd -- --out=DIR
## Checks that the art, fonts and sounds load, then writes DIR/gallery-{menu|states}-{en|jp}-WxH.png.

const Gallery := preload("res://installation/ui/gallery.gd")
const Screen := preload("res://installation/install_screen.gd")
const Art := preload("res://installation/ui/installer_art.gd")

var _failed := false


func _initialize() -> void:
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	_check(Art.available(), "original art is present")
	for name in ["logo", "lang", "bullet", "pill_big", "pill_action", "pill_system", "field", "checkbox", "checkwindow"]:
		_check(Art.texture(name) != null, "texture " + name)
	for file in ["Fredoka.ttf", "GenJyuuGothic-P-Bold.ttf", "GenJyuuGothic-P-Heavy.ttf"]:
		_check(Art.font(file).get_font_name() != "", "font " + file)
	for sound in ["cursor", "select", "cancel"]:
		_check(AudioStreamOggVorbis.load_from_file(Art.DIR + sound + ".ogg") != null, "sound " + sound)
	if out != "":
		await _render(out)
	if DisplayServer.get_name() != "headless":
		await _window(out)
	print("installer_gallery: ", "FAILED" if _failed else "ok")
	quit(1 if _failed else 0)


func _render(out: String) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	# What the window shows with the project's 1920x1080 design size and the "expand" aspect: the design
	# box grows along whichever side the window has more of. Rendered in a SubViewport of that size.
	for window_shape: Vector2i in [Vector2i(16, 9), Vector2i(16, 10), Vector2i(21, 9), Vector2i(4, 3), Vector2i(3, 4), Vector2i(9, 19)]:
		var aspect := float(window_shape.x) / window_shape.y
		var base := Screen.design_base(aspect)
		# the design box grows from the base along whichever side the window has more of ("expand")
		var shape := Vector2i(roundi(base.y * aspect), base.y) if aspect * base.y >= base.x else Vector2i(base.x, roundi(base.x / aspect))
		for mode in (["menu", "states"] if window_shape == Vector2i(16, 9) else ["menu"]):
			for language in ["en", "jp"]:
				var port := SubViewport.new()
				port.size = shape
				port.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				root.add_child(port)
				var gallery: Control = Gallery.new()
				gallery.language = language
				gallery.show_states = mode == "states"
				port.add_child(gallery)
				for i in 10:
					await process_frame
				port.get_texture().get_image().save_png("%s/gallery-%s-%s-%dx%d.png" % [out, mode, language, shape.x, shape.y])
				port.free()


## The real window: the pointer parked at (0, 0) must not leave a button hovered, states respond to the
## pointer and the keyboard, sounds play, and the window's design box follows its shape and is restored.
func _window(out: String) -> void:
	var window := root
	var before_aspect := window.content_scale_aspect
	var before_size := window.content_scale_size
	var screen: Control = load("res://installation/install_screen.tscn").instantiate()
	screen.animate = false
	screen.setup("user://game", "", "en")
	window.add_child(screen)
	await process_frame # _ready of a node added during _initialize runs on the first frame
	screen.preview("~/Games/Aquarium", {"state": "ok", "count": 14, "need": 3 << 30, "have": 4 << 30})
	for i in 14:
		await process_frame
	var buttons: Array = screen.find_children("*", "BaseButton", true, false)
	_check(buttons.size() >= 4, "the screen has its buttons")
	for button: BaseButton in buttons:
		_check(not button.is_hovered(), "nothing starts hovered: " + str(button.name))
	_check(window.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_EXPAND, "the window grows its design box while the installer is shown")
	var install: BaseButton = screen.get("_install")
	var factor := Vector2(window.size) / window.get_visible_rect().size # logical canvas to window pixels
	var centre := install.get_global_rect().get_center() * factor
	var motion := InputEventMouseMotion.new()
	motion.position = centre
	motion.global_position = centre
	Input.parse_input_event(motion)
	for i in 14:
		await process_frame
	_check(install.is_hovered() and install.has_focus(), "the pointer over Install hovers and focuses it (one highlight)")
	_check(install.lit() and install.get("_shown_strength") > 0.5, "and it turns pink")
	_check(screen.get("_audio").played.cursor == 1 and screen.get("_audio").get("_players").cursor.stream != null, "the cursor sound played once on entering")
	if out != "":
		window.get_texture().get_image().save_png(out + "/window-hover-en.png")
	var away := InputEventMouseMotion.new()
	away.position = Vector2(2, 2)
	away.global_position = Vector2(2, 2)
	Input.parse_input_event(away)
	for i in 30:
		await process_frame
	_check(not install.is_hovered() and not install.has_focus() and install.get("_shown_strength") < 0.05, "leaving ends the hover and fades back to grey")
	var change: BaseButton = screen.get("_change")
	change.grab_focus()
	for i in 14:
		await process_frame
	_check(change.has_focus() and change.get("_shown_strength") > 0.5, "keyboard focus lights like hover")
	_check(screen.get("_audio").played.cursor == 2, "and plays the cursor sound too")
	var presses: int = screen.get("_audio").played.select
	screen.get("_pills")[0].pressed.emit()
	_check(screen.get("_audio").played.select == presses + 1, "a press plays the selection sound")
	screen.get("_pills")[1].pressed.emit()
	if out != "":
		window.get_texture().get_image().save_png(out + "/window-focus-en.png")
	screen.preview("/home/x/Games", {"state": "no_exe"})
	for i in 3:
		await process_frame
	if out != "":
		window.get_texture().get_image().save_png(out + "/window-error-en.png")
	window.size = Vector2i(540, 960)
	for i in 12:
		await process_frame
	_check(screen.get("_narrow") and window.content_scale_size == Vector2i(1200, 1200), "a tall window gets the narrow arrangement and a smaller base")
	if out != "":
		window.get_texture().get_image().save_png(out + "/window-tall-en.png")
	screen.free()
	_check(window.content_scale_aspect == before_aspect and window.content_scale_size == before_size, "the window's own scaling is restored")


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed = true
		print("FAIL ", what)
