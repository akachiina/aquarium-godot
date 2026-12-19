extends SceneTree
## SAVE/LOAD uses fewer source texels for a large cropped CG, never a smaller image of the story.
const Visuals := preload("res://story/story_visuals.gd")
const Runner := preload("res://story/story_runner.gd")
const Library := preload("res://story/story_library.gd")
const CardStore := preload("res://story/save_cards_store.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not FileAccess.file_exists("user://game/visual/zcg08a.png"):
		print("SAVE thumbnail crop: skipped (no installed game)")
		quit()
		return
	_test_frame_pump()
	_test_pending_card()
	var runner := Runner.new("jp")
	var step := runner.start()
	for _i in 500:
		if step.kind != "line" or step.line.id == "aqu_01_01:0004":
			break
		step = runner.advance()
	var picture := runner.picture()
	var renderer := Visuals.new()
	check(step.kind == "line" and step.line.id == "aqu_01_01:0004" and renderer.setup("user://game"),
		"installed opening resolves the real large background")
	var full := renderer.needs(picture)
	var cards := renderer._thumbnail_needs(picture)
	if check(not full.is_empty() and not cards.is_empty() and picture.background.row == 402, "actual visual row 402"):
		var old_key: String = full[0][0]
		var card_key: String = cards[0][0]
		check(old_key.begins_with("view:zcg08a") and card_key.begins_with(old_key + ":card:"),
			"separate namespace, so the reader's texture and camera remain full resolution")
		check(cards[0][2] == Vector2i(704, 2048), "the thumbnail retains original source origin")
		renderer.request_thumbnail(picture)
		var until := Time.get_ticks_msec() + 12000
		while not renderer.thumbnail_ready(picture) and Time.get_ticks_msec() < until:
			Visuals.cache().pump(2000)
			await process_frame
		check(renderer.thumbnail_ready(picture) and Visuals.cache().has(card_key) and not Visuals.cache().has(old_key),
			"worker prepares just the card texture")
		var cropped := Visuals.cache().texture(card_key)
		check(cropped != null and cropped.get_size() == Vector2(2140, 1205), "source ROI retains an exact texel apron")
		check(Visuals.cache().bytes() <= 10_314_800 and Visuals.cache().misses == 0,
			"uploaded a 10.3 MB ROI instead of the 42 MB image without a sync decoding miss")
		var full_texture := Visuals.cache().load_now(old_key, full[0][1])
		check(full_texture != null and full_texture.get_size() == Vector2(2880, 3645),
			"opening the story still obtains the full original")
		check(renderer._thumbnail_needs(picture)[0][0] == old_key,
			"a card reuses a resident full texture instead of requesting a second upload")
	Visuals.release()
	Library.finish_prefetches()
	print("SAVE thumbnail crop: ", failures, " failures")
	quit(int(failures > 0))


func _test_frame_pump() -> void:
	var cache := Visuals.cache()
	for key: String in ["probe:a", "probe:b"]:
		cache._ready[key] = {"image": Image.create_empty(2, 2, false, Image.FORMAT_RGBA8), "priority": 0}
	cache.pump_frame(0)
	cache.pump_frame(0)
	check(cache.has("probe:a") and not cache.has("probe:b"), "different callers do not upload twice in one frame")
	Visuals.release()


func _test_pending_card() -> void:
	var store := CardStore.new("user://test-thumbnail-pending")
	var saved := {"scene": "aqu_01_01", "beat": "aqu_01_01:0004", "choices": []}
	store.request(saved, "jp")
	var previous: Array = store._queue.values()[0]
	store.request(saved, "jp")
	check(store._queue.size() == 1 and is_same(store._queue.values()[0], previous),
		"painting the same pending card reuses the queued snapshot")
	store.finish()


func check(ok: bool, note: String) -> bool:
	if not ok:
		failures += 1
		push_error(note)
	return ok
