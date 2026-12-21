extends RefCounted
## The pictures of the story's movie objects, one at a time. An NMV keeps one decoded frame and one
## texture; a video keeps one VLC player. Views are opened on first use and closed when no picture
## has asked for them for a few frames. The model's clock (a layer's age, in engine frames) says
## which frame is due; nothing here decides when a movie ends.

const NmvReader := preload("res://presentation/nmv_reader.gd")
const MoviePlayer := preload("res://presentation/movie.gd")
const KEEP_FRAMES := 10
const THEORA_START_WINDOW := 6.0 # Native playback cannot catch up with an earlier model age.
# A seek at the end of a reordered WMV can yield only the decoder's black preroll picture.
# Decode a short tail to *completion*, not a guessed frame before the end.
const TERMINAL_PREROLL_MS := 1000
# All authored frames of this embedded clip have picture, including its first
# frame. VLC can expose a black initialization image before it decodes one.
# Do not infer this for other clips: authored black must still be drawn.
const CHIBI_WMV := "sdcg01b_movie2.wmv"

var _root := ""
var _views := {} # view key -> {reader|player, texture, frame, used, age}
var _warned := false
var _snapshots := {} # outgoing canvas -> {slot: frozen decoded texture}
var _failed := {} # names that could not be opened: not tried again every frame


func setup(root: String) -> void:
	if root != _root:
		close()
		_failed.clear()
		_root = root


## The texture holding what `layer` shows at its age, or null while there is none (the caller then
## draws nothing). NMV textures hold the rows bottom-up: draw them with a negative height.
func texture(canvas: Node, layer: Dictionary, slot := 0, thumbnail := false) -> Texture2D:
	var old: Dictionary = _snapshots.get(canvas.get_instance_id(), {})
	if old.has(slot):
		return old[slot]
	var name: String = layer.name
	if layer.media == "theora":
		return _native_poster(layer) if thumbnail else _native_texture(canvas, layer, slot)
	if _failed.has(name):
		return null
	var age := float(layer.get("age", 0.0))
	# An NMV can decode any frame. A VLC player has its own clock: two objects using the same
	# file, or a fresh object in a reused slot, must not inherit each other's playback position.
	var key := name if layer.media == "nmv" else "%d:%d:%s" % [canvas.get_instance_id(), slot, name]
	var view: Variant = _views.get(key)
	if view != null and layer.media != "nmv" and (age < float(view.age) or \
			(thumbnail and not is_equal_approx(age, float(view.age)))):
		_close(key)
		view = null
	if view == null:
		view = _open(canvas, layer, thumbnail)
		if view == null:
			_failed[name] = true
			return null
		if layer.media != "nmv":
			view.canvas = canvas.get_instance_id()
			view.thumbnail = thumbnail
			view.slot = slot
			view.name = name
		_views[key] = view
	view.used = Engine.get_frames_drawn()
	view.age = age
	if layer.media == "nmv":
		var wanted: int = view.reader.frame_at(age * 1000.0 / 60.0)
		if view.reader.needs_unfilter():
			# A read-only cache (or a scene reached before the boot worker finishes)
			# must not put a full-frame prefix sum on the input/render thread.
			if view.get("job") == null and wanted != view.frame and wanted != view.get("bad", -1):
				var job := DeltaFrame.new()
				view.job = job
				job.start(view, wanted)
			return view.texture
		if wanted != view.frame:
			var image: Image = view.reader.frame_image(wanted)
			if image != null:
				if view.texture == null:
					view.texture = ImageTexture.create_from_image(image)
				else:
					(view.texture as ImageTexture).update(image)
				view.frame = wanted
		return view.texture
	if not thumbnail:
		return _display_video(view, name)
	if view.get("preview") == null and _display_video(view, name) != null:
		var image: Image = view.player.snapshot()
		if image != null and not image.is_empty():
			view.preview = ImageTexture.create_from_image(image)
			view.player.queue_free()
			view.player = null
	return view.get("preview")


func _display_video(view: Dictionary, name: String) -> Texture2D:
	if not is_instance_valid(view.player) or not view.player.is_inside_tree():
		return null
	var frame: Texture2D = view.player.texture()
	if frame != null and name == CHIBI_WMV and not view.get("picture_started", false):
		if not _has_start_picture(view.player.snapshot()):
			return null
		view["picture_started"] = true
	return frame


