extends SceneTree
## Run graphically with a disposable profile and GODOT_EDITOR_CUSTOM_FEATURES=mobile
## on desktop to exercise the mobile layout branch; this is not an Android system test.

const Settings := preload("res://config/settings.gd")
const Installer := preload("res://installation/install_screen.tscn")
var errors := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)


func run() -> void:
	if not OS.has_feature("mobile") or DisplayServer.get_name() == "headless":
		push_error("This test needs a graphical mobile or mobile-feature desktop process")
		quit(1)
		return
	var path := "user://test-mobile-window.cfg"
	DirAccess.remove_absolute(path)
	var prefs := Settings.new(path)
	check(prefs.value("window_mode") == 177, "Mobile starts in Windowed Fullscreen")
	prefs.apply_display(root)
	check(root.mode == Window.MODE_FULLSCREEN and root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_KEEP, "Fullscreen with square pixels")
	# Use the same Godot stretch/input implementation at three drawable sizes.
	root.mode = Window.MODE_WINDOWED
	var screen: Variant = Installer.instantiate()
	screen.animate = false
	screen.setup("user://missing-test-folder", "", "en")
	root.add_child(screen)
	for size_px in [Vector2i(2000, 900), Vector2i(1280, 720), Vector2i(1024, 768)]:
		root.size = size_px
		for i in 5:
			await process_frame
		var xform := root.get_final_transform()
		var scale_px: float = minf(size_px.x / 1920.0, size_px.y / 1080.0)
		var bars: Vector2 = (Vector2(size_px) - Vector2(1920, 1080) * scale_px) / 2.0
		check(root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_KEEP and root.content_scale_size == Vector2i(1920, 1080), "Installer respects mobile display preference")
		check(xform.get_scale().is_equal_approx(Vector2.ONE * scale_px) and (xform.origin - bars).length() <= 1.1, "Isotropic centered canvas: %s %s" % [size_px, xform])
		var pill: BaseButton = screen._pills[0 if screen.language == "en" else 1]
		var before: String = screen.language
		var point: Vector2 = xform * pill.get_global_rect().get_center()
		for down in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = point
			event.global_position = point
			event.pressed = down
			root.push_input(event, false)
		await process_frame
		check(screen.language != before, "Letterboxed installer hit-test at %s" % size_px)
		print("Drawable ", size_px, " canvas ", xform, " language after click=", screen.language)
	prefs.set_value("window_mode", 176)
	var reopened := Settings.new(path)
	reopened.apply_display(root)
	check(root.content_scale_aspect == Window.CONTENT_SCALE_ASPECT_IGNORE, "Explicit mobile Fullscreen still stretches")
	screen.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	print("Mobile layout errors=", errors)
	quit(1 if errors else 0)
