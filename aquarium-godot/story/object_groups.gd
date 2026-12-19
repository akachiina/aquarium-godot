extends RefCounted
## The original's object groups (CScriptObjectGroup, 0x1F1-0x1FC): spawners of small animated marks (the
## hearts, "Zzz" and sparkles of the emotion macros, the drops of Rain.spm). The stage owns one and gives it
## its clock. Formulas are those of the group's update, FUN_006affb0, and of its fade, FUN_006b06e0.
##
## The settings are part of the story's state; the marks themselves are random and only part of the picture,
## so skip, click and load still reach the same state.

const StandTable := preload("res://story/story_stand_table.gd")

const DEFAULT_CLIP := [-100, -100, 2020, 1180]
const PREWARM_LIMIT := 3000 # frames; the original loops until a mark leaves the clip

var groups := {} # id -> {"name", "from", "to", settings..., "alpha"}
var _live := {} # id -> {"timer": frames to the next mark, "marks": []}
var _random := RandomNumberGenerator.new()
var _clock := 0.0 # fraction of a frame not yet stepped


func create(id: int, name: String, from: int, to: int) -> void:
	groups[id] = {"name": name, "from": from, "to": to, "alpha": 1.0}
	_live[id] = {"timer": -1, "marks": []}


func remove(id: int) -> void:
	groups.erase(id)
	_live.erase(id)


func clear() -> void:
	groups.clear()
	_live.clear()
	_clock = 0.0


## `field` is "interval" [min, max], "clip"/"area" [x1, y1, x2, y2], "velocity" [speed min, max, angle min,
## max], "zoom" [x min, x max, y min, y max], "angle" [min, max], "spin" [min, max] or "shake"
## [direction, size, frames]; speeds in hundredths of a pixel per frame, spins of a degree per frame.
func configure(id: int, field: String, values: Array) -> void:
	if not groups.has(id):
		return
	groups[id][field] = values
	if field == "interval":
		_live[id].timer = _between(values[0], values[1])


## The group's marks go to `alpha` over `frames`; new ones start there. A group that moves and has no mark
## yet is first run until one leaves the clip, so it is seen already spread out (FUN_006b06e0).
func fade(id: int, alpha: float, frames: int) -> void:
	if not groups.has(id):
		return
	_prewarm(id)
	# The group has no prior blend weight until the first FadeObjectGroup. Its existing
	# drops take the authored ramp; only drops born after this command use the target.
	var first_fade := not bool(groups[id].get("filled", false))
	groups[id].alpha = alpha
	groups[id]["filled"] = true
	for mark: Dictionary in _live[id].marks:
		if frames <= 0:
			mark.alpha = alpha
			mark.fade_frames = 0
		else:
			if first_fade:
				mark.alpha = 0.0
			mark.fade_from = mark.alpha
			mark.fade_to = alpha
			mark.fade_frames = frames
			mark.fade_age = 0


func finish_fades() -> void:
	for live: Dictionary in _live.values():
		for mark: Dictionary in live.marks:
			if mark.fade_frames > 0:
				mark.alpha = mark.fade_to
				mark.fade_frames = 0


func advance(frames: float) -> void:
	if groups.is_empty():
		return
	_clock += frames
	while _clock >= 1.0:
		_clock -= 1.0
		for id: int in groups:
			_step(id)


## Every mark, in creation order of the groups: {"name", "page", "x", "y", "angle", "scale_x", "scale_y",
## "alpha", "age"}.
func picture() -> Array:
	var marks: Array = []
	for id: int in groups:
		var group: Dictionary = groups[id]
		for mark: Dictionary in _live[id].marks:
			var at := Vector2(mark.x, mark.y)
			if group.has("shake"):
				at += StandTable.shake_offset(int(group.shake[0]), int(group.shake[1]), int(group.shake[2]), 0, mark.age)
			marks.append({"name": group.name, "page": mark.page, "x": at.x, "y": at.y, "angle": mark.angle,
				"scale_x": mark.scale_x, "scale_y": mark.scale_y, "alpha": mark.alpha, "age": mark.age})
	return marks