## A handful of points inside the known bright picture distinguish the decoder's
## blank startup image without a readback from the GPU or a full-frame scan.
static func _has_start_picture(image: Image) -> bool:
	if image == null or image.is_empty():
		return false
	var extent := Vector2(image.get_size() - Vector2i.ONE)
	for sample: Vector2 in [Vector2(0.5, 0.5), Vector2(0.25, 0.25), Vector2(0.75, 0.25),
			Vector2(0.25, 0.75), Vector2(0.75, 0.75)]:
		var pixel := image.get_pixelv(Vector2i(extent * sample))
		if maxf(pixel.r, maxf(pixel.g, pixel.b)) > 0.04:
			return true
	return false


## A crossfade's outgoing picture belongs to the stage just drawn. Do not reopen a movie
## at its old clock time in another player: the texture may change while the new picture plays.
func snapshot(source: CanvasItem, outgoing: CanvasItem, layers: Dictionary) -> void:
	var stills := {}
	for slot: int in layers:
		var layer: Dictionary = layers[slot]
		if layer.kind != "movie" or layer.media == "nmv":
			continue
		var key := "%d:%d:%s" % [source.get_instance_id(), slot, layer.name]
		if _views.has(key):
			var player: Control = _views[key].player
			var image: Image
			if layer.media == "theora":
				var texture := _native_frame(player as VideoStreamPlayer)
				if texture != null:
					image = texture.get_image()
			elif _display_video(_views[key], str(layer.name)) != null:
				image = player.snapshot()
			if image != null and not image.is_empty():
				stills[slot] = ImageTexture.create_from_image(image)
		if layer.media == "theora" and not stills.has(slot):
			var poster := _native_poster(layer)
			if poster != null:
				stills[slot] = poster
	if stills.is_empty():
		_snapshots.erase(outgoing.get_instance_id())
	else:
		_snapshots[outgoing.get_instance_id()] = stills


## Closes what nothing has drawn for a few frames.
func prune(canvas: Node = null, layers: Dictionary = {}) -> void:
	var now := Engine.get_frames_drawn()
	for key: String in _views.keys():
		var view: Dictionary = _views[key]
		if canvas != null and view.get("canvas") == canvas.get_instance_id():
			var layer: Dictionary = layers.get(view.slot, {})
			if layer.get("kind") != "movie" or layer.get("name") != view.name:
				_close(key)
				continue
			if layer.get("media") == "theora" and float(layer.get("age", 0.0)) >= float(layer.frames):
				_close(key)
				continue
		# A settled card draws only on invalidation. Other canvases can keep
		# rendering while this card waits for its frame or holds the still.
		if not view.get("thumbnail", false) and now - int(view.used) > KEEP_FRAMES:
			_close(key)


func close(canvas: Node = null) -> void:
	if canvas == null:
		_snapshots.clear()
	else:
		_snapshots.erase(canvas.get_instance_id())
	for key: String in _views.keys():
		if canvas == null or _views[key].get("canvas") == canvas.get_instance_id():
			_close(key)


## Bytes held by decoded frames and their textures.
func memory_bytes() -> int:
	var total := 0
	for view: Dictionary in _views.values():
		if view.has("reader"):
			total += view.reader.memory_bytes() * 2
	return total


func open_count() -> int:
	return _views.size()


## Native Theora has no supported seek. A late first draw, a skip, or a
## restored layer displays its authored poster rather than restarting audio.
func _native_texture(canvas: Node, layer: Dictionary, slot: int) -> Texture2D:
	var age := float(layer.get("age", 0.0))
	var key := "%d:%d:%s" % [canvas.get_instance_id(), slot, layer.name]
	var view: Variant = _views.get(key)
	if view != null and (age >= float(layer.frames) or age < float(view.age)):
		_close(key)
		view = null
	if not _failed.has(layer.name) and view == null and age < float(layer.frames) and age <= THEORA_START_WINDOW:
		var stream := ResourceLoader.load(layer.name, "VideoStreamTheora") as VideoStreamTheora
		if stream != null:
			var player := VideoStreamPlayer.new()
			player.stream = stream
			player.expand = true
			player.hide() # Only the stage draws the exposed texture.
			player.volume_db = linear_to_db(maxf(float(layer.get("volume", 100)) / 100.0, 0.0001))
			_start_native.call_deferred(canvas, player)
			view = {"player": player, "canvas": canvas.get_instance_id(), "slot": slot, "name": layer.name}
			_views[key] = view
		else:
			_failed[layer.name] = true
	if view != null:
		view.used = Engine.get_frames_drawn()
		view.age = age
		var frame := _native_frame(view.player)
		if frame != null:
			return frame
	return _native_poster(layer)


