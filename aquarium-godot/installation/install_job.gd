extends RefCounted
## One run of GameInstaller on its own thread. The interface reads snapshot() every frame (no message per
## file crosses threads), stop() asks the installer to end at the next file, and the thread is only joined
## once it has finished, so the main thread never waits on it. The installer knows nothing of the
## interface, and nothing the interface does (reading a welcome scene, skipping it) writes to the install.

const Installer := preload("res://installation/game_installer.gd")

var _thread := Thread.new()
var _mutex := Mutex.new()
var _stop := false
var _state := {}


func _init() -> void:
	_reset()


func _reset() -> void:
	_state = {"stage": "", "detail": "", "fraction": 0.0, "ready": {}, "done": false, "ok": false,
		"code": "", "error": "", "message": ""}


## False when a run is still going or the thread could not start.
func start(source: String, target: String, repair := false) -> bool:
	if running():
		return false
	collect()
	_mutex.lock()
	_reset()
	_stop = false
	_mutex.unlock()
	return _thread.start(_run.bind(source, target, repair)) == OK


func _run(source: String, target: String, repair: bool) -> void:
	var error := Installer.new().install(source, target, Callable(), repair, self)
	_mutex.lock()
	_state.done = true
	_state.ok = error.is_empty()
	_state.message = error
	if error.is_empty():
		_state.fraction = 1.0
		_state.stage = "done"
	elif _state.code.is_empty():
		_state.code = "install"
	_mutex.unlock()


func stop() -> void:
	_mutex.lock()
	_stop = true
	_mutex.unlock()


func running() -> bool:
	return _thread.is_started() and not finished()


func finished() -> bool:
	_mutex.lock()
	var done: bool = _state.done
	_mutex.unlock()
	return done


## Joins a finished thread (immediate); does nothing while it runs.
func collect() -> void:
	if _thread.is_started() and finished():
		_thread.wait_to_finish()


## {stage, detail, fraction (0..1, never back, 1 only once the manifest is written), ready (packs usable),
## done, ok, code (why it stopped: cancelled, space, missing...), error (detail), message (English)}.
func snapshot() -> Dictionary:
	_mutex.lock()
	var copy := _state.duplicate(true)
	_mutex.unlock()
	return copy


# ---------------------------------------------------------------- called by GameInstaller, on the thread

func stopped() -> bool:
	_mutex.lock()
	var asked := _stop
	_mutex.unlock()
	return asked


func report(stage: String, detail: String, fraction: float) -> void:
	_mutex.lock()
	_state.stage = stage
	_state.detail = detail
	_state.fraction = clampf(maxf(_state.fraction, fraction), 0.0, 0.99)
	_mutex.unlock()


func pack_ready(pack: String) -> void:
	_mutex.lock()
	_state.ready[pack] = true
	_mutex.unlock()


func fail(code: String, detail: String) -> void:
	_mutex.lock()
	_state.code = code
	_state.error = detail
	_mutex.unlock()
