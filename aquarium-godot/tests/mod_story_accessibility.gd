extends SceneTree
const Dialogue := preload("res://story/dialogue_view.gd")
const Visuals := preload("res://story/story_stage_view.gd")
const Stage := preload("res://story/story_stage.gd")
const Runtime := preload("res://mods/mod_runtime.gd")
const ID := "io.github.akachiina.aquarium_qol"
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var sentence := "We can finish the small lantern together. I will hold the frame steady while you tie the ribbon."
	var fit := Dialogue.fit_dialogue(sentence, 1.3, true)
	check(is_equal_approx(fit.factor, 1.3), "A normal dialogue visibly grows by 30 percent")
	var long_fit := Dialogue.fit_dialogue(sentence.repeat(3), 1.3, true)
	check(long_fit.factor <= 1.3 and long_fit.factor >= 1.0, "Long dialogue never shrinks below stock")
	if long_fit.factor > 1.0:
		check(long_fit.baseline + (long_fit.lines.size() - 1) * (40 * long_fit.factor + 18) <= 1035.001,
			"An enlarged paragraph stays inside the available baseline")
	var jp := "今日は一緒に散歩しませんか。海がすごくきれいに見えるんです。".repeat(3)
	check(Dialogue.fit_dialogue(jp, 1.15, false).lines.size() > 1, "JP wraps using its own punctuation rules")

	var dark := Dialogue.reading_colors("dark")
	var light := Dialogue.reading_colors("light")
	check(dark.ink == light.background and dark.background == light.ink, "Two distinct inverse palettes")
	check(contrast_ratio(dark.ink, dark.background) >= 7.0 and contrast_ratio(light.ink, light.background) >= 7.0,
		"Both solid palette pairs exceed the high contrast reference")
	var message := preload("res://story/story_message.gd").new()
	message.set_backdrop_palette(true, dark.background)
	check(message._box.material is ShaderMaterial and message._marks.material == null,
		"Palette affects native art, not the viewed badge or other UI")
	message.set_backdrop_palette(false, light.background)
	check(message._box.material == null, "Original restores the same unmodified sprite path")
	message.free()

	var picture := {"flash": 0.9, "offsets": {Stage.SCREEN_TARGET: Vector2(18, -12), 1: Vector2(4, 5)}, "fade": 50}
	var changed := Visuals.paint_state(picture, true, true)
	check(not changed.offsets.has(Stage.SCREEN_TARGET) and changed.offsets[1] == Vector2(4, 5),
		"Camera shake is suppressed without erasing character movement")
	check(changed.flash == 0.24 and changed.fade == 50 and picture.flash == 0.9 and picture.offsets.has(Stage.SCREEN_TARGET),
		"Render preferences leave the authored state and fade untouched")
	check(Visuals.paint_state(picture, false, false) == picture, "Stock rendering stays unchanged")

	var rt := Runtime.new("user://access-test-%d" % Time.get_ticks_usec())
	check(rt.story_accessibility().is_empty(), "Vanilla has no accessibility policy")
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var ok: bool = rt.import_package(args[0]).ok and rt.set_enabled(ID, true)
		check(ok and rt.boot() and rt.mark_boot_ready(), "Exported QoL registers through normal mod boot")
		var page := rt.create_config_page(ID, "en")
		check(page != null, "QoL exposes an actual CONFIG page")
		if page != null:
			root.add_child(page)
			check(press(page, "Accessibility"), "Accessibility subtab exists in the exported package")
			for key: String in ["text_scale", "reading_palette", "reduce_motion", "reduce_flashes"]:
				var picker := page.find_child(key, true, false) as OptionButton
				if picker != null:
					picker.select(1)
					picker.item_selected.emit(1)
				else:
					check(false, "Missing selector: " + key)
			var policy := rt.story_accessibility()
			check(policy.get("text_scale") == 1.15 and policy.get("reading_palette") == "dark",
				"CONFIG publishes independent dialogue size and palette")
			check(policy.get("reduce_motion") and policy.get("reduce_flashes"), "Effects can be reduced independently")
			var restore: Callable = rt.config_pages()[0].restore
			check(restore.call() and rt.story_accessibility().get("text_scale") == 1.0, "Restore keeps the stock scales")
			page.free()

	print("Story accessibility: %d failures" % failures)
	quit(int(failures > 0))

func press(node: Node, caption: String) -> bool:
	if node is Button and node.text == caption:
		node.pressed.emit()
		return true
	for child in node.get_children():
		if press(child, caption):
			return true
	return false

func check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", reason)

func contrast_ratio(a: Color, b: Color) -> float:
	var al := a.srgb_to_linear().get_luminance()
	var bl := b.srgb_to_linear().get_luminance()
	return (maxf(al, bl) + 0.05) / (minf(al, bl) + 0.05)