func _native_poster(layer: Dictionary) -> Texture2D:
	var poster_path := str(layer.get("poster", ""))
	return ResourceLoader.load(poster_path, "Texture2D") as Texture2D if not poster_path.is_empty() else null


func _start_native(canvas: Node, player: VideoStreamPlayer) -> void:
	if not is_instance_valid(player) or player.is_queued_for_deletion():
		return
	if not is_instance_valid(canvas) or not canvas.is_inside_tree():
		player.free()
		return
	canvas.add_child(player)
	player.play()


func _native_frame(player: VideoStreamPlayer) -> Texture2D:
	if not is_instance_valid(player) or not player.is_inside_tree() or player.get_stream_position() <= 0.0:
		return null
	var frame := player.get_video_texture()
	return frame if frame != null and frame.get_width() > 0 and frame.get_height() > 0 else null


func _open(canvas: Node, layer: Dictionary, thumbnail := false) -> Variant:
	var path := _root.path_join("movie").path_join(str(layer.name))
	if layer.media == "nmv":
		var reader := NmvReader.new()
		if not reader.open(path):
			push_warning("Movie %s cannot be read: %s" % [layer.name, reader.error])
			return null
		return {"reader": reader, "texture": null, "frame": -1, "used": 0}
	var player := MoviePlayer.new()
	player.loop = false
	player.muted = thumbnail or not layer.get("full", false) or layer.get("age", 0.0) >= layer.frames
	player.volume_percent = float(layer.get("volume", 100))
	player.offscreen = true
	if not FileAccess.file_exists(path) or not player.prepare(path):
		if not _warned:
			_warned = true
			var why := "the bundled VLC decoder is missing on this platform" if not ClassDB.class_exists("VLCMediaPlayer") \
				else "the file cannot be opened"
			push_warning("Video %s is not shown: %s. The programmer has a nap. Hold out! Programmer!" % [layer.name, why])
		player.free()
		return null
	canvas.add_child.call_deferred(player) # a draw pass cannot change the tree
	var late_ms := int(float(layer.get("age", 0.0)) * 1000.0 / 60.0)
	var end_ms := int(layer.frames * 1000.0 / 60.0)
	if thumbnail:
		# Start with enough preceding pictures to reconstruct the saved clock time. The
		# static PictureBox receives a redraw as soon as this muted still is available.
		player.prepare_tail(maxi(0, mini(late_ms, end_ms) - TERMINAL_PREROLL_MS), late_ms, late_ms >= end_ms)
		if canvas is CanvasItem:
			player.recovered_frame_ready.connect((canvas as CanvasItem).queue_redraw, CONNECT_ONE_SHOT)
	elif player.muted and late_ms > 100 and late_ms > end_ms - TERMINAL_PREROLL_MS:
		player.prepare_tail(maxi(0, end_ms - TERMINAL_PREROLL_MS), late_ms, late_ms >= end_ms)
		if canvas is CanvasItem:
			player.recovered_frame_ready.connect((canvas as CanvasItem).queue_redraw, CONNECT_ONE_SHOT)
	elif late_ms > 100:
		player.seek(late_ms)
	return {"player": player, "used": 0}


func _close(key: String) -> void:
	var view: Dictionary = _views[key]
	if view.has("reader"):
		if view.get("job") == null:
			view.reader.close()
		else:
			view.closed = true # the worker owns the reader until its frame completes
	elif is_instance_valid(view.player):
		view.player.queue_free()
	_views.erase(key)

## At most one unfinished frame per open source; later requests follow the current clock rather
## than queuing obsolete frames. The queued callback owns the job even if its view has closed.
class DeltaFrame extends RefCounted:
	var task := -1

	func start(view: Dictionary, frame: int) -> void:
		task = WorkerThreadPool.add_task(func() -> void:
			var image: Image = view.reader.frame_image(frame)
			_publish.call_deferred(view, frame, image, self))

	func _publish(view: Dictionary, frame: int, image: Image, _keep_alive: RefCounted) -> void:
		WorkerThreadPool.wait_for_task_completion(task)
		view.job = null
		if view.get("closed", false):
			view.reader.close()
		elif image != null:
			if view.texture == null:
				view.texture = ImageTexture.create_from_image(image)
			else:
				(view.texture as ImageTexture).update(image)
			view.frame = frame
		else:
			view.bad = frame
