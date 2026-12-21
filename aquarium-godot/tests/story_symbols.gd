extends SceneTree
## A coordinate that is a standing sprite's live position (what the emotion macros read). The stage
## resolves it on its own clock, once per layer, so a slow script, a quick one and skipping all agree
## with the engine. No window, no files.

const Stage := preload("res://story/story_stage.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _stand() -> Dictionary:
	return {"c": "stand", "place": 107, "row": 1, "character": 0, "file": "f.spm", "page": 1, "from": 0,
		"frames": 0, "ease": 0, "wait": false}


func _walk(to: int, frames: int) -> Dictionary:
	return {"c": "stand_move", "place": 107, "x": to, "y": 0, "frames": frames, "ease": 0, "queued": false, "wait": false}


func _icon(x_offset: int) -> Dictionary:
	return {"c": "icon", "id": 500, "name": "e.spm", "page": 0,
		"x": {"stand": 107, "axis": "x", "offset": x_offset}, "y": 0}


func _icon_x(stage: Stage) -> float:
	return stage.picture().layers[500].x


func _initialize() -> void:
	# The sprite is half way when the script gets to the mark: the mark takes that position.
	var s := Stage.new()
	s.play([_stand(), _walk(100, 60), {"c": "wait", "frames": 30}, _icon(7)])
	s.advance(30.0)
	s.advance(0.0)
	_check(s.picture().layers.has(500), "the mark is placed once the wait is over")
	_check(absf(_icon_x(s) - 57.0) < 1.0, "half way: 50 + 7, not the end of the walk (%s)" % _icon_x(s))

	# A later move of the same mark to the same symbol keeps what was read, however far the sprite got.
	s = Stage.new()
	var move := {"c": "move", "id": 500, "frames": 0, "x": {"stand": 107, "axis": "x", "offset": 7}, "y": 0,
		"queue": false, "wait": false}
	s.play([_stand(), _walk(100, 60), {"c": "wait", "frames": 30}, _icon(7), {"c": "wait", "frames": 30}, move])
	s.advance(30.0)
	s.advance(30.0)
	_check(absf(_icon_x(s) - 57.0) < 1.0, "the move reuses the first reading (%s)" % _icon_x(s))

	# Skipping lands the sprite first: the mark sits at the end of the walk.
	s = Stage.new()
	s.play([_stand(), _walk(100, 60), {"c": "wait", "frames": 30}, _icon(7)])
	s.complete()
	_check(absf(_icon_x(s) - 107.0) < 1.0, "skipped: 100 + 7 (%s)" % _icon_x(s))

	# A walk that is over before the script gets there, and a sprite that is not on the stage.
	s = Stage.new()
	s.play([_stand(), _walk(100, 10), {"c": "wait", "frames": 30}, _icon(7)])
	s.advance(30.0)
	_check(absf(_icon_x(s) - 107.0) < 1.0, "a short walk is over: 107")
	s = Stage.new()
	s.play([_icon(7)])
	_check(absf(_icon_x(s) - 7.0) < 0.01, "no sprite: the offset alone")

	# SetSpriteObject: one fixed entry of a sequence, placed like any mark.
	var Commands: GDScript = load("res://installation/story_commands.gd")
	var cue: Variant = Commands.cue(0x176, [501, "FeelIcon_X.spm", 1, 2, 624, 15, 1])
	_check(cue == {"c": "icon", "id": 501, "name": "feelicon_x.spm", "page": 1, "cell": 2, "x": 624, "y": 15},
		"0x176 is an icon with a cell: %s" % [cue])
	_check(Commands.cue(0x176, [501, "x.spm", 1, 2, 624, 15, 0]) == null, "an unknown flag is not guessed")
	s = Stage.new()
	s.play([cue])
	_check(s.picture().layers[501].cell == 2, "the layer keeps its cell")

	# A sprite placed relative to the camera: its live position minus its own target, plus its offset
	# again, loses the camera and keeps the sprite.
	var Evaluator: GDScript = load("res://installation/story_evaluator.gd")
	var live := {"stand": 103, "axis": "x", "offset": 10}
	var target := {"camera": "x", "offset": 360}
	var step: Variant = Evaluator._compute(10, live, target)
	_check(step is Dictionary and step.get("minus") == "x" and step.offset == -350, "minus the camera: %s" % [step])
	var landed: Variant = Evaluator._compute(9, step, {"camera": "x", "offset": 300})
	_check(landed == {"stand": 103, "axis": "x", "offset": -50}, "plus it again: %s" % [landed])
	_check(Evaluator._compute(9, step, {"camera": "y", "offset": 1}) is Dictionary \
			and Evaluator._compute(9, step, {"camera": "y", "offset": 1}).has("unknown"), "another axis does not cancel")

	_check_pan_with_stand_move(Commands, Evaluator)

	# Flash: a white cover that rises over its duration, falls back, and a skip lands on the end.
	cue = Commands.cue(0xE9, [20, 100, 0])
	_check(cue == {"c": "filter_flash", "to": 100, "frames": 12, "wait": false}, "0xE9 is a filter flash: %s" % [cue])
	for speed: int in [0, 16, 32]:
		var filter := Stage.new()
		filter.effect_speed = speed
		filter.play([cue])
		filter.advance(6.0)
		_check(is_equal_approx(filter.flash, 0.5), "A filter flash keeps its scripted time at screen speed %d" % speed)
		var fade_out := Stage.new()
		fade_out.effect_speed = speed
		fade_out.play([Commands.cue(0xB1, [20, 0])])
		fade_out.advance(6.0)
		var expected := 1.0 if speed == 32 else 8.0 / (32 - speed)
		_check(is_equal_approx(fade_out.flash, expected), "A white fade still follows screen speed %d" % speed)
	s = Stage.new()
	s.play([cue, {"c": "wait", "frames": 12}, Commands.cue(0xE9, [20, 0, 0])])
	_check(s.picture().get("flash", 0.0) == 0.0, "no flash at the start")
	s.advance(6.0)
	_check(absf(s.picture().get("flash", 0.0) - 0.5) < 0.05, "half way up: %s" % [s.picture().get("flash")])
	s.advance(6.0)
	_check(absf(s.picture().get("flash", 0.0) - 1.0) < 0.01, "at full intensity")
	s.advance(12.0)
	_check(s.picture().get("flash", 0.0) == 0.0 and not s.picture().has("flash"), "back to nothing, and out of the picture")
	s = Stage.new()
	s.play([cue])
	s.complete()
	_check(s.picture().get("flash", 0.0) == 1.0, "skipped: it lands on its intensity")
	var s2 := Stage.new()
	s2.restore(s.state())
	_check(s2.picture().get("flash", 0.0) == 1.0, "a save keeps it")

	_check_flash_in(Commands)

	# MirrorObject: a layer flag, set at once.
	cue = Commands.cue(0x1A1, [501, 1, 0])
	_check(cue == {"c": "mirror", "id": 501, "x": true, "y": false}, "0x1A1 is a mirror: %s" % [cue])
	_check(Commands.cue(0x1A1, [501, 2, 0]) == null, "an unknown bit is not guessed")
	s = Stage.new()
	s.play([{"c": "icon", "id": 501, "name": "e.spm", "page": 0, "x": 0, "y": 0}, cue])
	_check(s.picture().layers[501].get("mirror_x", false), "the layer is mirrored")

	# The cast on the ship has no FadeObject call. All three must already be visible
	# on the first frame; a normal emotion mark stays hidden pending its own fade.
	s = Stage.new()
	for args: Array in [[20, "MARINE_3_2.spm", 0, 0, 250, 0], [21, "AQUA_1.spm", 0, 1300, 0, 0],
			[22, "FUBUKI_1.spm", 0, 1300, 500, 0], [500, "feelicon_x.spm", 0, 200, 100, 1]]:
		s.play([Commands.cue(0x175, args)])
		_check(s.picture().layers[args[0]].alpha == (1.0 if args[5] == 0 else 0.0), "creation alpha of %s" % args[1])
	# SetAnimeObject with flag bit 8 (8 | 1) is pinned to the screen: the camera's world does not move it.
	cue = Commands.cue(0x175, [12, "WAIT_2.spm", 1, 0, 0, 9])
	_check(cue.get("screen", false), "flag 9 pins the object to the screen: %s" % [cue])
	_check(not Commands.cue(0x175, [12, "FeelIcon_x.spm", 0, 5, 6, 1]).has("screen"), "flag 1 stays in the world")
	s = Stage.new()
	s.play([cue])
	_check(s.picture().layers[12].get("screen", false), "the layer keeps it")
	var s3 := Stage.new()
	s3.restore(s.state())
	_check(s3.picture().layers[12].get("screen", false), "and a save does")

	# RuleFlashIn/Out and MosaicFlashIn reveal or cover through white; BGMFadePlay starts a track.
	_check(Commands.cue(0xDB, [50, 2 | 65536, 0]) == {"c": "wipe", "rule": 3, "frames": 30, "wait": true, "close": true,
		"flip_x": true, "white": true}, "RuleFlashOut closes through white")
	_check(Commands.cue(0xDA, [50, 2, 0]).get("white", false) and not Commands.cue(0xDA, [50, 2, 0]).has("invert"),
		"RuleFlashIn reveals from white")
	_check(Commands.cue(0xDC, [50, 4 | 65536, 0]) == {"c": "crossfade", "mask": 5, "frames": 30, "wait": true, "flip_x": true}
		and Commands.cue(0xDC, [50, 4 | 524288, 0]) == null, "RuleCrossFade comes in through its rule")
	_check(Commands.cue(0x20C, [3, 100, 100, 0, 0, 100, 0]) ==
		{"c": "music", "track": 3, "frames": 60, "volume": 100, "from": 0}, "BGMFadePlay keeps its incoming level and duration")
	var white := Stage.new()
	white.play([Commands.cue(0xDB, [50, 2 | 65536, 0])])
	_check(white.flash == 1.0 and white.fade == 0.0, "a white cover leaves the white flash up")
	_check_mosaic(Commands)

	_check_screen_shake(Commands)

	# WaitShakeObject with 0 holds the timeline until the object's shake is over; skipping ends it.
	var shaking := Stage.new()
	shaking.play([{"c": "object", "id": 24, "name": "x.png", "x": 0, "y": 0, "mask": false},
		Commands.cue(0x18F, [24, 50, 1, 40, 3, 0, 0]), Commands.cue(0x1BA, [24, 0]), {"c": "wait", "frames": 1}])
	_check(shaking.busy(), "the shake holds the timeline")
	shaking.complete()
	_check(not shaking.busy(), "skipping lets it go")

	print("story_symbols: ", "OK" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed > 0 else 0)


func _check_mosaic(commands: GDScript) -> void:
	var reveal: Dictionary = commands.cue(0xC5, [100, 0])
	_check(reveal == {"c": "mosaic_reveal", "frames": 60, "wait": true}, "MosaicFlashIn keeps its own cue")
	_check(commands.cue(0xC6, [100, 0]) == {"c": "flash", "frames": 60, "to": 100, "wait": true},
		"MosaicFlashOut remains out of scope")
	var stage := Stage.new()
	stage.play([commands.cue(0xB1, [0, 0])])
	stage.play([reveal, {"c": "window", "open": true}])
	_check(stage.get("mosaic_level") == 256 and stage.flash == 0.0 and stage.fade == 0.0,
		"The mosaic starts from white without baking a white cover into the sample")
	stage.advance(0.5)
	_check(stage.get("mosaic_level") == 256, "Mosaic level is sampled on whole original ticks")
	var elapsed := 0.5
	for sample: Vector2i in [Vector2i(15, 192), Vector2i(30, 128), Vector2i(45, 64), Vector2i(59, 5), Vector2i(60, 0)]:
		stage.advance(sample.x - elapsed)
		elapsed = sample.x
		_check(stage.get("mosaic_level") == sample.y and stage.window == (sample.x == 60),
			"Mosaic clock and wait at tick %d" % sample.x)

	for speed: int in [0, 32]:
		stage = Stage.new()
		stage.effect_speed = speed
		stage.play([reveal])
		_check((stage.get("mosaic_level") == (256 if speed == 0 else 0)) and stage.busy() == (speed == 0),
			"Mosaic respects CONFIG effect speed %d" % speed)
		if speed == 0:
			stage.advance(60)
			_check(stage.get("mosaic_level") == 128 and stage.busy(), "The lowest speed takes twice as long")
			stage.click()
			_check(stage.get("mosaic_level") == 128 and stage.busy(), "A regular click does not bypass the cue's wait")
			stage.complete()
			_check(stage.get("mosaic_level") == 0 and not stage.busy(), "Skipping removes the mosaic and its wait")
	stage = Stage.new()
	stage.play([commands.cue(0xC5, [100, 1]), commands.cue(0xA3, []), {"c": "window", "open": true}])
	_check(stage.busy() and not stage.window, "WaitVisual includes a nonblocking mosaic")
	stage.advance(60)
	_check(stage.window and stage.get("mosaic_level") == 0, "WaitVisual resumes after the mosaic without residue")
	stage.play([reveal])
	stage.restore(stage.state())
	_check(stage.get("mosaic_level") == 0 and not stage.busy(), "A restored stage does not keep a passing mosaic")


func _check_flash_in(commands: GDScript) -> void:
	# aqu_01_01:0032 crosses to white before setting the new background and calling FlashIn.
	var stage := Stage.new()
	stage.play([commands.cue(0xD9, [100, 0, 0])])
	stage.finish_blocking()
	stage.play([commands.cue(0x98, [805, 0, 100, 100, 100]), commands.cue(0xB4, [200, 0])])
	stage.finish_blocking()
	stage.play([commands.cue(0x98, [714, 0, 100, 100, 100]), commands.cue(0xB0, [100, 0])])
	_check(stage.flash == 1.0 and stage.fade == 0.0 and stage.busy(), "FlashIn reveals from white even without FlashOut")
	stage.advance(30.0)
	_check(is_equal_approx(stage.flash, 0.5) and stage.fade == 0.0 and stage.busy(),
		"FlashIn is still white halfway through the scene's 60 ticks")
	stage.advance(30.0)
	_check(stage.flash == 0.0 and stage.fade == 0.0 and not stage.busy(), "FlashIn ends on the original colors")

	# Control: ordinary FadeIn still starts black, with no prior cover.
	stage.play([commands.cue(0xAE, [100, 0])])
	_check(stage.flash == 0.0 and stage.fade == 1.0 and stage.busy(), "FadeIn still starts black")
	stage.complete()
	_check(stage.flash == 0.0 and stage.fade == 0.0 and not stage.busy(), "Skipping FadeIn clears the cover")

	# append and the other scenes that already put up a preceding FlashOut still reveal in white.
	stage.play([commands.cue(0xB1, [30, 0])])
	stage.finish_blocking()
	_check(stage.flash == 1.0 and stage.fade == 0.0, "FlashOut still leaves a white cover")
	stage.play([commands.cue(0xB0, [30, 0])])
	stage.advance(9.0)
	_check(is_equal_approx(stage.flash, 0.5) and stage.fade == 0.0, "FlashIn after FlashOut still removes the white cover")
	stage.complete()
	_check(stage.flash == 0.0 and stage.fade == 0.0 and not stage.busy(), "Skipping FlashIn clears the cover")

func _check_screen_shake(commands: GDScript) -> void:
	# Real aqu_01_01:0214: 30 ticks, both draw scopes and a new random angle per tick.
	var cue: Dictionary = commands.cue(0xF0, [50, 1, 8, 1, 0])
	var abrupt := Stage.new()
	var split := Stage.new()
	# The port's own RNG seed is only injected in tests, never written to saves.
	for stage: Stage in [abrupt, split]:
		var rng: RandomNumberGenerator = stage.get("_screen_shake_random")
		if rng != null:
			rng.seed = 7620
		stage.play([cue])
	var angles := {}
	var off_diagonal := false
	var peak_first := 0.0
	var peak_last := 0.0
	for tick: int in range(30):
		var at: Vector2 = split.picture().offsets.get(Stage.SCREEN_TARGET, Vector2.ZERO)
		var amp := 8 - int(8.0 * float(tick + 1) / 30.0)
		_check(at == Vector2(Vector2i(at)) and at.length() < float(amp) + 0.01,
			"The random screen shake stays inside its decaying integer radius: tick %d, %s" % [tick, at])
		if at != Vector2.ZERO:
			angles[at.sign()] = true
		if not is_equal_approx(at.x, at.y):
			off_diagonal = true
		if tick < 8:
			peak_first = maxf(at.length(), peak_first)
		if tick >= 22:
			peak_last = maxf(at.length(), peak_last)
		if tick == 1:
			var first: Vector2 = abrupt.picture().offsets.get(Stage.SCREEN_TARGET, Vector2.ZERO)
			_check(at == first, "The first direction is used for both starting updates at period 1")
		if tick == 8:
			abrupt.advance(8.0)
			_check(abrupt.picture().offsets.get(Stage.SCREEN_TARGET, Vector2.ZERO) == at,
				"The same elapsed time gives the same offset regardless of advance chunking or picture reads")
		split.advance(0.75)
		split.picture()
		split.advance(0.25)
	_check(off_diagonal and angles.size() >= 4 and peak_first > peak_last,
		"Screen shake visits different directions, not just one diagonal, with decreasing reach")
	_check(not split.picture().offsets.has(Stage.SCREEN_TARGET) and not split.animating(),
		"Screen shake leaves no offset when the native envelope ends")
	split.play([cue])
	split.complete()
	_check(not split.picture().offsets.has(Stage.SCREEN_TARGET), "Skipping clears screen shake")


func _check_pan_with_stand_move(commands: GDScript, evaluator: GDScript) -> void:
	var context: RefCounted = load("res://installation/story_import_context.gd").new()
	var places := []
	places.resize(108)
	places[107] = {"at": Vector2i(960, 1080)}
	context.catalog = {"places": places}
	context.apply(0x98, [0, 0, 100, 100, 100])
	context.apply(0x11E, [107, 1, 0, 0, 0])
	var stored_x := {"camera": "x", "offset": 400}
	context.apply(0x125, [107, 0, stored_x, 50, 0, 0])
	# The next instruction is issued while the nonblocking camera pan starts.
	context.apply(0x100, [50, {"camera": "x", "offset": -250}, {"camera": "y", "offset": 60}, 0])
	var destination: Variant = evaluator._compute(9, context.query(0x159, [107]), 120)
	context.apply(0x125, [107, 50, destination, 99999, 0, 0])
	var relative: Variant = evaluator._compute(10, context.query(0x155, [107]), context.query(0x153, [107]))
	var during: Variant = evaluator._compute(9, relative, context.query(0x159, [107]))
	_check(during == {"stand": 107, "axis": "x", "offset": 960},
		"Live position minus the captured destination and plus its offset still uses the live stand")
	context.apply(0x13F, [-1, 0])
	var settled: Variant = evaluator._compute(9, context.query(0x153, [107]), 100)
	var panning := Stage.new()
	panning.play([commands.cue(0x98, [0, 0, 100, 100, 100]), _stand(),
		commands.cue(0x125, [107, 0, stored_x, 50, 0, 0])])
	panning.play([commands.cue(0x100, [50, {"camera": "x", "offset": -250}, 60, 0]),
		commands.cue(0x125, [107, 50, destination, 99999, 0, 0]),
		commands.cue(0x175, [500, "e.spm", 0, during, 0, 1]),
		commands.cue(0x13F, [-1, 0]), commands.cue(0x175, [501, "e.spm", 0, settled, 0, 1])])
	_check(is_equal_approx(panning.picture().layers[500].x, 1360.0), "The first mark uses the sprite's position at issue time")
	panning.advance(60.0)
	var shown := panning.picture()
	_check(shown.stands[107].x == 520.0 and shown.stands[107].y == 50.0
		and shown.background.x == -250.0 and shown.background.y == 60.0,
		"The stand advances by 120, not 120 plus the camera displacement")
	_check(shown.layers[501].x == 1580.0, "The next mark anchors to the real destination, not the camera's destination")
	var restored := Stage.new()
	restored.restore(panning.state())
	_check(restored.picture().stands[107].x == 520.0 and restored.picture().layers[501].x == 1580.0,
		"Restored positions are numeric and do not capture the camera again")
