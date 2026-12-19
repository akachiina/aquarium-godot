extends SceneTree
## SetVisual uses one native mode in the low word, not a set of overlapping flags.
const Commands := preload("res://installation/story_commands.gd")
const Library := preload("res://story/story_library.gd")
const Stage := preload("res://story/story_stage.gd")
const Visuals := preload("res://story/story_visuals.gd")
const WARM_ROWS := {"append": [87, 734], "aqu_02_11": [415], "aqu_02_10": [9],
	"aqu_02_13": [2], "aqu_01_13": [714], "aqu_02_15": [287], "aqu_03_10": [201]}
var failures := 0


func _initialize() -> void:
	await process_frame
	var gray: Dictionary = Commands.cue(0x98, [746, 4, 100, 100, 100])
	var normal: Dictionary = Commands.cue(0x98, [746, 100, 100, 100, 100])
	check(gray.get("gray") == true, "explicit mode 4 is grayscale")
	check(normal.get("gray") == false, "mode 100 is normal, despite containing bit 4")
	var warm: Dictionary = Commands.cue(0x98, [201, 3, 100, 100, 100])
	check(warm.get("gray") == true and warm.get("warm") == true, "mode 3 is sepia, not plain color")
	for language: String in ["jp", "en"]:
		var graph := Library.read(language, "aqu_03_04")
		if not check(graph.ok, "%s installed script loaded" % language):
			continue
		var found := false
		for beat: Dictionary in graph.nodes:
			for cue: Dictionary in beat.get("cues", []):
				if cue.c != "background" or cue.row != 746:
					continue
				found = true
				var stage := Stage.new()
				stage.play([cue])
				check(stage.background.row == 746 and not stage.background.get("gray", false),
					"%s %s displays original row 746 in color" % [language, beat.id])
		check(found, "%s has the authored row 746 scene" % language)
		for scene: String in WARM_ROWS:
			var authored := Library.read(language, scene)
			if not check(authored.ok, "%s %s installed script loaded" % [language, scene]):
				continue
			var rows := []
			for beat: Dictionary in authored.nodes:
				for cue: Dictionary in beat.get("cues", []) + beat.get("after", []):
					if cue.c == "background" and cue.row in WARM_ROWS[scene] and cue.get("warm", false):
						if not rows.has(cue.row):
							rows.append(cue.row)
			check(rows.size() == WARM_ROWS[scene].size(),
				"%s %s keeps the authored warm modes for rows %s" % [language, scene, WARM_ROWS[scene]])
			if scene == "aqu_02_13":
				var overlay := false
				for beat: Dictionary in authored.nodes:
					for cue: Dictionary in beat.get("cues", []) + beat.get("after", []):
						if cue.c == "layer" and cue.row == 319 and cue.id == 10:
							var stage := Stage.new()
							stage.play([cue])
							overlay = stage.layers[10].get("warm", false)
				check(overlay, "%s authored foreground row 319 also uses the warm mode" % language)
	if DisplayServer.get_name() != "headless":
		await render_modes()
	print("Story visual modes: %d failures" % failures)
	quit(int(failures > 0))


func render_modes() -> void:
	var visuals := Visuals.new()
	if not check(visuals.setup("user://game"), "real stages have visuals"):
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(480, 270)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var surface := Node2D.new()
	viewport.add_child(surface)
	root.add_child(viewport)
	var draw := {"picture": {}}
	surface.draw.connect(func() -> void:
		visuals.draw_picture(surface, draw.picture, Rect2(Vector2.ZERO, Vector2(viewport.size))))
	for row: int in [201, 319, 746]:
		var mode := 100 if row == 746 else 3
		var frames: Array[Image] = []
		for selected: int in [0, mode]:
			var stage := Stage.new()
			if row == 319:
				stage.play([Commands.cue(0x17D, [10, row, 0, 0, 1033,
					0 if selected == 0 else 0x40003, 100, 100, 100])])
			else:
				stage.play([Commands.cue(0x98, [row, selected, 100, 100, 100])])
			draw.picture = stage.picture()
			surface.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			frames.append(viewport.get_texture().get_image())
		var errors := 0
		var colored := 0
		for y in range(8, viewport.size.y, 14):
			for x in range(8, viewport.size.x, 14):
				var source := frames[0].get_pixel(x, y)
				var output := frames[1].get_pixel(x, y)
				var luminance := source.r * 0.299 + source.g * 0.587 + source.b * 0.114
				var expected := Color(luminance, luminance * 15.0 / 16.0, luminance * (25.0 / 32.0) * (200.0 / 255.0)) if mode == 3 else source
				if maxf(source.r, maxf(source.g, source.b)) - minf(source.r, minf(source.g, source.b)) > 0.1:
					colored += 1
				if maxf(absf(output.r - expected.r), maxf(absf(output.g - expected.g),
						absf(output.b - expected.b))) > 2.0 / 255.0:
					errors += 1
		check(colored > 100 and errors == 0, "row %d: %d chromatic samples, %d render mismatches" %
			[row, colored, errors])
	viewport.queue_free()
	await process_frame


func check(ok: bool, note: String) -> bool:
	if not ok:
		failures += 1
		push_error(note)
	return ok
