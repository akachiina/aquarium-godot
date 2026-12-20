extends SceneTree

const Locale := preload("res://mods/mod_locale.gd")
const Ui := preload("res://presentation/ui_locale.gd")
const Notice := preload("res://presentation/system_notice.gd")
const Port := preload("res://installation/ui/port_strings.gd")
const Help := preload("res://presentation/pc_help.gd")
const Assignment := preload("res://config/assignment_panel.gd")
const ColorDropdown := preload("res://config/font_color_dropdown.gd")
const Bgm := preload("res://story/story_bgm_name.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var registry := Locale.new()
	var base := Port.new("en")
	check(base.t("Choose folder") == "Choose folder", "vanilla installer fallback")
	check(registry.register("example.synthetic", "qaa", "Synthetic", {
		"aquarium.error.save.suspend_kept": "QA preserved",
		"MSG_TEST_FORMAT": "Bay %s", "MSG_TEST_INVALID": "Bay %d",
		"installer.Choose folder": "Choose harbor", "installer.INSTALL MENU": "QA setup",
		"installer.Game Folder": "Primary QA", "installer.caption.Game Folder": "Caption QA",
		"installer.Unpacking %s...": "Unpacking harbor resource %s",
		"help.source.Press me": "Synthetic help",
		"help.explicit": "Semantic help", "aquarium.native.config.help.100": "Native row",
		"config.assignment.help.28": "Choose synthetic action",
		"config.font_color.1": "Harbor blue",
		"music.track.0.title": "Synthetic track"}, {}), "synthetic catalog registration")
	Ui.select(registry, "qaa")
	check(Ui.save_error("Could not resume the suspended game. Its data was kept.") == "QA preserved", "safe suspend diagnostic is localized without changing the save decision")
	check(Notice.text_for("user://nonexistent", "en", "MSG_TEST_FORMAT", "Slot %s") % "7" == "Bay 7",
		"notice template keeps native substitution")
	check(Notice.text_for("user://nonexistent", "en", "MSG_TEST_INVALID", "Slot %s") == "Slot %s",
		"incompatible notice template falls back")
	check(base.t("INSTALL MENU") == "QA setup", "installer title is addressable on repair")
	check(base.heading_forms("Game Folder")[0] == "Primary QA" and Port.new("jp").heading_forms("Game Folder") == ["Caption QA", "Primary QA"], "installer primary and secondary heading labels are independently addressable")
	check(base.t("Choose folder") == "Choose harbor", "installer translation")
	check(base.t("Unpacking %s...") % "asset" == "Unpacking harbor resource asset", "installer formatting")
	var help := Help.new()
	root.add_child(help)
	help.present("Press me", Rect2(), Vector2(1920, 1080))
	check(help.text == "Synthetic help", "legacy help source key")
	help.present("Other text", Rect2(), Vector2(1920, 1080), null, "help.explicit")
	check(help.text == "Semantic help", "semantic help key")
	help.present("Press me", Rect2(), Vector2(1920, 1080), null, Help.row_key(99))
	check(help.text == "Synthetic help", "legacy help pack remains effective at a newly keyed call site")
	help.present("Press me", Rect2(), Vector2(1920, 1080), null, Help.row_key(100))
	check(help.text == "Native row", "stable shared button-table row wins across screens")
	check(Assignment.command_help(28, "Standard action") == "Choose synthetic action", "stable assignment command key")
	check(Assignment.command_help(27, "Standard action") == "Standard action", "other command retains source")
	check(ColorDropdown.palette_name(0, "Blue") == "Harbor blue", "one-based palette key")
	check(ColorDropdown.palette_name(1, "Pink") == "Pink", "other swatch retains source")
	check(Bgm.track_name(0, "Original track") == "Synthetic track", "track row key")
	check(Bgm.track_name(0, "").is_empty(), "nonexistent BGM title remains hidden")
	Ui.select(null, "")
	check(base.t("Choose folder") == "Choose folder", "disable restores vanilla")
	print("Native mod strings: %d failures" % failures)
	quit(int(failures != 0))

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
