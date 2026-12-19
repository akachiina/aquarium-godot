extends RefCounted
## Counts VLC texture submissions, never captures video pixels or accesses media paths.
## Only attached while recording. Instance ids stay in memory and are never exported.

const FRAME := &"video_frame"
const CLEARED := &"frame_cleared"

var _tree: SceneTree
var _players := {} # id -> {node (weak), frame, cleared}
var _latest: Dictionary[int, int] = {}
var _updates := 0
var _attached := 0
var _peak := 0
var _max_gap := 0
var _paused := false


func start(tree: SceneTree) -> void:
	if _tree != null:
		return
	_tree = tree
	_updates = 0
	_attached = 0
	_peak = 0
	_max_gap = 0
	_paused = false
	for node: Node in tree.root.find_children("*", "VLCMediaPlayer", true, false):
		_track(node)
	tree.node_added.connect(_track)
	tree.node_removed.connect(_untrack)


func stop() -> void:
	if _tree == null:
		return
	_tree.node_added.disconnect(_track)
	_tree.node_removed.disconnect(_untrack)
	_tree = null
	for id: int in _players.keys():
		_disconnect(id)
	_latest.clear()


func set_paused(paused: bool) -> void:
	_paused = paused
	_latest.clear()


func sample(now: int) -> Dictionary:
	var newest := -1
	for recorded: int in _latest.values():
		newest = maxi(newest, recorded)
	var gpu_players := 0
	for entry: Dictionary in _players.values():
		var player: Node = entry.node.get_ref()
		if is_instance_valid(player) and player.has_method("is_gpu_output_active") and player.call("is_gpu_output_active"):
			gpu_players += 1
	return {"live_players": _players.size(), "player_attachments": _attached, "peak_live_players": _peak,
		"gpu_backend_players_not_covered": gpu_players,
		"texture_submissions": _updates, "max_gap_between_submissions_ms": _max_gap / 1000.0 if _max_gap > 0 else null,
		"most_recent_submission_age_ms": (now - newest) / 1000.0 if newest >= 0 else null}


func _track(node: Node) -> void:
	if not node.is_class("VLCMediaPlayer") or not node.has_signal(FRAME):
		return
	var id := node.get_instance_id()
	if _players.has(id):
		return
	var frame := _frame.bind(id)
	var cleared := _cleared.bind(id)
	node.connect(FRAME, frame)
	if node.has_signal(CLEARED):
		node.connect(CLEARED, cleared)
	_players[id] = {"node": weakref(node), "frame": frame, "cleared": cleared}
	_attached += 1
	_peak = maxi(_peak, _players.size())


func _untrack(node: Node) -> void:
	_disconnect(node.get_instance_id())


func _disconnect(id: int) -> void:
	if not _players.has(id):
		return
	var saved: Dictionary = _players[id]
	var node := saved.node.get_ref() as Node
	if is_instance_valid(node):
		if node.is_connected(FRAME, saved.frame):
			node.disconnect(FRAME, saved.frame)
		if node.has_signal(CLEARED) and node.is_connected(CLEARED, saved.cleared):
			node.disconnect(CLEARED, saved.cleared)
	_players.erase(id)
	_latest.erase(id)


func _frame(id: int) -> void:
	if _paused:
		return
	var now := Time.get_ticks_usec()
	if _latest.has(id):
		_max_gap = maxi(_max_gap, now - _latest[id])
	_latest[id] = now
	_updates += 1


func _cleared(id: int) -> void:
	_latest.erase(id)
