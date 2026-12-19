extends SceneTree
## Real CONFIG GAME input and drawable frames, with the installed PC art.
const Assets := preload("res://presentation/game_assets.gd")
const Layout := preload("res://config/config_layout.gd")
const Settings := preload("res://config/settings.gd")
const Scene := preload("res://config/config_screen.tscn")
const Driver := preload("res://tests/ui_driver.gd")
var _failures := 0
var _driver: Driver


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("A renderer and disposable installed profile are required")
		quit(2)
		return
	root.size = Vector2i(1920, 1080)
	_driver = Driver.new(self)
	var settings := Settings.new("user://test-config-game-sample.cfg")
	settings.set_values({"ui_language": "en", "save_panel": 147, "quick_config_panel": 148,
		"option_150": 151, "option_152": 153, "option_154": 155, "option_156": 157, "option_167": 168, "option_169": 170, "option_258": 50,
		"menu_animation_speed": 50, "tooltips": 192})
	var layout := Layout.new()
	if not layout.load_assets("user://game", "en"):
		quit(2)
		return
	var config := Scene.instantiate()
	config.setup(layout, Assets.new("user://game"), settings, false)
	root.add_child(config)
	await create_timer(0.4).timeout
	var sample: Control = config.get_node("%GameSample")
	sample.set_process(false)
	var rect := sample.get_global_rect().grow(-2)
	var save: Control = config.get_node("Controls/Row146")
	var disable: Control = config.get_node("Controls/Row147")
	var quick: Control = config.get_node("Controls/Row148")
	var other := Vector2(40, 900)
	await _driver.move(other)
	var idle := await _picture(rect)
	await _driver.move(save.get_global_rect().get_center())
	_check(settings.value("save_panel") == 147, "Hover does not change the recorded preference")
	var pre := await _picture(rect)
	_tick(sample, 4)
	var middle := await _picture(rect)
	_tick(sample, 4)
	var open := await _picture(rect)
	_check(pre == idle and middle != idle and middle != open, "The right panel travels over distinct rendered frames")
	_check(_position(sample, "_save_x") == 1875, "The sample ends at its original 45-pixel strip")
	await _driver.move(disable.get_global_rect().get_center())
	_tick(sample, 3)
	_check(_position(sample, "_save_x") == 1892, "The right sample retracts at the original linear rate")
	await _driver.move(save.get_global_rect().get_center())
	_tick(sample, 1)
	_check(_position(sample, "_save_x") == 1887, "Re-entering reverses the motion at its current position")
	await _driver.press(save.get_global_rect().get_center())
	await _driver.move(other)
	_tick(sample, 8)
	_check(settings.value("save_panel") == 146 and _position(sample, "_save_x") == 1875,
		"Click commits the value and keeps the sample open after leaving")
	_check(_position(sample, "_quick_x") == -330, "Quick Config stays hidden at rest even when enabled")
	await _driver.move(quick.get_global_rect().get_center())
	_tick(sample, 4)
	_check(_position(sample, "_quick_x") == -92, "Quick Config follows its separate eased travel")
	_tick(sample, 4)
	_check(_position(sample, "_quick_x") == 0, "Quick Config finishes fully open")
	await _driver.move(sample.get_global_rect().get_center())
	_tick(sample, 8)
	_check(_position(sample, "_quick_x") == -330, "The pointer over the miniature gives it no additional input")
	_check(not bool(sample.call("_badge_visible")), "The stored NEW option hides the badge")
	var badge_show: Control = config.get_node("Controls/Row150")
	await _driver.move(badge_show.get_global_rect().get_center())
	_check(not bool(sample.call("_badge_visible")), "Hovering Show does not force the NEW badge on")
	await _driver.press(badge_show.get_global_rect().get_center())
	_check(bool(sample.call("_badge_visible")), "Clicking Show commits the badge preference")
	var badge_hide: Control = config.get_node("Controls/Row151")
	await _driver.move(badge_hide.get_global_rect().get_center())
	_check(not bool(sample.call("_badge_visible")), "Hovering Hide suppresses the badge without saving")
	_check(settings.value("option_150") == 150, "Hover leaves the saved NEW option enabled")
	var offsets: Array[int] = []
	for tick in [0, 12, 24, 36]:
		sample.set("_badge_tick", tick)
		offsets.append(_position(sample, "_badge_y"))
	_check(offsets == [-4, 0, 4, 0], "The NEW badge bobs in the native 48-tick cosine cycle")
	sample.set("_gauge_tick", 0)
	_tick(sample, 90)
	_check(sample.call("_gauge_pixels", 0) == 92 and sample.call("_gauge_pixels", 1) == 92,
		"Both sample gauge fills loop from left to right, even while hidden")
	_check(sample.get("_gauge_fades") == [0, 0], "Disabled gauges do not draw")
	var voices: Control = config.get_node("Controls/Row152")
	await _driver.move(voices.get_global_rect().get_center())
	_tick(sample, 8)
	_check(settings.value("option_152") == 153 and sample.get("_gauge_fades") == [8, 0],
		"Hover fades just the voice gauge halfway, without changing CONFIG")
	_tick(sample, 8)
	_check(sample.get("_gauge_fades") == [16, 0], "The message speed sets the independent 16-tick gauge fade")
	await _driver.move(other)
	_tick(sample, 16)
	_check(sample.get("_gauge_fades") == [0, 0], "Leaving the opt-in preview again fades it away")
	var bgm: Control = config.get_node("Controls/Row156")
	await _driver.move(bgm.get_global_rect().get_center())
	_tick(sample, 4)
	_check(sample.get("_bgm_ticks") == 4 and settings.value("option_156") == 157,
		"The music title slides in on hover without changing CONFIG")
	var display: Control = sample.get("_bgm")
	_check(display != null and display.get("_titles")[0] == "Pinkie Promise",
		"The sample uses the real localized track title and note glyph")
	await _driver.press(bgm.get_global_rect().get_center())
	await _driver.move(other)
	_tick(sample, 190)
	_check(sample.get("_bgm_ticks") == 8 and settings.value("option_156") == 156,
		"The enabled sample does not expire like the live story's announcement")
	await _driver.move(config.get_node("Controls/Row157").get_global_rect().get_center())
	_tick(sample, 1)
	_check(sample.get("_bgm_ticks") == 0 and settings.value("option_156") == 156,
		"Hovering Hide removes the preview at its next update without saving")
	sample.set("_standby_tick", 0)
	var start := _position(sample, "_standby_page")
	_check(sample.get("_standby_period") == 48, "The standby motif uses the 48 authored inclusive ticks")
	_tick(sample, int(sample.get("_standby_timings")[0]))
	_check(_position(sample, "_standby_page") != start,
		"The installed standby sprite advances to its next cell even while hidden")
	_check(sample.get("_standby_origin") == Vector2(1740, 1010)
		and sample.get("_viewed_origin") == Vector2(1721, 887),
		"The moving standby sprite and static viewed mark have their native origins")
	root.remove_child(config)
	config.free()
	print("CONFIG GAME sample: %d failures" % _failures)
	quit(1 if _failures else 0)


func _picture(rect: Rect2) -> int:
	await process_frame
	await RenderingServer.frame_post_draw
	return _driver.look(rect)


func _tick(sample: Control, ticks: int) -> void:
	if sample.has_method("_process"):
		for i in ticks:
			sample.call("_process", 1.0 / 60.0)


func _position(sample: Control, method: String) -> int:
	return int(sample.call(method)) if sample.has_method(method) else -9999


func _check(condition: bool, reason: String) -> void:
	if not condition:
		printerr("FAIL: ", reason)
		_failures += 1
