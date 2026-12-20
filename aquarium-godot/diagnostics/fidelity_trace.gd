extends RefCounted
## Opt-in NDJSON for local comparisons. Nothing is retained in memory or enabled by default.
## "submitted" means a draw/play call was issued, not that the user saw or heard it.

static var enabled := false
static var _output: FileAccess
static var _origin := 0
static var _context := ""
static var _last := {}


static func start(path: String) -> bool:
	_output = FileAccess.open(path, FileAccess.WRITE)
	enabled = _output != null
	_origin = Time.get_ticks_usec()
	_context = ""
	_last.clear()
	if enabled:
		record("session", "aquarium", {"schema": 1})
	return enabled


static func stop() -> void:
	enabled = false
	_output = null
	_last.clear()


static func context(id: String) -> void:
	if _context != id:
		_context = id
		_last.clear()


## Harnesses call this only after all actions and observation in the case finish.
static func complete_context() -> void:
	record("context_complete", _context)
	context("")


static func record(kind: String, id: String, detail := {}, once := false) -> void:
	if not enabled or id.is_empty():
		return
	if once:
		var key := kind + "|" + id + "|" + str(detail)
		if _last.has(key):
			return
		if _last.size() >= 8192:
			_last.clear()
		_last[key] = true
	_output.store_line(JSON.stringify({
		"kind": kind, "id": id, "context": _context, "detail": detail,
		"frame": Engine.get_process_frames(), "us": Time.get_ticks_usec() - _origin,
	}))
