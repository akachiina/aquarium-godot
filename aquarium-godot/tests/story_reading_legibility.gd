extends SceneTree
## Geometry and compositing checks for opt-in reading palettes and reflow.
const Dialogue := preload("res://story/dialogue_view.gd")
const Glyphs := preload("res://story/narration_glyphs.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var mask := Image.create_empty(11, 11, false, Image.FORMAT_RGBA8)
	mask.fill_rect(Rect2i(5, 3, 1, 5), Color.WHITE)
	var glyph := Glyphs.new(FontFile.new(), Dialogue.TEXT_SIZE)
	glyph.set_halo(0, 0)
	var before := glyph.call("_outlined", mask, Color.BLACK) as Image
	for palette: String in ["dark", "light"]:
		var colors := Dialogue.reading_colors(palette)
		glyph.set_reading_style(true, colors.background)
		var painted := glyph.call("_outlined", mask, colors.ink) as Image
		check(before.get_pixel(3, 5).a == 0.0 and painted.get_pixel(3, 5).a == 1.0,
			"Reading palette supplies an outline even if CONFIG used none")
		check(painted.get_pixel(1, 5).a == 0.0, "The safeguard remains glyph-local")
		var foreground := painted.get_pixel(5, 5)
		var outline := painted.get_pixel(3, 5)
		var worst_raw := INF
		var worst_edge := INF
		for scene: Color in [Color.WHITE, Color.BLACK, Color("#eaaa79"), Color("#934ad2"), Color("#52c2bd")]:
			for opacity: float in [0.0, 0.25, 0.63, 1.0]:
				var background := scene.lerp(colors.background, opacity)
				worst_raw = minf(worst_raw, contrast(foreground, background))
				worst_edge = minf(worst_edge, contrast(background.blend(foreground), background.blend(outline)))
		check(worst_raw < 4.5, "A translucent window cannot guarantee raw fill/background contrast")
		check(worst_edge >= 7.0, "Settled neighboring core and outline samples remain distinct")
		print(palette, ": simulated worst raw %.2f:1, opaque core vs adjacent outline %.2f:1" % [worst_raw, worst_edge])
	glyph.set_reading_style(false, Color.WHITE)
	check(before.get_data() == (glyph.call("_outlined", mask, Color.BLACK) as Image).get_data(),
		"Returning to Original restores the exact native rendering")
	for line: String in [
		"Her face lit up when she realized the letter had finally arrived. She asked everyone to come and see. ".repeat(2),
		"Ela guardou a última concha na caixa e contou à irmã como tinha sido difícil encontrá-la longe da praia. ".repeat(2),
		"あの岬を越えたところに、とってもきれいな浜辺があるんです。一緒に見に行きませんか？".repeat(3),
	]:
		var fit := Dialogue.fit_dialogue(line, 1.30, " " in line, true)
		var pitch: float = Dialogue.TEXT_SIZE * fit.factor + Dialogue.TEXT_LINE_HEIGHT - Dialogue.TEXT_SIZE
		check(fit.factor >= 1.0 and fit.baseline + (fit.lines.size() - 1) * pitch <= Dialogue.SCREEN.y - 20.0,
			"Representative long EN/PT/JP paragraph remains in the viewport")
	var forced := Dialogue.fit_dialogue("one\ntwo\nthree\nfour\nfive", 1.3, true, true)
	check(is_equal_approx(forced.factor, 1.0) and forced.baseline < Dialogue.DIALOGUE_TEXT.y,
		"100 percent fallback still moves upward for a block of authored rows")
	var name := "Capitã responsável pela Expedição Atlântica do Norte"
	var name_factor := Dialogue.fit_speaker(name, 1.3)
	var width := 0
	for character in name:
		width += Dialogue.advance_of(character, name_factor)
	check(width <= Dialogue.READING_NAME_WIDTH, "Long speaker name is fitted independently")
	check(is_equal_approx(Dialogue.fit_speaker("海の姫", 1.3), 1.3), "Short JP names grow with dialogue")
	print("Story reading legibility: %d failures" % failures)
	quit(int(failures > 0))


func contrast(a: Color, b: Color) -> float:
	var x := a.srgb_to_linear().get_luminance()
	var y := b.srgb_to_linear().get_luminance()
	return (maxf(x, y) + 0.05) / (minf(x, y) + 0.05)


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
