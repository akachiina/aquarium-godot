extends SceneTree
## Pictures are asked for by logical name and found in layers. Headless, no installed game needed.

const ROOT := "user://image-source-test"

var _failures := 0


func _initialize() -> void:
	await process_frame
	var Source: GDScript = load("res://presentation/image_source.gd")
	if Source == null:
		push_error("There is no image source")
		quit(1)
		return
	var game := ROOT.path_join("game")
	var mod := ROOT.path_join("mod")
	for folder: String in [game, mod]:
		DirAccess.make_dir_recursive_absolute(folder.path_join("visual"))
		DirAccess.remove_absolute(folder.path_join("visual/bg.png"))
	_paint(game.path_join("visual/bg.png"), Vector2i(8, 4), Color.RED)
	var before: Array = Source.layers
	var layers: Array[String] = [game]
	Source.layers = layers
	check(Source.has("visual/bg") and Source.has("visual/BG.png"), "A name, with or without .png, in any case")
	check(Source.size("visual/bg") == Vector2i(8, 4), "Its size: %s" % [Source.size("visual/bg")])
	check(Source.image("visual/bg").get_pixel(0, 0) == Color.RED, "Its pixels")
	check(not Source.has("visual/none") and Source.image("visual/none") == null
		and Source.size("visual/none") == Vector2i.ZERO and Source.resolve("visual/none").is_empty(), "A missing one")
	var first: Dictionary = Source.resolve("visual/bg")
	check(first.path == game.path_join("visual/bg.png") and first.kind == "png" and not str(first.stamp).is_empty(),
		"Where it was found: %s" % [first])
	# A layer above, as a mod would be.
	_paint(mod.path_join("visual/bg.png"), Vector2i(2, 2), Color.BLUE)
	layers = [mod, game]
	Source.layers = layers
	check(Source.size("visual/bg") == Vector2i(2, 2) and Source.image("visual/bg").get_pixel(0, 0) == Color.BLUE,
		"The upper layer wins")
	var second: Dictionary = Source.resolve("visual/bg")
	check(second.stamp != first.stamp, "And has a stamp of its own")
	_paint(mod.path_join("visual/bg.png"), Vector2i(64, 64), Color.GREEN)
	check(Source.resolve("visual/bg").stamp != second.stamp, "A changed file changes the stamp")
	# A file of its own, outside the layers.
	check(Source.image(game.path_join("visual/bg.png")).get_pixel(0, 0) == Color.RED, "A full path is taken as it is")
	# The size is read from the header alone.
	var header := FileAccess.get_file_as_bytes(game.path_join("visual/bg.png")).slice(0, 24)
	var cut := FileAccess.open(game.path_join("visual/cut.png"), FileAccess.WRITE)
	cut.store_buffer(header)
	cut.close()
	check(Source.size("visual/cut") == Vector2i(8, 4), "Without decoding the pixels")
	var result := {}
	var task := WorkerThreadPool.add_task(func() -> void: result.image = Source.image("visual/bg"))
	WorkerThreadPool.wait_for_task_completion(task)
	check(result.image != null and result.image.get_size() == Vector2i(64, 64), "A thread may ask")
	Source.layers = before
	for file: String in [game.path_join("visual/bg.png"), game.path_join("visual/cut.png"), mod.path_join("visual/bg.png"),
			game.path_join("visual"), mod.path_join("visual"), game, mod, ROOT]:
		DirAccess.remove_absolute(file)
	if _failures == 0:
		print("Image source checks passed")
	quit(1 if _failures else 0)


func _paint(path: String, size: Vector2i, colour: Color) -> void:
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	image.fill(colour)
	image.save_png(path)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
