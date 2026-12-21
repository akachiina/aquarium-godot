extends RefCounted
## The standing sprites on the stage, one per place. A command writes where a sprite is going at once;
## how it gets there is kept apart, in the entry's "_motion" (one queue per property). So playing,
## skipping and loading reach the same state by construction.

const SCREEN := Vector2(1920, 1080)
## Where a sprite comes from (or goes to) for each direction, as a share of the screen.
const SLIDES := {1: Vector2(-0.0625, 0), 2: Vector2(0.0625, 0), 3: Vector2(0, -0.25), 4: Vector2(0, 0.25),
	5: Vector2(-0.125, -0.25), 6: Vector2(0.125, -0.25), 7: Vector2(-0.125, 0.25), 8: Vector2(0.125, 0.25)}
const SLOW_DOWN := 2 # easing mode of the slide
const EXPRESSION_FRAMES := 12 # an @h change crossfades this long (FUN_00686e70)

var speed := 16 # CONFIG's speed for standing sprite effects, 0 to 32; 16 plays durations as written

var _stands := {} # place -> entry
var _ghosts: Array[Dictionary] = [] # erased entries still on their way out


## What stays on screen, with every motion finished.
func state() -> Dictionary:
	var kept := {}
	for place: int in _stands:
		var entry: Dictionary = _stands[place].duplicate(true)
		for key: String in entry.keys():
			if key.begins_with("_"):
				entry.erase(key)
		kept[place] = entry
	return kept


func restore(saved: Dictionary) -> void:
	_stands = saved.duplicate(true)
	_ghosts.clear()
	for entry: Dictionary in _stands.values():
		entry["_motion"] = {}
		entry["_clock"] = 0.0


## What is drawn now: like state(), with offsets, alpha and the outgoing picture of this very frame.
## Sprites on their way out have keys below zero.
func picture() -> Dictionary:
	var shown := {}
	for place: int in _stands:
		shown[place] = _frame(_stands[place], 1.0)
	for index in _ghosts.size():
		shown[-1 - index] = _frame(_ghosts[index], 0.0)
	return shown


## SetStandPosition writes its target immediately, independently of its tween and the camera.
func target_offset(place: int, axis: String) -> float:
	return _stands[place][axis] if _stands.has(place) else 0.0


## Runs one of the "stand" cues. `composed`: the screen is hidden or about to be crossfaded, so a
## sprite is shown or erased at once. `camera`: where the background stands, for offsets built on it.
func run(cue: Dictionary, composed: bool, camera: Vector2) -> void:
	var place: int = cue.place
	var length := int(cue.get("frames", 0))
	match str(cue.c):
		# Only showing and erasing (and express) follow the player's sprite speed.
		"stand":
			_show(cue, 0 if composed else _scaled(length))
		"stand_erase":
			_erase(cue, 0 if composed else _scaled(length))
		"stand_move":
			if _stands.has(place):
				var entry: Dictionary = _stands[place]
				var from := Vector2(entry.x, entry.y)
				entry.x = _offset(cue.x, entry.x, camera.x)
				entry.y = _offset(cue.y, entry.y, camera.y)
				_start(entry, "position", from, Vector2(entry.x, entry.y), length, cue.ease, cue.queued)
		"stand_scale":
			if _stands.has(place):
				var entry: Dictionary = _stands[place]
				var from := Vector2(entry.scale_x, entry.scale_y)
				entry.scale_x = cue.x / 100.0
				entry.scale_y = cue.y / 100.0
				_start(entry, "scale", from, Vector2(entry.scale_x, entry.scale_y), length, cue.ease, cue.queued)
		"stand_sway":
			if _stands.has(place):
				var entry: Dictionary = _stands[place]
				entry.erase("sway")
				entry["_clock"] = 0.0
				if length > 0 and (cue.from_deg != 0 or cue.to_deg != 0):
					# The engine starts at the first point of the swing nearest to upright (FUN_00696430).
					var upright := clampf(-cue.from_deg / float(cue.to_deg - cue.from_deg), 0.0, 1.0) \
						if cue.to_deg != cue.from_deg else 0.0
					entry["_clock"] = acos(1.0 - 2.0 * upright) / TAU * length
					entry["sway"] = {"frames": length, "from_deg": cue.from_deg, "to_deg": cue.to_deg}
		"stand_shake":
			if _stands.has(place):
				var entry: Dictionary = _stands[place]
				var shake := {"direction": cue.direction, "size": cue.size, "period": int(cue.frames)}
				if cue.total == 0: # for ever, until another shake replaces it
					entry.erase("shake")
					entry["_clock"] = 0.0
					if shake.period > 0 and shake.size != 0:
						entry["shake"] = shake
				else:
					# An immediate shake replaces the native object descriptor, even
					# when it is a zero-size stop with a finite wait.
					if not cue.queued:
						entry.erase("shake")
					shake.merge({"from": 0, "to": 0, "frames": int(cue.total), "elapsed": 0.0, "ease": 0})
					_queue(entry, "shake", shake, cue.queued)


