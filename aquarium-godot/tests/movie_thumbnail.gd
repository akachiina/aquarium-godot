extends SceneTree
## Run with a disposable game root containing movie/preview.wmv (a bright short clip).
## Invoked without redrawing the canvas each frame, like a settled save card.
const Frames := preload("res://presentation/movie_frames.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments.size() != 1 or not ClassDB.class_exists("VLCMediaPlayer"):
		quit(2)
		return
	var frames := Frames.new()
	frames.setup(arguments[0])
	var canvas := Node2D.new()
	root.add_child(canvas)
	var clip := {"kind": "movie", "name": "preview.wmv", "media": "video",
		"age": 30.0, "frames": 120, "full": true}
	if frames.texture(canvas, clip, 4, true) != null:
		push_error("A new video thumbnail exposed an undecoded frame")
		quit(1)
		return
	await process_frame
	if canvas.get_child_count() != 1 or not canvas.get_child(0).muted:
		push_error("The thumbnail must create one muted decoder")
		frames.close(canvas)
		quit(1)
		return
	var player := canvas.get_child(0)
	# A different card can redraw long after this still was first requested.
	for view: Dictionary in frames._views.values():
		view.used = -100
	frames.prune()
	if frames.open_count() != 1:
		push_error("Another canvas evicted a live thumbnail's pending frame")
		quit(1)
		return
	var redraw_requested := [false]
	player.recovered_frame_ready.connect(func() -> void: redraw_requested[0] = true)
	var deadline := Time.get_ticks_msec() + 5000
	while not redraw_requested[0] and Time.get_ticks_msec() < deadline:
		await process_frame
	if not redraw_requested[0]:
		push_error("A settled thumbnail was never notified that its saved frame arrived")
		frames.close(canvas)
		quit(1)
		return
	var still := frames.texture(canvas, clip, 4, true)
	await process_frame
	var ok := still != null and not is_instance_valid(player) and frames.texture(canvas, clip, 4, true) == still
	clip.age = 90.0
	ok = ok and frames.texture(canvas, clip, 4, true) == null
	await process_frame
	frames.close(canvas)
	print("Movie thumbnail is silent, invalidated and frozen: ", ok)
	quit(0 if ok else 1)