func state() -> Dictionary:
	return groups.duplicate(true)


func restore(saved: Dictionary) -> void:
	clear()
	for id: Variant in saved:
		groups[int(id)] = saved[id].duplicate(true)
		var group: Dictionary = groups[int(id)]
		_live[int(id)] = {"timer": -1, "marks": []}
		if group.has("interval"):
			_live[int(id)].timer = _between(group.interval[0], group.interval[1])
		if group.get("filled", false):
			_prewarm(int(id))


func _prewarm(id: int) -> void:
	var group: Dictionary = groups[id]
	var velocity: Array = group.get("velocity", [0, 0, 0, 0])
	if not _live[id].marks.is_empty() or not group.has("interval") or group.interval[1] < 1 \
			or (velocity[0] == 0 and velocity[1] == 0):
		return
	for frame in PREWARM_LIMIT:
		if _step(id):
			return


## One frame of a group; true when a mark left the clip.
func _step(id: int) -> bool:
	var group: Dictionary = groups[id]
	var live: Dictionary = _live[id]
	var clip: Array = group.get("clip", DEFAULT_CLIP)
	var velocity: Array = group.get("velocity", [0, 0, 0, 0])
	var moving: bool = velocity[0] != 0 or velocity[1] != 0
	var left := false
	var kept: Array = []
	for mark: Dictionary in live.marks:
		mark.x += mark.vx
		mark.y += mark.vy
		mark.angle += mark.spin
		mark.age += 1
		if mark.fade_frames > 0:
			mark.fade_age += 1
			mark.alpha = lerpf(mark.fade_from, mark.fade_to, minf(float(mark.fade_age) / mark.fade_frames, 1.0))
			if mark.fade_age >= mark.fade_frames:
				mark.fade_frames = 0
		# A mark at rest lasts as long as its animation, which no script uses.
		if moving and (mark.x < clip[0] or mark.y < clip[1] or mark.x >= clip[2] or mark.y >= clip[3]):
			left = true
		else:
			kept.append(mark)
	live.marks = kept
	if live.timer >= 1:
		if live.timer > 1:
			live.timer -= 1
		else:
			live.timer = _between(group.interval[0], group.interval[1])
			live.marks.append(_mark(group))
	return left


func _mark(group: Dictionary) -> Dictionary:
	var area: Array = group.get("area", [0, 0, 0, 0])
	var velocity: Array = group.get("velocity", [0, 0, 0, 0])
	var speed := _between(velocity[0], velocity[1]) / 100.0
	var direction := deg_to_rad(_between(velocity[2], velocity[3]))
	var zoom: Array = group.get("zoom", [100, 100, 100, 100])
	var scale_x := _between(zoom[0], zoom[1])
	var scale_y := scale_x if zoom[2] < 0 or zoom[3] < 0 else _between(zoom[2], zoom[3])
	var angle: Array = group.get("angle", [0, 0])
	var spin: Array = group.get("spin", [0, 0])
	return {"page": _between(group.from, group.to), "x": float(_between(area[0], area[2])),
		"y": float(_between(area[1], area[3])), "vx": cos(direction) * speed, "vy": sin(direction) * speed,
		"angle": float(_between(angle[0], angle[1])), "spin": _between(spin[0], spin[1]) / 100.0,
		"scale_x": scale_x / 100.0, "scale_y": scale_y / 100.0, "alpha": group.alpha, "age": 0,
		"fade_from": 0.0, "fade_to": 0.0, "fade_frames": 0, "fade_age": 0}


## A whole number from `low` to `high`, both included; `low` when the range is empty, as the original does.
func _between(low: Variant, high: Variant) -> int:
	return int(low) if int(high) <= int(low) else _random.randi_range(int(low), int(high))
