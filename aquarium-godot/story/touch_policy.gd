extends RefCounted
## Tracks optional touch policies without changing the native gesture recognizer.

const SLOP := 32.0
const TAP_MS := 500

var contacts: Dictionary = {}
var reserved := false
var rail := 0
var finger := -1
var start := Vector2.ZERO
var point := Vector2.ZERO
var since := 0
var tap := false
var released_tap := false
var _hold_dragged := false


func feed(event: InputEvent, logical: Vector2, now: int, hold_tap_ms := 0) -> bool:
	var captured := reserved
	released_tap = false
	if event is InputEventScreenTouch:
		if event.pressed:
			contacts[event.index] = true
			if contacts.size() > 1:
				finger = -1
		else:
			# A reserved hold can become a tap only before its visual onset.
			# Completion and interruption both clear the owning finger.
			var short_hold := reserved and not _hold_dragged and now - since < hold_tap_ms
			released_tap = (tap or short_hold) and finger == event.index and not event.canceled \
				and now - since <= TAP_MS and start.distance_to(logical) <= SLOP
			contacts.erase(event.index)
			if finger == event.index:
				finger = -1
			if contacts.is_empty():
				reserved = false
				tap = false
				rail = 0
	elif event is InputEventScreenDrag and finger == event.index:
		if reserved and not start.is_equal_approx(logical):
			_hold_dragged = true
		point = logical
		if start.distance_to(point) > SLOP:
			finger = -1
	return captured


func begin(index: int, logical: Vector2, now: int, target_rail := 0) -> void:
	if contacts.size() != 1 or reserved:
		return
	finger = index
	start = logical
	point = logical
	since = now
	_hold_dragged = false
	rail = target_rail
	tap = rail == 0
	reserved = not tap


func pending() -> bool:
	return reserved and finger >= 0


func progress(now: int, hold_ms: int) -> float:
	return clampf(float(now - since) / maxi(1, hold_ms), 0.0, 1.0)


func clear() -> void:
	contacts.clear()
	reserved = false
	finger = -1
	tap = false
	rail = 0
	released_tap = false
