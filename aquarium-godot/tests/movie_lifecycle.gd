extends SceneTree
## Real decoded frames and sampled viewport pixels, not just is_playing().
## Run with the installed PACs, X11/physical renderer and a disposable user profile.
const Movie := preload("res://presentation/movie.gd")
var failures := 0
var submits := 0
var ends := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)


func sample(seconds: float) -> Dictionary:
	var end := Time.get_ticks_msec() + int(seconds * 1000.0)
	var pictures := {}
	var bright := 0
	var start := submits
	while Time.get_ticks_msec() < end:
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.resize(17, 11)
		pictures[hash(img.get_data())] = true
		if img.get_pixel(8, 5).get_luminance() > 0.05:
			bright += 1
	return {"distinct": pictures.size(), "lit": bright, "updates": submits - start}


func _run() -> void:
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(480, 270)
	if not Movie.decoder_available() or DisplayServer.get_name() == "headless":
		print("REQUIRES rendered display and VLC"); quit(2); return
	var view := Movie.new()
	view.muted = true
	if not view.prepare(ProjectSettings.globalize_path("user://game/movie/op_title.wmv")):
		print("Missing title media"); quit(2); return
	root.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var player: Control = view.get_child(0)
	player.connect("video_frame", func() -> void: submits += 1)
	await sample(1.5)
	var before := await sample(1.2)
	check(before.distinct > 2 and before.updates > 2, "advancing movie before suspension")
	view.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await sample(0.45)
	var clock_before := int(player.call("get_time"))
	var held := await sample(1.2)
	var clock_delta := int(player.call("get_time")) - clock_before
	check(absi(clock_delta) <= 100, "decoder time parked during suspension")
	check(held.distinct == 1 and held.updates == 0, "suspended picture frozen")
	view.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	view.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	view.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	var after := await sample(1.5)
	check(after.distinct > 2 and after.updates > 2, "same player presents different pixels after resume")
	print("MOVIE_LIFECYCLE before=", before, " held=", held, " after=", after, " paused clock delta ms=", clock_delta)
	view.set_playback_active(false)
	await sample(.6)
	view.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	view.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	var inactive := await sample(.5)
	check(inactive.updates == 0, "resume never starts an inactive movie")
	view.set_playback_active(true)
	var reopened := await sample(1.8)
	check(reopened.distinct > 2 and reopened.updates > 2, "playing again after explicit stop")
	view.set_playback_active(false)
	var released: WeakRef = weakref(player)
	view.queue_free()
	await process_frame
	await process_frame

	check(released.get_ref() == null, "old native player released")
	# A real 663 ms story video makes loop boundaries inexpensive to exercise.
	var short := Movie.new()
	short.loop = false
	short.muted = true
	check(short.prepare(ProjectSettings.globalize_path("user://game/movie/attack01.wmv")), "short story video")
	root.add_child(short)
	short.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var native: Control = short.get_child(0)
	native.connect("video_frame", func() -> void: submits += 1)
	native.connect("stopped", func() -> void: ends += 1)
	var single := await sample(2.2)
	check(ends == 1 and single.distinct > 2, "one-shot presents pixels and does not loop")
	short.set_playback_active(false) # after EOF: stop_async has no second acknowledgment
	short.set_playback_active(true)
	var replay := await sample(2.2)
	check(ends == 2 and replay.updates > 2 and replay.distinct > 2, "one-shot can be replayed after a no-op stop")
	short.loop = true
	short.set_playback_active(false)
	short.set_playback_active(true)
	var loops := await sample(3.5)
	check(ends >= 4 and loops.distinct > 2, "multiple natural loops present changing pixels")
	print("SHORT one-shot=", single, " replay=", replay, " looping=", loops, " completed=", ends)
	short.set_playback_active(false)
	short.queue_free()
	await process_frame
	await process_frame
	print("movie_lifecycle: ", failures, " failures"); quit(1 if failures else 0)
