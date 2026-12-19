extends SceneTree
## Video diagnostics observes real native texture submissions, including player replacement.
const Movie := preload("res://presentation/movie.gd")
const Probe := preload("res://diagnostics/video_probe.gd")
const TITLE := "user://game/movie/op_title.wmv"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not Movie.decoder_available() or not FileAccess.file_exists(TITLE):
		printerr("This test requires native VLC and installed title movie.")
		quit(2)
		return
	var path := ProjectSettings.globalize_path(TITLE)
	var first := Movie.new()
	first.muted = true
	first.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not first.prepare(path):
		first.free()
		quit(2)
		return
	root.add_child(first)
	var probe := Probe.new()
	probe.start(self)
	if not await _wait_for_video(probe, 4):
		_fail("existing player did not emit native video texture updates")
		return
	var sample := probe.sample(Time.get_ticks_usec())
	if sample.live_players != 1 or sample.player_attachments != 1 or sample.max_gap_between_submissions_ms == null:
		_fail("existing player should count only once with measurable gaps")
		return
	probe.set_paused(true)
	var prior: int = sample.texture_submissions
	await create_timer(0.25).timeout
	if probe.sample(Time.get_ticks_usec()).texture_submissions != prior:
		_fail("background updates must not enter the measurement")
		return
	first.queue_free()
	await process_frame
	probe.set_paused(false)
	if probe.sample(Time.get_ticks_usec()).live_players != 0:
		_fail("retired player remains tracked")
		return
	var second := Movie.new()
	second.muted = true
	second.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not second.prepare(path):
		second.free()
		quit(2)
		return
	root.add_child(second)
	if not await _wait_for_video(probe, prior + 4):
		_fail("new player did not emit native texture updates")
		return
	sample = probe.sample(Time.get_ticks_usec())
	if sample.live_players != 1 or sample.peak_live_players != 1 or sample.player_attachments != 2:
		_fail("unexpected player lifecycle totals")
		return
	probe.stop()
	prior = sample.texture_submissions
	await create_timer(0.25).timeout
	if probe.sample(Time.get_ticks_usec()).texture_submissions != prior:
		_fail("ended capture still observing frames")
		return
	second.queue_free()
	await process_frame
	print("Performance video probe: OK")
	quit(0)

func _wait_for_video(probe: Probe, threshold: int) -> bool:
	var until := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < until:
		var sample := probe.sample(Time.get_ticks_usec())
		if sample.texture_submissions >= threshold:
			return true
		await process_frame
	return false

func _fail(why: String) -> void:
	printerr("FAIL: ", why)
	quit(1)