func has_character(character: int) -> bool:
	for place: int in _stands:
		if _stands[place].character == character:
			return true
	return false


## A new face (a line's row, or an @h mark): every sprite of the character takes it where it stands,
## at once while the screen is being composed (FUN_005b5a00).
func express(change: Dictionary, composed := false) -> void:
	for place: int in _stands:
		var entry: Dictionary = _stands[place]
		if entry.character == change.character and entry.row != change.row:
			_show({"place": place, "row": change.row, "character": change.character, "file": change.file,
				"page": change.page, "from": 0, "ease": 0}, 0 if composed else _scaled(EXPRESSION_FRAMES))
			var motion: Dictionary = entry.get("_motion", {})
			if motion.has("mix"):
				motion.mix[0]["face"] = true


## True while the script has something to wait for at the place (-1: any): endless motions do not
## count, nor does a change of face (what follows one starts at once in the recording).
func moving(place: int) -> bool:
	return _entries(place).any(func(entry: Dictionary) -> bool:
		return entry.get("_motion", {}).values().any(
			func(queue: Array) -> bool: return not queue[0].get("face", false)))


## True while anything of a sprite is still changing, faces included.
func changing() -> bool:
	return _entries(-1).any(func(entry: Dictionary) -> bool: return not entry.get("_motion", {}).is_empty())


## True while a motion that never ends is running.
func endless() -> bool:
	return _stands.values().any(func(entry: Dictionary) -> bool: return entry.has("sway") or entry.has("shake"))


## Brings every motion of the place (-1: all) to its end.
func land(place: int) -> void:
	for entry: Dictionary in _entries(place):
		entry["_motion"] = {}
		entry.erase("_previous")
	_ghosts.assign(_ghosts.filter(func(ghost: Dictionary) -> bool: return place >= 0 and ghost.place != place))


## Frames until the next motion ends, capped at `limit`.
func next_event(limit: float) -> float:
	var step := limit
	for entry: Dictionary in _entries(-1):
		for queue: Array in entry.get("_motion", {}).values():
			step = minf(step, queue[0].frames - queue[0].elapsed)
	return step


func advance(frames: float) -> void:
	for entry: Dictionary in _entries(-1):
		entry["_clock"] = entry.get("_clock", 0.0) + frames
		var motion: Dictionary = entry.get("_motion", {})
		for property: String in motion.keys():
			var queue: Array = motion[property]
			queue[0].elapsed += frames
			while not queue.is_empty() and queue[0].elapsed >= queue[0].frames - 0.001:
				queue.pop_front()
			if queue.is_empty():
				motion.erase(property)
				if property == "mix":
					entry.erase("_previous")
	_ghosts.assign(_ghosts.filter(func(ghost: Dictionary) -> bool: return not ghost._motion.is_empty()))


func _show(cue: Dictionary, length: int) -> void:
	var place: int = cue.place
	var picture_of := {"row": cue.row, "character": cue.character, "file": cue.file, "page": cue.page}
	if _stands.has(place):
		var entry: Dictionary = _stands[place]
		entry.get_or_add("_motion", {}).erase("mix")
		entry.erase("_previous")
		if length > 0:
			entry["_previous"] = {"file": entry.file, "page": entry.page}
			_start(entry, "mix", 0.0, 1.0, length, cue.ease, false)
		entry.merge(picture_of, true)
		return
	var entry := {"place": place, "x": 0, "y": 0, "scale_x": 1.0, "scale_y": 1.0, "_motion": {}, "_clock": 0.0}
	entry.merge(picture_of)
	_stands[place] = entry
	_start(entry, "alpha", 0.0, 1.0, length, 0, false)
	if SLIDES.has(cue.from):
		_start(entry, "slide", SCREEN * SLIDES[cue.from], Vector2.ZERO, length, SLOW_DOWN, false)


func _erase(cue: Dictionary, length: int) -> void:
	for place: int in _stands.keys():
		if cue.place >= 0 and place != cue.place:
			continue
		var entry: Dictionary = _stands[place]
		_stands.erase(place)
		if length <= 0:
			continue
		_start(entry, "alpha", _value(entry, "alpha", 1.0), 0.0, length, 0, false)
		if SLIDES.has(cue.to):
			_start(entry, "slide", Vector2.ZERO, SCREEN * SLIDES[cue.to], length, SLOW_DOWN, false)
		_ghosts.append(entry)


## Moves a property from `from` to `to`. A queued change waits for the one before it; otherwise it
## takes over from wherever the property is now.
func _start(entry: Dictionary, property: String, from: Variant, to: Variant, length: int, ease: int,
		queued: bool) -> void:
	var motion: Dictionary = entry.get_or_add("_motion", {})
	if not (queued and motion.has(property)):
		from = _value(entry, property, from)
	_queue(entry, property, {"from": from, "to": to, "frames": length, "elapsed": 0.0, "ease": ease}, queued)


