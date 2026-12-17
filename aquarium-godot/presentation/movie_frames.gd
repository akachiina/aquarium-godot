extends RefCounted
## The pictures of the story's movie objects, one at a time. An NMV keeps one decoded frame and one
## texture; a video keeps one VLC player. Views are opened on first use and closed when no picture
## has asked for them for a few frames. The model's clock (a layer's age, in engine frames) says
## which frame is due; nothing here decides when a movie ends.

const NmvReader := preload("res://presentation/nmv_reader.gd")
const MoviePlayer := preload("res://presentation/movie.gd")
const KEEP_FRAMES := 10

var _root := ""
var _views := {} # file name -> {reader|player, texture, frame, used}
var _warned := false
var _failed := {} # names that could not be opened: not tried again every frame


func setup(root: String) -> void:
	if root != _root:
		close()
		_failed.clear()
		_root = root


## The texture holding what `layer` shows at its age, or null while there is none (the caller then
## draws nothing). NMV textures hold the rows bottom-up: draw them with a negative height.
func texture(canvas: Node, layer: Dictionary) -> Texture2D:
	var name: String = layer.name
	if _failed.has(name):
		return null
	var view: Variant = _views.get(name)
	if view == null:
		view = _open(canvas, layer)
		if view == null:
			_failed[name] = true
			return null
		_views[name] = view
	view.used = Engine.get_frames_drawn()
	if layer.media == "nmv":
		var wanted: int = view.reader.frame_at(float(layer.get("age", 0.0)) * 1000.0 / 60.0)
		if wanted != view.frame:
			var image: Image = view.reader.frame_image(wanted)
			if image != null:
				if view.texture == null:
					view.texture = ImageTexture.create_from_image(image)
				else:
					(view.texture as ImageTexture).update(image)
				view.frame = wanted
		return view.texture
	return view.player.texture() if view.player.is_inside_tree() else null


## Closes what nothing has drawn for a few frames.
func prune() -> void:
	var now := Engine.get_frames_drawn()
	for name: String in _views.keys():
		if now - int(_views[name].used) > KEEP_FRAMES:
			_close(name)


func close() -> void:
	for name: String in _views.keys():
		_close(name)


## Bytes held by decoded frames and their textures.
func memory_bytes() -> int:
	var total := 0
	for view: Dictionary in _views.values():
		if view.has("reader"):
			total += view.reader.memory_bytes() * 2
	return total


func open_count() -> int:
	return _views.size()


func _open(canvas: Node, layer: Dictionary) -> Variant:
	var path := _root.path_join("movie").path_join(str(layer.name))
	if layer.media == "nmv":
		var reader := NmvReader.new()
		if not reader.open(path):
			push_warning("Movie %s cannot be read: %s" % [layer.name, reader.error])
			return null
		return {"reader": reader, "texture": null, "frame": -1, "used": 0}
	var player := MoviePlayer.new()
	player.loop = false
	player.muted = not layer.get("full", false) # only a full-screen video has sound
	player.volume_percent = float(layer.get("volume", 100))
	player.offscreen = true
	if not player.prepare(path):
		if not _warned:
			_warned = true
			var why := "the bundled VLC decoder is missing on this platform" if not ClassDB.class_exists("VLCMediaPlayer") \
				else "the file cannot be opened"
			push_warning("Video %s is not shown: %s. The programmer has a nap. Hold out! Programmer!" % [layer.name, why])
		return null
	canvas.add_child.call_deferred(player) # a draw pass cannot change the tree
	var late_ms := int(float(layer.get("age", 0.0)) * 1000.0 / 60.0)
	if late_ms > 100:
		player.seek(late_ms)
	return {"player": player, "used": 0}


func _close(name: String) -> void:
	var view: Dictionary = _views[name]
	if view.has("reader"):
		view.reader.close()
	elif is_instance_valid(view.player):
		view.player.queue_free()
	_views.erase(name)
