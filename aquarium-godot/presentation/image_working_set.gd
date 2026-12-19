extends RefCounted
## Immutable CPU images used by more than one texture builder. The two pages of an
## expression change are enough; this is not another lookahead queue or GPU cache.

class Build extends RefCounted:
	var gate := Mutex.new()
	var result: Image

var _lock := Mutex.new()
var _building := {}
var _recent := {}
var _bytes := 0
var _limit := 0


func set_limit(limit: int) -> void:
	_lock.lock()
	_limit = limit
	_trim()
	_lock.unlock()


func bytes() -> int:
	_lock.lock()
	var size := _bytes
	_lock.unlock()
	return size


func clear() -> void:
	_lock.lock()
	_recent.clear()
	_bytes = 0
	_lock.unlock()


## The first caller does the work inline. Followers wait only for that active
## builder, never for another queued pool task. Unrelated pages build in parallel.
func obtain(key: String, build: Callable) -> Image:
	_lock.lock()
	var image: Image = _recent.get(key)
	if image != null:
		_recent.erase(key)
		_recent[key] = image
		_lock.unlock()
		return image
	var job: Build = _building.get(key)
	if job != null:
		_lock.unlock()
		job.gate.lock()
		image = job.result
		job.gate.unlock()
		return image
	job = Build.new()
	job.gate.lock()
	_building[key] = job
	_lock.unlock()

	image = build.call()
	_lock.lock()
	if image != null and image.get_data_size() <= _limit:
		_recent[key] = image
		_bytes += image.get_data_size()
		_trim()
	_building.erase(key)
	job.result = image
	job.gate.unlock()
	_lock.unlock()
	return image


func _trim() -> void:
	while _recent.size() > 2 or _bytes > _limit:
		var oldest: String = _recent.keys()[0]
		_bytes -= _recent[oldest].get_data_size()
		_recent.erase(oldest)
