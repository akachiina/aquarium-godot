extends Control
## Display the original movie with the bundled VLC media decoder.

## A movie fills its parent and loops by default. The title keeps its own volume on Master.
## A story object sets `loop = false`, `muted = true` and `offscreen = true` before it enters the tree and
## draws texture() itself; the model's clock, not this player's, decides when anything ends.
var loop := true
var muted := false
var offscreen := false
var audio_bus := &"Music"
var volume_percent := 100.0 # of the player's full level
var _player: Control
# A restored, completed story layer wants the final decoded picture, not playback from EOF.
signal recovered_frame_ready
var terminal_only := false
var _recover_until_ms := -1
var _frame_pending := false
var _start_ms := 0
var _media: RefCounted
var _active := true
var _stopping := false
var _suspended := false
var _start_pending := false
var _failed := false


static func decoder_available() -> bool:
	return ClassDB.class_exists("VLCMediaPlayer") and ClassDB.class_exists("VLCMedia")


func prepare(path: String) -> bool:
	if not decoder_available():
		return false
	_media = ClassDB.class_call_static("VLCMedia", "load_from_file", path)
	return _media != null


func _ready() -> void:
	if _media == null:
		return
	_player = ClassDB.instantiate("VLCMediaPlayer") as Control
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_media.call("add_option", ":no-spu")
	if _frame_pending:
		_media.call("add_option", ":no-drop-late-frames")
		_media.call("add_option", ":no-skip-frames")
	if muted:
		_media.call("add_option", ":no-audio")
	_player.set("bus", audio_bus)
	_player.set("volume_db", linear_to_db(clampf(volume_percent / 100.0, 0.0001, 1.0)))
	add_child(_player)
	_player.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player.visible = not offscreen
	# Assign once after native READY registers its video/audio callbacks.
	_player.set("media", _media)
	_player.connect("error", _on_error, CONNECT_DEFERRED)
	_player.connect("stopped", _on_stopped, CONNECT_DEFERRED)
	if _frame_pending and not terminal_only:
		_player.connect("video_frame", _on_preroll_frame, CONNECT_DEFERRED)
	if _suspended:
		_player.process_mode = Node.PROCESS_MODE_DISABLED
	if _active:
		_start()


func has_frame() -> bool:
	if not is_instance_valid(_player):
		return false
	var frame: Image = _player.call("get_frame")
	return frame != null and not frame.is_empty()


## The decoder's current texture; a cold terminal still is published only after its tail finishes.
func texture() -> Texture2D:
	if not is_instance_valid(_player) or _frame_pending:
		return null
	return _player.call("get_texture") as Texture2D


## The software decoder hands out an immutable Image for its most recent upload.
func snapshot() -> Image:
	return _player.call("get_frame") as Image if is_instance_valid(_player) else null


## Jumps to `ms` into the video (a movie created late joins where the model's clock is).
func seek(ms: int) -> void:
	if is_instance_valid(_player) and not _start_pending:
		_player.call("set_time", ms, true)
	else:
		_start_ms = ms # Applied once when a late story movie starts.


## libVLC needs preceding compressed pictures to reconstruct a seek near the end. Do
## not show those pictures or replay their sound while recovering a saved frame.
func prepare_tail(start_ms: int, target_ms: int, at_end: bool) -> void:
	terminal_only = at_end
	_recover_until_ms = target_ms
	_frame_pending = true
	_start_ms = start_ms


func _on_preroll_frame() -> void:
	if _frame_pending and is_instance_valid(_player) and _player.call("get_time") >= _recover_until_ms:
		_finish_preroll()


func _finish_preroll() -> void:
	_frame_pending = false
	if _player.is_connected("video_frame", _on_preroll_frame):
		_player.disconnect("video_frame", _on_preroll_frame)
	recovered_frame_ready.emit()


## The title deletes its movie before the wait on black, but can return if opening failed.
func set_playback_active(active: bool) -> void:
	if _active == active:
		return
	_active = active
	if not is_instance_valid(_player):
		return
	if active:
		_failed = false
		if not _stopping:
			_start()
	else:
		_start_pending = false
		_stop()


func _start() -> void:
	if _suspended:
		_start_pending = true
		return
	_start_pending = false

	_player.call("play")
	if _start_ms > 0:
		_player.call("set_time", _start_ms, not _frame_pending)
		_start_ms = 0


func _stop() -> void:
	if not _stopping:
		# A no-op does not promise another stopped signal (e.g. after EOF).
		_stopping = int(_player.call("stop_async")) == 0


func _on_error() -> void:
	_failed = true # A failed open ends with stopped too; don't loop a broken input.


func _on_stopped() -> void:
	if _frame_pending and not _stopping and not _failed and _active and is_inside_tree() and not is_queued_for_deletion():
		_finish_preroll()
	var was_stopping := _stopping
	_stopping = false
	if (loop or was_stopping) and _active and not _failed and is_inside_tree() and not is_queued_for_deletion():
		_start()


func _notification(what: int) -> void:
	if what != NOTIFICATION_APPLICATION_PAUSED and what != NOTIFICATION_APPLICATION_RESUMED:
		return
	var suspend := what == NOTIFICATION_APPLICATION_PAUSED
	if suspend == _suspended:
		return
	_suspended = suspend
	if is_instance_valid(_player):
		# Let the addon's tree-pause path park video and audio together. Desktop
		# focus changes alone must still respect CONFIG's background audio setting.
		_player.process_mode = Node.PROCESS_MODE_DISABLED if suspend else Node.PROCESS_MODE_INHERIT
		if not suspend and _start_pending and _active and not _stopping and not _failed:
			_start()


func _exit_tree() -> void:
	_active = false
	if is_instance_valid(_player):
		_player.disconnect("stopped", _on_stopped)
		_player.disconnect("error", _on_error)
		_stop()
