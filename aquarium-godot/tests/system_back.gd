extends SceneTree
## Exercise the Window signal through real input propagation, not by calling a screen's back method.
const Driver := preload("res://tests/ui_driver.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		print("System Back: skipped (no installed game)")
		quit()
		return
	var ui := Driver.new(self)
	var args := OS.get_cmdline_user_args()
	var language := "jp" if args.has("jp") else "en"
	root.size = Vector2i(1920, 1080)
	var app = (load("res://app/main.tscn") as PackedScene).instantiate()
	root.add_child(app)
	await ui.seconds(1.0)
	app._settings.set_value("ui_language", language)
	app._title()
	await ui.seconds(2.0)
	var title = app._screen
	check(not quit_on_go_back, "Automatic process termination is disabled before visiting any menu")
	root.go_back_requested.emit()
	check(app._screen == title and not app._shutting_down, "Title Back does not exit or activate END")
	title.show_message("Test notice")
	await ui.frames(2)
	root.go_back_requested.emit()
	await ui.frames(2)
	check(not title._message.visible and app._screen == title, "Back cancels the engine dialog without activating a title command")
	app._config(false)
	await ui.seconds(0.7)
	var config = app._screen
	app._settings.set_value("option_245", 245)
	config._confirm_action(12, "option_245", 245, config._back)
	var dialog = config.get_node("%Confirmation")
	check(dialog.visible, "A CONFIG confirmation is on top")
	root.go_back_requested.emit()
	check(dialog.visible and not config._closing, "Back during the confirmation entrance is ignored")
	await ui.seconds(0.5)
	root.go_back_requested.emit()
	await ui.seconds(0.5)
	check(not dialog.visible and app._screen == config and not config._closing, "A single Back dismisses just the confirmation")
	app._open_save_menu(false)
	await ui.seconds(0.6)
	check(is_instance_valid(app._save_menu), "LOAD is visible over CONFIG")
	root.go_back_requested.emit()
	await ui.seconds(1.0)
	check(app._save_menu == null and app._screen == config and not config._closing, "Back leaves LOAD without closing CONFIG below")
	root.go_back_requested.emit()
	await ui.seconds(1.0)
	check(app._screen == title, "Back returns CONFIG to its original title")
	app._choose_opening("aqu_01_01", false, true)
	await ui.seconds(0.7)
	var selector = app._screen
	root.go_back_requested.emit()
	check(app._screen == selector and selector.is_processing_input(), "The original language choice cannot be canceled")
	app._start_story({}, "", language)
	await ui.seconds(1.5)
	var story = app._screen
	check(story.scene_file_path == "res://story/story_screen.tscn", "A real story is running")
	var panels = story.get_node("Panels")
	var before: Dictionary = story.snapshot()
	root.go_back_requested.emit()
	check(not panels.visible and story._interface_hidden, "Story Back hides the message window, like the default right click")
	root.go_back_requested.emit()
	check(panels.visible and not story._interface_hidden, "The next Back restores the same message")
	check(story.snapshot().get("beat") == before.get("beat") and before.has("beat"), "Neither press advances the story")
	app._panic()
	root.go_back_requested.emit()
	check(app.has_node("PanicCover") and panels.visible and not story._interface_hidden, "Back does not act through the privacy cover")
	app.get_node("PanicCover").dismissed.emit()
	await ui.frames(2)
	story._stage.input_locked = true
	root.go_back_requested.emit()
	check(panels.visible and not story._interface_hidden, "A script's DisableInput also blocks Back")
	app.queue_free()
	await process_frame
	print("System Back ", language, ": ", failures, " failures")
	quit(int(failures > 0))
