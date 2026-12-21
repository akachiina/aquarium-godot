extends RefCounted
## Matches the PC CMouseCursor idle and opacity counters. The pointer is
## considered still in logical game pixels, and opacity changes in eighths.
## The native update applies one step in the previous direction before a
## motion sample reverses it, including when motion interrupts a fade-out.
const TICKS_PER_SECOND := 60
const IDLE_TICKS := 128
const FADE_TICKS := 8
const USEC_PER_SECOND := 1_000_000

var _last_point := Vector2i.ZERO
var _origin_usec := 0
var _tick := 0
var _last_motion := 0
var _level := FADE_TICKS
var _tracking := false


func reset() -> void:
	_tracking = false


@warning_ignore("integer_division")
func opacity(point: Vector2, now_usec: int, eligible: bool) -> float:
	if not eligible:
		reset()
		return 0.0
	var pixel := Vector2i(point)
	if not _tracking:
		_tracking = true
		_origin_usec = now_usec
		_tick = 0
		_last_motion = 0
		_last_point = pixel
		_level = FADE_TICKS
		return 1.0
	var now_tick := maxi(_tick, (now_usec - _origin_usec) * TICKS_PER_SECOND / USEC_PER_SECOND)
	var steps := now_tick - _tick
	if steps > 0:
		# Render frames may straddle several native updates. Collapse the
		# increasing and decreasing runs rather than playing catch-up in a loop.
		var brighten := clampi(_last_motion + IDLE_TICKS - _tick, 0, steps)
		_level = maxi(0, mini(FADE_TICKS, _level + brighten) - (steps - brighten))
		_tick = now_tick
	if pixel != _last_point:
		_last_point = pixel
		_last_motion = now_tick
	return float(_level) / FADE_TICKS
