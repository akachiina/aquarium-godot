extends Control
## Display the original movie with the bundled VLC media decoder.

## The title uses the defaults: it fills its parent, loops and plays its sound on the Music bus.
## A story object sets `loop = false`, `muted = true` and `offscreen = true` before it enters the tree and
## draws texture() itself; the model's clock, not this player's, decides when anything ends.
var loop := true
var muted := false
var offscreen := false
var volume_percent := 100.0 # of the player's full level
var _player: Control
var _start_ms := 0
var _media: RefCounted


func prepare(path: String) -> bool:
	if not ClassDB.class_exists("VLCMediaPlayer") or not ClassDB.class_exists("VLCMedia"):
		return false
	_media = ClassDB.class_call_static("VLCMedia", "load_from_file", path)
	return _media != null


func _ready() -> void:
	if _media == null:
		return
	_player = ClassDB.instantiate("VLCMediaPlayer") as Control
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_media.call("add_option", ":no-spu")
	if muted:
		_media.call("add_option", ":no-audio")
	_player.set("media", _media)
	_player.set("bus", &"Music")
	_player.set("volume_db", linear_to_db(clampf(volume_percent / 100.0, 0.0001, 1.0)))
	add_child(_player)
	_player.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player.visible = not offscreen
	_player.connect("stopped", _restart.call_deferred)
	_player.call("play")
	if _start_ms > 0:
		_player.call("set_time", _start_ms, true)


func has_frame() -> bool:
	if not is_instance_valid(_player):
		return false
	var frame: Image = _player.call("get_frame")
	return frame != null and not frame.is_empty()


## The player's current picture (rows are padded: crop to the video's real size), or null.
func texture() -> Texture2D:
	return _player.call("get_texture") as Texture2D if is_instance_valid(_player) else null


## Jumps to `ms` into the video (a movie created late joins where the model's clock is).
func seek(ms: int) -> void:
	_start_ms = ms # applied once the player exists (it is made when this node enters the tree)
	if is_instance_valid(_player):
		_player.call("set_time", ms, true)


func _restart() -> void:
	if loop and is_inside_tree():
		_player.call("play")


func _exit_tree() -> void:
	if is_instance_valid(_player):
		_player.disconnect("stopped", _restart.call_deferred)
		_player.call("stop_async")
