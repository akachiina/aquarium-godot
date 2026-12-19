extends SceneTree
## Exercise coalescing, pixel identity and the same setting the live story uses.
const Cache := preload("res://presentation/asset_cache.gd")
const View := preload("res://story/story_stand_view.gd")
var failures := 0
var builds := 0
var entered := Semaphore.new()
var allow := Semaphore.new()
var results := [{}, {}]


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _make() -> Image:
	builds += 1
	entered.post()
	allow.wait()
	return Image.create_empty(2, 2, false, Image.FORMAT_RGBA8)


func _run() -> void:
	var cache := Cache.new(1024)
	var pool = cache.working_images
	var job := WorkerThreadPool.add_task(func(): results[0].image = pool.obtain("shared", _make))
	entered.wait()
	var next := WorkerThreadPool.add_task(func(): results[1].image = pool.obtain("shared", _make))
	allow.post()
	allow.post()
	WorkerThreadPool.wait_for_task_completion(job)
	WorkerThreadPool.wait_for_task_completion(next)
	_check(builds == 1 and results[0].image == results[1].image, "A shared page is decoded exactly once")
	_check(pool.bytes() == 16, "Count the CPU copy separately")
	cache.set_budget(0)
	_check(pool.bytes() == 0, "Setting cache to zero discards retained CPU images")
	var reader := View.new()
	_check(reader.setup("user://game", pool), "Installed standing catalog")
	var old: Dictionary = reader._page("hubuki_u201bs.spm", 18)
	var fresh: Dictionary = reader._page("hubuki_u101bs.spm", 15)
	if not old.is_empty() and not fresh.is_empty():
		var reference: Image = reader._mix_need(old, fresh)[1].call()
		_check(pool.bytes() == 0, "Zero budget still renders without retaining decoded pages")
		cache.set_budget(256 * 1048576)
		var single: Image = reader._page_need(old)[1].call()
		var mixed: Image = reader._mix_need(old, fresh)[1].call()
		_check(mixed != null and reference != null and mixed.get_data() == reference.get_data(),
			"Every byte of the real Fubuki expression is preserved with resident pages")
		_check(reader._page_need(old)[1].call() == single and pool.bytes() <= 64 * 1048576,
			"Expression mixer reused its source and stayed under the global limit")
	else:
		_check(false, "Both real Fubuki sprite pages exist")
	cache.shutdown()
	_check(pool.bytes() == 0, "Shutdown releases working pages")
	print("stand_working_images failures=", failures)
	quit(1 if failures else 0)
