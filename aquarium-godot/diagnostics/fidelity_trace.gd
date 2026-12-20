extends RefCounted
## Opt-in NDJSON for local comparisons. Nothing is retained in memory or enabled by default.
## "submitted" means a draw/play call was issued, not that the user saw or heard it.

static var enabled := false
static var _output: FileAccess
static var _origin := 0
static var _context := ""
static var _last := {}
static var _count := 0
static var _limit := 0
static var truncated := false
const LIMIT := 300000


static func start(path: String, max_events := LIMIT) -> bool:
	_output = FileAccess.open(path, FileAccess.WRITE)
	enabled = _output != null
	_origin = Time.get_ticks_usec()
	_context = ""
	_last.clear()
	_count = 0
	_limit = maxi(1, max_events)
	truncated = false
	if enabled:
		record("session", "aquarium", {"schema": 2})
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
static func complete_context(observers := [], conditions := []) -> void:
	record("context_complete", _context, {"observers": observers, "conditions": conditions})
	context("")


static func record(kind: String, id: String, detail := {}, once := false, occurrence := "") -> void:
	if not enabled or id.is_empty():
		return
	if once:
		var key := kind + "|" + id + "|" + occurrence + "|" + str(detail)
		if _last.has(key):
			return
		if _last.size() >= 8192:
			_last.clear()
		_last[key] = true
	if _count >= _limit:
		truncated = true
		_output.store_line(JSON.stringify({"kind": "trace_truncated", "id": "aquarium", "context": _context}))
		stop()
		return
	_count += 1
	_output.store_line(JSON.stringify({
		"kind": kind, "id": id, "context": _context, "detail": detail, "occurrence": occurrence,
		"frame": Engine.get_process_frames(), "us": Time.get_ticks_usec() - _origin,
	}))


## Dispatcher evidence, never proof of a visible or audible result.
static func cue(kind: String, value: Dictionary, instance := "") -> void:
	var origin: Dictionary = value.get("audit_origin", {})
	record(kind, str(value.c), {
		"instance": instance, "native": origin.get("native"), "name": value.get("name"), "slot": value.get("id"),
		"frames": value.get("frames"), "wait": value.get("wait"),
	}, false, str(origin.get("occurrence", "")))
