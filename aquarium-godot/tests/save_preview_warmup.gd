extends SceneTree
## No original assets: priority and preparation are verified before any canvas draws.
const Saves := preload("res://story/story_saves.gd")
const Runner := preload("res://story/story_runner.gd")
const Warmup := preload("res://story/save_preview_warmup.gd")
const Menu := preload("res://story/story_save_menu.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Cache := preload("res://presentation/asset_cache.gd")

class ProbeVisuals extends Visuals:
	var requested: Array = []

	func request_thumbnail(picture: Dictionary, priority := 1) -> void:
		requested.append([picture, priority])


var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var saves := Saves.new("user://save-preview-warmup-%d" % OS.get_process_id())
	for slot in range(1, Saves.TOTAL_SLOTS + 1):
		saves._slots[slot] = {"snapshot": {
			"version": 2, "language": "en", "scene": "warmup_test", "beat": "warmup_test:%04d" % slot,
			"text_complete": true, "entry": {}, "choices": [], "flags": {}, "history": []}, "saved_at": float(slot)}
	var warm := Warmup.new()
	var cards := saves.cards
	warm.prepare(saves, "jp", 0)
	check(cards._queue.size() == 12, "Only one real grid page is prefetched")
	var cold: Dictionary = saves.display_source(25).snapshot
	var cold_key := cards.lookup_key(cold, "en")
	cards.request(cold, "en", cold_key)
	check(cards._next_job() == cold_key, "Visible page work outranks speculative cards")
	var visible: Dictionary = saves.display_source(1).snapshot
	var visible_key := cards.lookup_key(visible, "en")
	cards.request(visible, "en", visible_key)
	check(not cards._queue[visible_key][2], "Visible interest upgrades a queued warmup in place")
	warm.reset(saves)
	check(cards._queue.size() == 2 and cards._queue.has(cold_key) and cards._queue.has(visible_key),
		"Leaving warmup scope does not remove visible requests")
	cards._queue.clear()

	var menu := Menu.new()
	menu._page = 2
	warm.prepare(saves, "jp", menu.current_page())
	check(cards._queue.size() == 12 and cards._queue.has(cold_key) and not cards._queue.has(visible_key),
		"Reopening a retained page warms its slots rather than page one")
	warm.reset(saves)
	menu.free()

	var stamp_key := "%s/en/warmup_test" % Runner.Library.game_root
	cards._stamps[stamp_key] = "synthetic"
	cards._cards[visible_key] = {"stamp": "synthetic", "card": {"stage": {"test": "before first draw"}}}
	warm.prepare(saves, "jp", 0)
	var visuals := ProbeVisuals.new()
	warm.pump(saves, visuals, 1000)
	check(visuals.requested == [[{"test": "before first draw"}, Cache.SPECULATIVE_PRIORITY]],
		"Cached save data queues its picture before the grid exists")
	var cache := Cache.new(1024 * 1024, 2)
	var gate := Semaphore.new()
	var slow := func() -> Image:
		gate.wait()
		return Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	cache.request("warm-1", slow, Cache.SPECULATIVE_PRIORITY)
	cache.request("warm-2", slow, Cache.SPECULATIVE_PRIORITY)
	cache.pump(1)
	cache.pump(1)
	check(cache._running.size() == 1, "Only one speculative decode may occupy the workers")
	cache.request("visible", slow, 1)
	cache.pump(1)
	check(cache._running.has("visible") and not cache._running.has("warm-2"),
		"A visible picture can start alongside an already decoding warmup")
	cache.cancel_speculative()
	check(not cache._queue.has("warm-2"), "Leaving warmup scope cancels queued texture work without joining")
	gate.post(2)
	cache.shutdown()
	Visuals.release()
	print("Save preview warmup: %d failures" % failures)
	quit(int(failures != 0))


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: ", message)
