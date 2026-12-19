extends SceneTree

const Settings := preload("res://config/settings.gd")
const Main := preload("res://app/main.tscn")
var errors := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		errors += 1


func run() -> void:
	var expected := "jp" if OS.get_locale_language() == "ja" else "en"
	var other := "en" if expected == "jp" else "jp"
	var path := "user://device-preferences-test.cfg"
	for stored: Variant in [null, 17, "unknown", other, expected]:
		var old := ConfigFile.new()
		old.set_value("preferences", "sentinel", "untouched")
		if stored != null:
			old.set_value("preferences", "ui_language", stored)
		old.save(path)
		var prefs := Settings.new(path)
		var wanted: String = stored if stored in ["jp", "en"] else expected
		check(prefs.value("ui_language") == wanted, "Initial UI: %s" % [stored])
		var disk := ConfigFile.new()
		check(disk.load(path) == OK and disk.get_value("preferences", "ui_language") == wanted
				and disk.get_value("preferences", "sentinel") == "untouched", "Persist repaired preference only")
		check(prefs.value("window_mode") == (177 if OS.has_feature("mobile") else 178), "Platform display default")
		for mode in [176, 177, 178]:
			prefs.set_value("window_mode", mode)
			check(Settings.new(path).value("window_mode") == mode, "Preserve display selection")
	DirAccess.remove_absolute(path)
	if "--application" in OS.get_cmdline_user_args():
		var app := Main.instantiate()
		root.add_child(app)
		await process_frame
		var initial: String = app._settings.value("ui_language")
		check(root.title == title_for(initial), "Actual startup window title: " + root.title)
		if "--installed" in OS.get_cmdline_user_args():
			app._config(false)
			for code in ["jp", "en"]:
				var screen := app.get_node_or_null("ConfigScreen")
				if screen == null:
					check(false, "Cannot open installed CONFIG")
					break
				var row := "Row561" if code == "jp" else "Row562"
				(screen.get_node("Controls/" + row) as BaseButton).pressed.emit()
				await process_frame
				check(root.title == title_for(code), "CONFIG window title: " + code)
				screen = app.get_node("ConfigScreen")
				check(screen.get_node("Controls/" + row).get("active"), "CONFIG active language: " + code)
				(screen.get_node("Tabs/Row110") as BaseButton).pressed.emit()
				var expected_text := "これはサンプルメッセージです。" if code == "jp" else "This is a sample text."
				check(screen.get_node("%TextPreview").text == expected_text, "Visible TEXT preview: " + code)
				(screen.get_node("Tabs/Row107") as BaseButton).pressed.emit()
		else:
			var installer: Variant = app._screen
			check(installer.language == expected, "Installer device language")
			(installer._pills[0 if other == "jp" else 1] as BaseButton).pressed.emit()
			check(root.title == title_for(other) and Settings.new().value("ui_language") == other,
					"Installer choice changes the title and survives re-open")
		app.queue_free()
		await process_frame
	print("Device preferences: locale=", OS.get_locale(), " default=", expected, " data=", OS.get_user_data_dir(), " errors=", errors)
	quit(1 if errors else 0)


func title_for(code: String) -> String:
	return "#あくありうむ。" if code == "jp" else "#AQUARIUM"
