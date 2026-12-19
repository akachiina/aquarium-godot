extends SceneTree
## Original data are read only. All copies and derived files live in the disposable test profile.
const Reader := preload("res://presentation/nmv_reader.gd")
const Frames := preload("res://presentation/movie_frames.gd")

var failures := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + msg)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var dir := "user://movie-cache-test-%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir + "/movie")
	var path := dir.path_join("movie/clip.nmv")
	var original := "user://game/movie/wait.nmv"
	var copy := DirAccess.copy_absolute(original, path)
	check(copy == OK, "original copied only to disposable profile")
	if copy != OK:
		quit(1)
		return
	var raw := Reader.new()
	check(raw.open(path) and raw.needs_unfilter(), "no cache starts with delta source")
	var bytes := FileAccess.get_file_as_bytes(path)
	var stamp := Reader._prepared_path(path, bytes.size())
	var count := [0]
	Reader.prepare_delta_movies(dir + "/movie", func() -> bool:
		count[0] += 1
		return count[0] > 3)
	check(not FileAccess.file_exists(stamp), "cancelled partial never published")
	var frames := Frames.new()
	frames.setup(dir)
	var canvas := Node2D.new()
	root.add_child(canvas)
	var layer := {"name":"clip.nmv", "media":"nmv", "age":50.0, "frames":54}
	var t := Time.get_ticks_usec()
	var tex := frames.texture(canvas,layer)
	print("First uncached frame enqueued in %.2f ms" % ((Time.get_ticks_usec()-t)/1000.0))
	check(tex == null, "cold fallback does not decode synchronously")
	var until := Time.get_ticks_msec()+10000
	while tex == null and Time.get_ticks_msec()<until:
		await process_frame
		tex = frames.texture(canvas,layer)
	check(tex != null, "fallback frame available")
	frames.close()
	frames.texture(canvas,layer)
	frames.close()
	await create_timer(0.9).timeout
	check(frames.open_count()==0, "close while decoding does not reopen view")
	t = Time.get_ticks_usec()
	Reader.prepare_delta_movies(dir + "/movie", func() -> bool: return false)
	print("One-time normalization JP: %.1f ms, source %d, prepared %d bytes" %
		[(Time.get_ticks_usec()-t)/1000.0, bytes.size(), FileAccess.open(stamp, FileAccess.READ).get_length()])
	var cached := Reader.new()
	check(cached.open(path) and not cached.needs_unfilter(), "cached mode recognized")
	var samples: Array[float] = []
	for frame in cached.frame_count():
		t = Time.get_ticks_usec()
		check(cached.frame_image(frame) != null, "decoded frame")
		samples.append((Time.get_ticks_usec()-t)/1000.0)
	samples.sort()
	print("Prepared JP frame decode VM ms P50 %.2f P95 %.2f max %.2f" % [samples[10],samples[19],samples[20]])
	# Same valid layout under a new size stamp must not select an earlier cache entry.
	var other := FileAccess.open(path, FileAccess.WRITE)
	other.store_buffer(bytes)
	other.store_buffer("GraS".to_ascii_buffer())
	other.store_32(901)
	other.close()
	check(cached.open(path) and cached.needs_unfilter() and cached.frame_count()==22, "changed source invalidates cache")
	canvas.queue_free()
	print("story_movie_cache: ", "OK" if failures==0 else "%d FAILED"%failures)
	quit(1 if failures else 0)
