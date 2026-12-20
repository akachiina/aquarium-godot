extends Node
## The EXTRA MENU's music player: what the bar under both tabs does. Plays the tracks of bgm.dat the player owns, one
## at a time, outside the story: it goes through no cue, so nothing it plays can unlock anything.
##
## Behaviour recorded from the original: a track starts when its
## row is clicked (clicking the one already playing does nothing), the second button pauses and resumes, stop keeps
## the time on display and the next play starts the track over, previous and next walk the open tracks round, and the
## last button cycles repeat-one (the start), repeat-all and shuffle. The music goes with the screen.

signal changed

enum State { STOPPED, PLAYING, PAUSED }
enum Mode { REPEAT_ONE, REPEAT_ALL, SHUFFLE }

var state := State.STOPPED
var mode := Mode.REPEAT_ONE
## Index into the catalogue's `tracks` of the track on the bar, or -1 before the first.
var current := -1

var _root := ""
var _tracks: Array = []
var _is_open := Callable()
var _player := AudioStreamPlayer.new()
var _frozen := 0.0
var _order: Array[int] = []
var _random := RandomNumberGenerator.new()


func setup(root: String, tracks: Array, is_open: Callable) -> void:
	_root = root
	_tracks = tracks
	_is_open = is_open
	_random.randomize()
	_player.bus = &"Music"
	_player.finished.connect(_on_finished)
	add_child(_player)


## Track indexes the player can play, in the order of the list.
func open_tracks() -> Array[int]:
	var open: Array[int] = []
	for index in _tracks.size():
		if _is_open.call(index):
			open.append(index)
	return open


func play_track(track: int, restart := false) -> bool:
	if track < 0 or track >= _tracks.size() or not _is_open.call(track):
		return false
	if track == current and state == State.PLAYING and not restart:
		return true
	var row: Dictionary = _tracks[track]
	var path := _root.path_join("bgm/%s.ogg" % row.file)
	if not FileAccess.file_exists(path): # the table says BGM_OP, the installed file is bgm_op.ogg
		path = _root.path_join("bgm/%s.ogg" % str(row.file).to_lower())
	if not FileAccess.file_exists(path):
		return false
	var stream := AudioStreamOggVorbis.load_from_file(path)
	if stream == null:
		return false
	_apply_loop(stream, row)
	current = track
	_player.stream = stream
	_player.volume_linear = float(row.volume) / 100.0 if row.has("volume") else 1.0
	_player.stream_paused = false
	_player.play()
	state = State.PLAYING
	if mode == Mode.SHUFFLE and not _order.has(track):
		_build_order()
	changed.emit()
	return true


## The second button: pause, resume, or play (the last track, or the first open one).
func toggle() -> void:
	match state:
		State.PLAYING:
			_frozen = position()
			_player.stream_paused = true
			state = State.PAUSED
		State.PAUSED:
			_player.stream_paused = false
			state = State.PLAYING
		_:
			var open := open_tracks()
			if current < 0 and not open.is_empty():
				play_track(open[0])
			elif current >= 0:
				play_track(current, true)
			return
	changed.emit()


func stop() -> void:
	if state == State.STOPPED:
		return
	_frozen = position()
	_player.stop()
	_player.stream_paused = false
	state = State.STOPPED
	changed.emit()


## Previous (-1) or next (+1) open track, round the ends. Shuffle walks its own order.
func step(direction: int) -> void:
	var open := open_tracks()
	if open.is_empty():
		return
	var line := _order if mode == Mode.SHUFFLE and not _order.is_empty() else open
	var at := line.find(current)
	if mode == Mode.SHUFFLE and at >= 0 and (at + direction < 0 or at + direction >= line.size()):
		# Both native transport controls start a fresh permutation at the edge.
		# Unlike entering shuffle, no track is pinned in the new cycle.
		_build_order(false)
		play_track(_order.front() if direction > 0 else _order.back(), true)
		return
	var target: int = line[0] if at < 0 and direction > 0 else line[(at + direction + line.size()) % line.size()] \
		if at >= 0 else line[line.size() - 1]
	play_track(target, true)


func cycle_mode() -> void:
	mode = ((mode + 1) % 3) as Mode
	if mode == Mode.SHUFFLE:
		_build_order()
	if current >= 0 and _player.stream is AudioStreamOggVorbis:
		_apply_loop(_player.stream, _tracks[current])
	changed.emit()


func position() -> float:
	if state == State.PLAYING:
		return _player.get_playback_position() + AudioServer.get_time_since_last_mix()
	return _frozen if current >= 0 else 0.0


func total() -> float:
	return _player.stream.get_length() if current >= 0 and _player.stream != null else 0.0


func shuffled() -> Array[int]:
	return _order


func _apply_loop(stream: AudioStreamOggVorbis, row: Dictionary) -> void:
	stream.loop = mode == Mode.REPEAT_ONE
	stream.loop_offset = float(row.loop) / stream.packet_sequence.sampling_rate if stream.loop else 0.0


func _build_order(anchor_current := true) -> void:
	_order = open_tracks()
	for i in range(_order.size() - 1, 0, -1):
		var j := _random.randi_range(0, i)
		var swap := _order[i]
		_order[i] = _order[j]
		_order[j] = swap
	var at := _order.find(current)
	if anchor_current and at > 0:
		_order.remove_at(at)
		_order.push_front(current)


func _on_finished() -> void:
	if state != State.PLAYING:
		return
	if mode == Mode.REPEAT_ONE:
		play_track(current, true)
	else:
		step(1)
