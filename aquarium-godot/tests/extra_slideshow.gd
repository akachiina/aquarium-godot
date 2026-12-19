extends SceneTree
## The native CSlideshowBar in a normal unlocked CG group (no Replay/Event tabs).
const Extra := preload("res://extra/extra_screen.gd")
const Progress := preload("res://story/story_progress.gd")
const Settings := preload("res://config/settings.gd")
const Driver := preload("res://tests/ui_driver.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Assets := preload("res://presentation/game_assets.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not FileAccess.file_exists("user://game/system/slideshowbar.spm"):
		print("Extra slideshow: skipped (no installed game)")
		quit()
		return
	root.size = Vector2i(1920, 1080)
	var ui := Driver.new(self)
	for language: String in ["jp", "en"]:
		var progress := Progress.new()
		for flag: int in [86, 88]:
			progress.apply({"kind": "cg", "index": flag, "value": 1})
		var extra := Extra.new()
		var path := "user://test-slideshow-%s-%d.cfg" % [language, OS.get_process_id()]
		var settings := Settings.new(path)
		if not extra.setup("user://game", language, progress, settings):
			check(false, language + " slideshow resources")
			extra.free()
			continue
		root.add_child(extra)
		extra.set_process(false) # feed the authored clock and pointer independently of the display's framerate
		var bar := extra.get_node_or_null("SlideshowBar")
		if bar == null:
			bar = extra.get("_slideshow")
		if bar == null:
			check(false, language + " live CG viewer has no slideshow panel")
			extra.queue_free()
			continue
		check(extra.open_group(0) and extra.viewing().entries.size() == 2, "two installed CGs")
		extra._advance_view(12.0)
		check(bar.speed() == 0 and not bar.visible and not bar.get_node("Row130").active,
			"default manual and unpinned, with the second pin artwork")
		extra._tick_slideshow(400.0, false)
		check(extra.viewing().index == 0, "zero speed never advances")
		bar.move_panel(Vector2(1300, 1050), 4.0, 50.0)
		check(bar.position.is_equal_approx(Vector2(1245, 1052.5556)), "triangular halfway rise at the native origin")
		bar.move_panel(Vector2(1300, 1050), 4.0, 50.0)
		check(bar.position == Vector2(1245, 1042), "strip settles at y1042 after eight ticks")
		bar.get_node("Row130").pressed.emit()
		bar.move_panel(Vector2.ZERO, 8.0, 50.0)
		check(bar.position.y == 1042 and bar.get_node("Row130").active,
			"pin holds when the pointer leaves and selects the first artwork")
		bar.get_node("Row130").pressed.emit()
		bar.move_panel(Vector2.ZERO, 8.0, 50.0)
		check(not bar.visible and bar.position.y == 1080, "unpinned bar hides")
		bar._slider.value = 32
		extra._tick_slideshow(50.0, true)
		extra._tick_slideshow(30.0, false)
		check(extra.viewing().index == 0, "hover/control pause and no advance at exactly 30")
		extra._tick_slideshow(1.0, false)
		check(extra.viewing().index == 1, "timer advances on tick 31")
		extra._advance_view(12.0)
		bar.get_node("Row133").pressed.emit()
		check(not extra.viewing().is_empty() and extra.viewing().index == 1, "explicit Next clamps at the last CG")
		bar.get_node("Row132").pressed.emit()
		check(extra.viewing().index == 0, "explicit Prev goes back")
		extra._advance_view(12.0)
		bar.get_node("Row132").pressed.emit()
		check(extra.viewing().index == 0, "explicit Prev clamps at the first CG")
		extra._tick_slideshow(31.0, false)
		extra._advance_view(12.0)
		extra._tick_slideshow(31.0, false)
		extra._advance_view(12.0)
		check(extra.viewing().is_empty() and not bar.visible, "ordinary timer returns to the CG grid after the last CG")
		if DisplayServer.get_name() != "headless":
			extra.set_process(true)
			bar._slider.value = 0
			extra.open_group(0)
			await ui.move(Vector2(960, 540))
			await ui.seconds(0.35)
			var band := Rect2(1245, 1042, 675, 38)
			var hidden_image := ui.look(band)
			await ui.move(Vector2(1252, 1059))
			await ui.seconds(0.3)
			check(bar.visible and ui.look(band) != hidden_image, "hover reveals actual panel artwork in the viewport")
			var lock := bar.get_node("Row130") as BaseButton
			await ui.press(lock.get_global_rect().get_center())
			await ui.move(Vector2(960, 540))
			await ui.seconds(0.2)
			check(bar.visible and extra.viewing().index == 0, "real pin click doesn't advance the CG and keeps art visible")
			await ui.wheel(Vector2(960, 540), false)
			await ui.wheel(Vector2(960, 540), false)
			check(extra.viewing().index == 1, "wheel navigation clamps at the last CG")
			await ui.seconds(0.25)
			await ui.key(KEY_RIGHT)
			check(extra.viewing().index == 1, "arrow navigation also clamps")
			await ui.drag(Vector2(1538, 1059), Vector2(1700, 1059))
			var restored := Settings.new(path)
			check(bar.speed() > 0 and restored.value("cg_slideshow_speed") == bar.speed(),
				"the real slider saves speed when released")
			check(settings.cg_slideshow_pinned and not restored.cg_slideshow_pinned,
				"pin is live for this session but does not persist on disk")
			bar._slider.value = 0
			var close := bar.get_node("Row131") as BaseButton
			await ui.press(close.get_global_rect().get_center())
			check(extra.viewing().is_empty(), "real close button goes back to the gallery")
		extra.queue_free()
		await process_frame
	Visuals.release()
	Assets.release()
	print("Extra slideshow: ", failures, " failures")
	quit(int(failures > 0))


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
