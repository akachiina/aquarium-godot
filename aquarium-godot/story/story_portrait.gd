extends Node2D
## The native message portraits have their own opacity clock (CFace, 0x668000,
## 0x668470, 0x6689e0 and 0x668a10); they do not use the old text's fade.

const Visuals := preload("res://story/story_visuals.gd")
const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
const ORIGIN := Vector2(-70, 738) # message window plus system.dat 366/367

var _face := ""
var _current: Dictionary = {}
var _outgoing: Dictionary = {}
var _read := Visuals.portrait


func present(face: String, speed: int, instant: bool) -> void:
	if face != _face:
		var returning := _outgoing if _outgoing.get("face", "") == face else {}
		if _current.get("ticks", 0.0) > 0.0 or not returning.is_empty():
			_outgoing = _current if _current.get("ticks", 0.0) > 0.0 else {}
		_face = face
		if not returning.is_empty():
			_current = returning
		else:
			var texture: Texture2D = _read.call("b" + face) if not face.is_empty() else null
			var duration := maxi((32 - speed) * 4 / 16, 1)
			_current = {"face": face, "texture": texture, "duration": duration, "ticks": 0.0} if texture != null else {}
		queue_redraw()
	if instant:
		_outgoing = {}
		if not _current.is_empty():
			_current.ticks = float(_current.duration)
		queue_redraw()


func moving() -> bool:
	return not _outgoing.is_empty() or _current.get("ticks", 0.0) < _current.get("duration", 0)


func advance(frames: float) -> void:
	if not moving():
		return
	if not _current.is_empty():
		_current.ticks = minf(_current.ticks + frames, _current.duration)
	if not _outgoing.is_empty():
		_outgoing.ticks = maxf(_outgoing.ticks - frames, 0.0)
		if _outgoing.ticks == 0.0:
			_outgoing = {}
	queue_redraw()


func _draw() -> void:
	_paint(_outgoing, true)
	_paint(_current, false)


func _paint(item: Dictionary, leaving: bool) -> void:
	if item.is_empty():
		return
	var tick := ceilf(item.ticks) if leaving else floorf(item.ticks)
	var alpha := int(256.0 * tick / item.duration) / 256.0
	if alpha > 0.0:
		draw_texture(item.texture, ORIGIN, Color(1, 1, 1, alpha))
		if FidelityTrace.enabled:
			FidelityTrace.record("draw_submitted", "face/b" + str(item.face), {"type": "message_portrait"}, true)
