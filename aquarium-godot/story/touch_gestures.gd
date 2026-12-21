extends RefCounted
## Recognises the touch gestures of CONFIG's touch page from InputEventScreenTouch / ScreenDrag, one gesture per
## touch sequence, decided when the last finger lifts. Result: the slot of the page (flick up, down, left, right,
## press and tap, pinch in, pinch out, rotate right, rotate left, multi-tap), or -1 for a plain tap or nothing.
##
## Manual (CONFIG, "Touch Settings"): flick = one finger up, right, down or left; press and tap = one finger held
## and another tapping; pinch = two fingers closing or opening; rotate = two fingers turning; multi-tap = a tap
## with two fingers. The distances, angle and times below are NOT measured in the original: estimates.


const FLICK_DISTANCE := 60.0 # pixels (the same estimate as the mouse gestures)
const PINCH_RATIO := 0.75 # the fingers' distance must fall to this (in) or rise to its inverse (out)
const ROTATE_DEGREES := 20.0
const TAP_SECONDS := 0.35 # a tap lasts less than this
const HOLD_SECONDS := 0.30 # the held finger of "press and tap" was down this long when the other came

const SLOT_UP := 0
const SLOT_DOWN := 1
const SLOT_LEFT := 2
const SLOT_RIGHT := 3
const SLOT_PRESS_AND_TAP := 4
const SLOT_PINCH_IN := 5
const SLOT_PINCH_OUT := 6
const SLOT_ROTATE_RIGHT := 7
const SLOT_ROTATE_LEFT := 8
const SLOT_MULTI_TAP := 9

var _seq := {} # finger index -> {start, position, down, up}: every finger of this sequence, lifted or not
var _held_when_second := false
var _claimed := false
var _flick_distance := FLICK_DISTANCE


func cancel() -> void:
	_seq.clear()
	_held_when_second = false
	_claimed = false


## A panel owns this contact sequence until its last finger lifts.
func claim() -> void:
	_claimed = true


## Feed every touch event; the result comes when the last finger lifts.
func feed(event: InputEvent, now: float = Time.get_ticks_msec() / 1000.0, shorter_flick := false) -> int:
	if event is InputEventScreenDrag and _seq.has(event.index):
		_seq[event.index].position = event.position
	elif event is InputEventScreenTouch:
		if event.canceled:
			cancel()
			return -1
		if event.pressed:
			if _lifted_all():
				cancel()
				_flick_distance = 44.0 if shorter_flick else FLICK_DISTANCE
			elif _seq.size() == 1:
				_held_when_second = now - _seq.values()[0].down >= HOLD_SECONDS
			_seq[event.index] = {"start": event.position, "position": event.position, "down": now, "up": -1.0}
		elif _seq.has(event.index):
			_seq[event.index].position = event.position
			_seq[event.index].up = now
			if _lifted_all():
				return -1 if _claimed else _classify()
	return -1


func _lifted_all() -> bool:
	for finger in _seq.values():
		if finger.up < 0.0:
			return false
	return true


func _classify() -> int:
	var all: Array = _seq.values()
	if all.size() == 1:
		var moved: Vector2 = all[0].position - all[0].start
		if moved.length() < _flick_distance:
			return -1
		if absf(moved.x) > absf(moved.y):
			return SLOT_RIGHT if moved.x > 0 else SLOT_LEFT
		return SLOT_DOWN if moved.y > 0 else SLOT_UP
	if all.size() != 2:
		return -1
	all.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.down < y.down)
	var a: Dictionary = all[0]
	var b: Dictionary = all[1]
	var before: Vector2 = b.start - a.start
	var after: Vector2 = b.position - a.position
	if before.length() < 1.0 or after.length() < 1.0:
		return -1
	var turn := rad_to_deg(before.angle_to(after)) # positive: clockwise on a y-down screen
	if absf(turn) >= ROTATE_DEGREES:
		return SLOT_ROTATE_RIGHT if turn > 0 else SLOT_ROTATE_LEFT
	var ratio := after.length() / before.length()
	if ratio <= PINCH_RATIO:
		return SLOT_PINCH_IN
	if ratio >= 1.0 / PINCH_RATIO:
		return SLOT_PINCH_OUT
	var steady: bool = (a.position - a.start).length() < FLICK_DISTANCE \
		and (b.position - b.start).length() < FLICK_DISTANCE
	if steady and _held_when_second and b.up - b.down < TAP_SECONDS:
		return SLOT_PRESS_AND_TAP
	if steady and maxf(a.up, b.up) - a.down < TAP_SECONDS:
		return SLOT_MULTI_TAP
	return -1