func _queue(entry: Dictionary, property: String, segment: Dictionary, queued: bool) -> void:
	var motion: Dictionary = entry.get_or_add("_motion", {})
	if queued and motion.has(property):
		motion[property].append(segment)
	elif segment.frames > 0:
		motion[property] = [segment]
	else:
		motion.erase(property)


## The property as it is drawn now: along its running motion, or `still`.
func _value(entry: Dictionary, property: String, still: Variant) -> Variant:
	var motion: Dictionary = entry.get("_motion", {})
	if not motion.has(property):
		return still
	var segment: Dictionary = motion[property][0]
	if segment.frames <= 0:
		return segment.to
	return lerp(segment.from, segment.to, progress(segment.elapsed, segment.frames, segment.ease))


## The share of the way covered after k of n frames, for the engine's easing modes.
static func progress(k: float, n: float, ease: int) -> float:
	var share := k / n
	if ease == 1: # speeds up
		share = k * (k + 1.0) / (n * (n + 1.0))
	elif ease == SLOW_DOWN:
		share = (k * n - k * (k - 1.0) / 2.0) / (n * (n + 1.0) / 2.0)
	return clampf(share, 0.0, 1.0)


func _frame(entry: Dictionary, still_alpha: float) -> Dictionary:
	var at: Vector2 = _value(entry, "position", Vector2(entry.x, entry.y))
	at += _value(entry, "slide", Vector2.ZERO)
	var size: Vector2 = _value(entry, "scale", Vector2(entry.scale_x, entry.scale_y))
	var angle := 0.0
	var clock: float = entry.get("_clock", 0.0)
	if entry.has("sway"):
		var swing: float = (1.0 - cos(TAU * clock / entry.sway.frames)) / 2.0
		angle = lerpf(entry.sway.from_deg, entry.sway.to_deg, swing)
	if entry.has("shake"):
		at += shake_offset(entry.shake.direction, entry.shake.size, entry.shake.period, 0, clock)
	var motion: Dictionary = entry.get("_motion", {})
	if motion.has("shake"):
		var segment: Dictionary = motion.shake[0]
		at += shake_offset(segment.direction, segment.size, segment.period, segment.frames, segment.elapsed)
	var shown := {"place": entry.place, "row": entry.row, "file": entry.file, "page": entry.page, "x": at.x,
		"y": at.y, "scale_x": size.x, "scale_y": size.y, "angle": angle,
		"alpha": float(_value(entry, "alpha", still_alpha))}
	if entry.has("_previous"):
		shown["previous"] = entry._previous.duplicate()
		shown["mix"] = float(_value(entry, "mix", 1.0))
	return shown


## Where a shake puts a sprite after `clock` frames (the engine's update at 0x61BDF0). The size fades
## to nothing over `total` frames (0: never). Direction bits: 4 right, 16 down, 2 left, 8 up, and
## their sums for the diagonals; 0x20 and 0x40 go round; 0x100 to 0x800 bounce on one side. `period`
## is one swing from side to side. Without a direction the engine picks one per swing at random; the
## port picks by the swing's number so that a replay looks the same.
static func shake_offset(direction: int, size: int, period: int, total: int, clock: float) -> Vector2:
	var reach := float(size) if total <= 0 else size * (1.0 - clampf(clock / total, 0.0, 1.0))
	if period <= 0 or is_zero_approx(reach):
		return Vector2.ZERO
	var phase := PI * clock / period
	if direction & 0x60:
		var side := -1.0 if direction & 0x20 else 1.0
		return Vector2(side * cos(phase * 2.0), -sin(phase * 2.0)) * reach
	var swing := sin(phase)
	for one_sided: Array in [[0x100, Vector2.LEFT], [0x200, Vector2.RIGHT], [0x400, Vector2.UP], [0x800, Vector2.DOWN]]:
		if direction & one_sided[0]:
			return one_sided[1] * absf(swing) * reach
	for heading: Array in [[0x14, 1], [0x12, 3], [0x0A, 5], [0x0C, 7], [0x04, 0], [0x10, 2], [0x02, 4], [0x08, 6]]:
		if direction & heading[0] == heading[0]:
			return Vector2.from_angle(heading[1] * PI / 4.0) * swing * reach
	var turn := floori(clock / period + 0.5)
	return Vector2.from_angle(float(hash(turn) % 360) * PI / 180.0) * absf(swing) * reach


func _entries(place: int) -> Array:
	var found: Array = []
	for entry: Dictionary in _stands.values() + _ghosts:
		if place < 0 or entry.place == place:
			found.append(entry)
	return found


## The engine scales every sprite duration by (32 - speed) / 16, in integers.
func _scaled(frames: int) -> int:
	return (32 - speed) * frames >> 4


static func _offset(value: Variant, kept: Variant, camera: float) -> Variant:
	if value == null:
		return kept
	if value is Dictionary:
		return camera + value.offset
	return value
