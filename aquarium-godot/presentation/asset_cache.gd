extends RefCounted
## Pictures built on worker threads, uploaded a few at a time on the main thread, and dropped, least
## recently used first, when they exceed the byte budget. What is pinned (on screen, or about to be)
## stays even above it.
##
## `build` is a Callable returning an Image (null when it cannot). It runs on a worker thread: it may
## read files and work on Images, nothing else.

const ALONE := 2 # references to a texture only the cache holds: its entry and the one asking

var misses := 0 ## pictures that had to be built while the main thread waited
var budget: int

var _workers: int
var _kept := {} # key -> {texture, bytes}, least recently used first
var _bytes := 0
var _dropped := {} # key -> {texture: WeakRef, bytes}: no longer kept, perhaps still held by a screen
var _queue := {} # key -> {build, priority}, not started
var _running := {} # key -> {task, priority, result}
var _ready := {} # key -> {image, priority}, built but not uploaded
var _pinned := {}
var _failed := {}


## Applies a new budget at once.
func set_budget(budget_bytes: int) -> void:
	budget = budget_bytes
	_trim()


func _init(budget_bytes: int, workers := 0) -> void:
	budget = budget_bytes
	# One core is left to the frame.
	_workers = workers if workers > 0 else clampi(OS.get_processor_count() - 1, 1, 6)


## Asks for a picture. Asking again for one still waiting makes it as urgent as the more urgent of the
## two requests (the smaller number).
func request(key: String, build: Callable, priority := 0) -> void:
	if has(key):
		_touch(key)
	elif _queue.has(key):
		_queue[key].priority = mini(_queue[key].priority, priority)
	elif _running.has(key):
		_running[key].priority = mini(_running[key].priority, priority)
	elif _ready.has(key):
		_ready[key].priority = mini(_ready[key].priority, priority)
	elif not _failed.has(key):
		_queue[key] = {"build": build, "priority": priority}


func texture(key: String) -> Texture2D:
	if not has(key):
		return null
	_touch(key)
	return _kept[key].texture


func has(key: String) -> bool:
	return _kept.has(key) or _revive(key)


func failed(key: String) -> bool:
	return _failed.has(key)


## The picture now, building it on this thread if it is not on its way: for what cannot wait.
func load_now(key: String, build: Callable) -> Texture2D:
	if has(key):
		return texture(key)
	if _failed.has(key):
		return null
	misses += 1
	_queue.erase(key)
	if _running.has(key):
		_collect(key)
	if not _ready.has(key):
		_ready[key] = {"image": build.call(), "priority": 0}
	_upload(key)
	var built := texture(key)
	_trim(key) # even one that does not fit is handed over, and counted while the caller holds it
	return built


## Once a frame: starts waiting requests, takes finished ones and uploads them for up to
## `budget_usec` (one at least), then drops what is over the budget.
func pump(budget_usec := 4000) -> void:
	for key: String in _running.keys():
		if WorkerThreadPool.is_task_completed(_running[key].task):
			_collect(key)
	var start := Time.get_ticks_usec()
	for key: String in _by_priority(_ready):
		_upload(key)
		if Time.get_ticks_usec() - start >= budget_usec:
			break
	for key: String in _by_priority(_queue):
		if _running.size() >= _workers:
			break
		_start(key)
	_trim()


func idle() -> bool:
	return _queue.is_empty() and _running.is_empty() and _ready.is_empty()


## Forgets the requests not yet started that are not among `keys`.
func keep_only(keys: Array) -> void:
	var wanted := {}
	for key: String in keys:
		wanted[key] = true
	for key: String in _queue.keys():
		if not wanted.has(key):
			_queue.erase(key)


func pin(keys: Array) -> void:
	_pinned.clear()
	for key: String in keys:
		_pinned[key] = true


## Drops what is not pinned, and the requests not yet started: for leaving what was using them.
func release_unpinned() -> void:
	_queue.clear()
	for key: String in _running.keys():
		_collect(key)
	_ready.clear()
	for key: String in _kept.keys():
		if not _pinned.has(key):
			_drop(key)


## What the cache's pictures cost, those a screen holds after being dropped included.
func bytes() -> int:
	var total := _bytes
	for key: String in _dropped.keys():
		if _dropped[key].texture.get_ref() == null:
			_dropped.erase(key)
		else:
			total += _dropped[key].bytes
	return total


## Waits for the builds under way and drops everything.
func shutdown() -> void:
	_queue.clear()
	for key: String in _running.keys():
		WorkerThreadPool.wait_for_task_completion(_running[key].task)
	_running.clear()
	_ready.clear()
	_kept.clear()
	_pinned.clear()
	_failed.clear()
	_dropped.clear()
	_bytes = 0


func _start(key: String) -> void:
	var request_: Dictionary = _queue[key]
	_queue.erase(key)
	# The worker only writes into its own dictionary, read after the task is waited for.
	var result := {}
	var build: Callable = request_.build
	var task := WorkerThreadPool.add_task(func() -> void: result.image = build.call())
	_running[key] = {"task": task, "priority": request_.priority, "result": result}


func _collect(key: String) -> void:
	var job: Dictionary = _running[key]
	WorkerThreadPool.wait_for_task_completion(job.task)
	_running.erase(key)
	_ready[key] = {"image": job.result.get("image"), "priority": job.priority}


func _upload(key: String) -> void:
	var image: Image = _ready[key].image
	_ready.erase(key)
	if image == null or image.is_empty():
		_failed[key] = true
		push_warning("Picture could not be built: " + key)
		return
	var size := image.get_data().size()
	_kept[key] = {"texture": ImageTexture.create_from_image(image), "bytes": size}
	_bytes += size


func _touch(key: String) -> void:
	var entry: Dictionary = _kept[key]
	_kept.erase(key)
	_kept[key] = entry


## Dropping what a screen holds would free nothing, and building it again would make a second copy.
## `handed` was just given out by load_now: it is dropped like one nobody holds.
func _trim(handed := "") -> void:
	var total := bytes()
	if total <= budget:
		return
	for key: String in _kept.keys():
		if _pinned.has(key) or (key != handed and _kept[key].texture.get_reference_count() > ALONE):
			continue
		total -= _kept[key].bytes
		_drop(key)
		if total <= budget:
			return


func _drop(key: String) -> void:
	_dropped[key] = {"texture": weakref(_kept[key].texture), "bytes": _kept[key].bytes}
	_bytes -= _kept[key].bytes
	_kept.erase(key)


## Takes back a dropped picture that is still alive.
func _revive(key: String) -> bool:
	if not _dropped.has(key):
		return false
	var alive: Texture2D = _dropped[key].texture.get_ref()
	var size: int = _dropped[key].bytes
	_dropped.erase(key)
	if alive == null:
		return false
	_kept[key] = {"texture": alive, "bytes": size}
	_bytes += size
	return true


static func _by_priority(entries: Dictionary) -> Array:
	var keys := entries.keys()
	# Equal priorities keep the order they were asked in.
	var order := {}
	for index in keys.size():
		order[keys[index]] = index
	keys.sort_custom(func(a: String, b: String) -> bool:
		var first: int = entries[a].priority
		var second: int = entries[b].priority
		return first < second if first != second else order[a] < order[b])
	return keys
