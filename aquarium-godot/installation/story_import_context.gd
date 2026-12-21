extends RefCounted
## What the importer can answer about the engine, one instance per path through a scene.

const Commands := preload("res://installation/story_commands.gd")
const SELECT := 0x203
const SELECTED := 0x209
const STORE_VALUE := 0x66
const VALUE := 0x67
const PREFERENCE := 0x69
const SET_EVENT_NO := 0x5D
const GET_EVENT_NO := 0x5E
# The table of standing sprites, one per plane.
const STAND_FIRST := 0x11E # this range works on that table
const STAND_LAST := 0x16E
const STAND_SHOW := 0x11E
const STAND_ERASE := 0x120
const STAND_MOVE := 0x125
const STAND_SCALE := 0x128
const STAND_SWAY := 0x12C
const STAND_SHAKE := 0x130
const STAND_WAIT := 0x13F
const STAND_QUERIES := [0x151, 0x153, 0x154, 0x155, 0x156, 0x157, 0x158, 0x159, 0x15A, 0x15F]
const KEEP := 99999
const TRANSFER := 0x57
const PAN := 0x100 # duration, camera x, camera y, wait
const NEW_PICTURE := 0x98 # a background: the camera starts at the origin
const RELEASE_PLANE := 0x204
# Picture objects live in two id spaces, each with a query, a "first free id" and a removal.
const OBJECT_CREATE := [0x174, 0x175, 0x176, 0x17D]
const OBJECT_REMOVE := 0x181
const OBJECT_EXISTS := 0x1DB
const OBJECT_FREE := 0x1DC
const EFFECT_CREATE := [0x1F5, 0x1F6, 0x1F7, 0x1F8, 0x1F9, 0x1FA, 0x1FB, 0x1FC, 0x1FD]
const EFFECT_REMOVE := 0x1F2
const EFFECT_EXISTS := 0x1FE
const EFFECT_FREE := 0x1FF
# Named in config/watchsystemflg.dat: stop "jump to next choice" at events (1) and openings (2),
# autosave at events (3). Each only guards one extra call.
const NAMED_PREFERENCES := [1, 2, 3]

var _selected := 0
var _values := {}
var _values_known := true
var _pref := 0 # the last named preference asked, until the call it guards takes it
var _event_no = 0 # SetEventNo's last value, when it was a number
var catalog := {} # stand_catalog.gd; without it the questions about coordinates stay unanswered
var watch := {} # tests only: what the evaluation did, shared by every fork
var _stands := {} # [plane, place] -> {row, x, y, moving}
var _stands_known := true
var _objects := {} # [plane, id] -> true
var _effects := {}
var _camera_in_flight := false
var _camera := [null, null] # where the camera was last sent, when that was a number


func query(native: int, args: Array) -> Variant:
	match native:
		SELECTED:
			return _selected
		VALUE:
			if _values_known and args.size() == 1 and args[0] is int:
				return _values.get(args[0], 0)
		GET_EVENT_NO:
			if _event_no is int:
				return _event_no
		PREFERENCE:
			if args.size() == 1 and args[0] in NAMED_PREFERENCES:
				_pref = args[0]
				return 1
		OBJECT_EXISTS, EFFECT_EXISTS:
			if args.size() == 1 and args[0] is int:
				var objects := _objects if native == OBJECT_EXISTS else _effects
				return int(objects.has([_selected, args[0]]))
		OBJECT_FREE, EFFECT_FREE:
			if args.size() == 3 and args[0] is int and args[1] is int and args[2] is int:
				var objects := _objects if native == OBJECT_FREE else _effects
				var id: int = args[0]
				while id < args[1] and objects.has([_selected, id]):
					id += args[2] if args[2] != 0 else 1
				return id
	if native in STAND_QUERIES and args.size() == 1 and args[0] is int:
		return _stand(native, args[0])
	return null


## The named preference asked just before an autosave or a stop of the jump, 0 when none: the call only runs
## when the player has it on, and the story decides that, so the cue carries it.
func take_pref() -> int:
	var taken := _pref
	_pref = 0
	return taken


func apply(native: int, args: Array) -> void:
	if native == Commands.MESSAGE:
		_speak(args)
	elif native == PAN and args.size() == 4:
		var async_pan: bool = args[0] is int and args[0] & 0xFFFF != 0 and args[3] == 0
		for axis in 2:
			_pan(axis, args[1 + axis], async_pan)
		_camera_in_flight = async_pan
	elif native == NEW_PICTURE:
		_camera_in_flight = false
		for axis in 2:
			_pan(axis, 0)
	elif native == SELECT:
		if args.size() == 1 and args[0] is int and args[0] >= 0:
			_selected = args[0]
	elif native == SET_EVENT_NO:
		_event_no = args[0] if args.size() == 1 and args[0] is int else null
	elif native == STORE_VALUE:
		if args.size() == 2 and args[0] is int and (args[1] is int or (args[1] is Dictionary and args[1].has("camera"))):
			_values[args[0]] = args[1]
		else:
			_values_known = false
	elif native == TRANSFER:
		if not watch.is_empty() and not _stands.is_empty() and args.size() > 0 and args[0] is String:
			watch.left.append([str(args[0]).trim_suffix(".bin") + ".bin", _stands.duplicate(true)])
	elif native == RELEASE_PLANE and args.size() == 1 and args[0] is int:
		for table: Dictionary in [_stands, _objects, _effects]:
			_erase(table, args[0])
	elif native in OBJECT_CREATE or native in EFFECT_CREATE:
		if args.size() > 0 and args[0] is int:
			(_objects if native in OBJECT_CREATE else _effects)[[_selected, args[0]]] = true
	elif native == OBJECT_REMOVE or native == EFFECT_REMOVE:
		if args.size() > 0 and args[0] is int:
			var table := _objects if native == OBJECT_REMOVE else _effects
			if args[0] < 0:
				_erase(table, _selected)
			else:
				table.erase([_selected, args[0]])
	elif native >= STAND_FIRST and native <= STAND_LAST and not native in STAND_QUERIES:
		_apply_stand(native, args)


func fork() -> RefCounted:
	var copy: RefCounted = get_script().new()
	copy._selected = _selected
	copy._values = _values.duplicate()
	copy._values_known = _values_known
	copy._event_no = _event_no
	copy._pref = _pref
	copy._stands = _stands.duplicate(true)
	copy._stands_known = _stands_known
	copy._objects = _objects.duplicate()
	copy._effects = _effects.duplicate()
	copy._camera = _camera.duplicate()
	copy._camera_in_flight = _camera_in_flight
	copy.catalog = catalog
	copy.watch = watch
	return copy


## Equal signatures mean the same answers from here on.
func signature() -> String:
	var pairs: Array = []
	for key: int in _values:
		if not (_values[key] is int and _values[key] == 0):
			pairs.append([key, _values[key]])
	pairs.sort()
	var stands: Array = _stands.keys().map(func(key: Array) -> Array: return [key, _stands[key]])
	stands.sort()
	var objects := _objects.keys()
	objects.sort()
	var effects := _effects.keys()
	effects.sort()
	return "%d %s %s %s %s %s %s %s" % [_selected, pairs, _values_known, stands, _stands_known, objects, effects,
		[_camera, _camera_in_flight]]


## A value kept as "camera + offset" was a plain number to the engine, taken from the camera of that
## moment. Once the camera is sent elsewhere, the offset has to change by as much the other way.
func _pan(axis: int, target: Variant, asynchronous := false) -> void:
	var name: String = ["x", "y"][axis]
	var moved: Variant = null
	if target is Dictionary and target.get("camera") == name:
		moved = target.offset
		_camera[axis] = _camera[axis] + moved if _camera[axis] != null else null
	else:
		if target is int and _camera[axis] != null:
			moved = target - _camera[axis]
		_camera[axis] = target if target is int else null
	# A native stand target is already a number when a camera motion is launched.
	# A later query can run before the pan lands, so it cannot re-read the pan destination.
	if asynchronous and moved != 0:
		for key: Array in _stands:
			var stand: Dictionary = _stands[key]
			if stand[name] is Dictionary:
				stand[name + "_captured"] = true
	if moved == null or moved == 0:
		return # from an unknown place to a number there is nothing to go by
	var holders: Array = [[_values, _values.keys()]]
	for key: Array in _stands:
		holders.append([_stands[key], [name]])
	for holder: Array in holders:
		for key: Variant in holder[1]:
			var value: Variant = holder[0][key]
			if value is Dictionary and value.get("camera") == name:
				holder[0][key] = {"camera": name, "offset": value.offset - moved}


## A line's second argument is a stand.dat row: every sprite of that row's character takes it.
func _speak(args: Array) -> void:
	# By the time a line has been read, the motions started before it have arrived.
	for key: Array in _stands:
		_stands[key].moving = false
	if args.size() < 2 or not args[1] is int or args[1] < 0 or catalog.is_empty() or args[1] >= catalog.rows.size():
		return
	var character: int = catalog.rows[args[1]].character
	for key: Array in _stands:
		var row: int = _stands[key].row
		if row >= 0 and row < catalog.rows.size() and catalog.rows[row].character == character:
			_stands[key].row = args[1]


func _apply_stand(native: int, args: Array) -> void:
	if args.is_empty() or not args[0] is int:
		_stands_known = false
		return
	var key := [_selected, args[0]]
	match native:
		STAND_SHOW:
			if args.size() < 5 or not args[1] is int or not args[3] is int:
				_stands_known = false
				return
			if _place(args[0], 0) == null and not catalog.is_empty():
				return # the engine ignores a place outside its table
			if not watch.is_empty():
				watch.planes[_selected] = true
			var found: Dictionary = _stands.get(key, {"x": 0, "y": 0, "moving": false})
			found["row"] = args[1]
			# Argument 5 set means the script goes on while the sprite is still appearing.
			found.moving = found.moving or (args[4] != 0 and args[2] != 0 and args[3] & 0xFFFF != 0)
			_stands[key] = found
		STAND_ERASE:
			if args[0] < 0:
				_erase(_stands, _selected)
			else:
				_stands.erase(key)
		STAND_MOVE:
			if args.size() < 6 or not _stands.has(key):
				return
			var found: Dictionary = _stands[key]
			for axis in 2:
				var value: Variant = args[2 + axis]
				if not (value is int and value == KEEP):
					var coordinate: String = ["x", "y"][axis]
					found[coordinate] = value
					if value is Dictionary and (value.get("target", false)
							or (_camera_in_flight and value.has("camera"))):
						found[coordinate + "_captured"] = true
					else:
						found.erase(coordinate + "_captured")
			var waits: bool = args[5] is int and args[5] != 0
			found.moving = false if waits else found.moving or not args[1] is int or args[1] & 0xFFFF != 0
		STAND_WAIT:
			for other: Array in _stands:
				if other[0] == _selected and (args[0] < 0 or other[1] == args[0]):
					_stands[other].moving = false
		STAND_SCALE, STAND_SWAY, STAND_SHAKE:
			pass # these do not change what any query answers
		_:
			_stands_known = false


func _stand(native: int, place: int) -> Variant:
	var found: Variant = _stands.get([_selected, place])
	if native == 0x157 or native == 0x158:
		return _place(place, native - 0x157)
	if not _stands_known:
		return null
	if native == 0x15F:
		return int(found != null)
	if native == 0x151:
		return found.row if found != null else -1
	if found == null:
		return 0
	if native == 0x159 or native == 0x15A:
		return _stand_offset(found, place, "x" if native == 0x159 else "y")
	# 0x153/0x154 are the place plus the offset; 0x155/0x156 the place plus where the sprite is now.
	var axis := 0 if native == 0x153 or native == 0x155 else 1
	var live := native >= 0x155
	var spot: Variant = _place(place, axis)
	if spot == null:
		return null
	if live and found.moving:
		# Where the sprite is now depends on how far its motion has got when the script gets here, which
		# only the stage's clock knows: hand the stage a symbol. At rest it is the sprite's offset.
		# A sprite placed relative to the camera is already in world coordinates on the stage.
		var name := "x" if axis == 0 else "y"
		var base: Variant = _stand_offset(found, place, name)
		return {"stand": place, "axis": name, "offset": spot * 2} \
			if base is int or (base is Dictionary and (base.has("camera") or base.get("target", false))) else null
	var value: Variant = _stand_offset(found, place, "x" if axis == 0 else "y")
	var added: int = spot * 2 if live else spot
	if value is Dictionary:
		if value.has("camera") or value.get("target", false):
			var result: Dictionary = value.duplicate()
			result.offset += added
			return result
		return null
	return value + added if value is int else null


func _stand_offset(found: Dictionary, place: int, axis: String) -> Variant:
	if found.get(axis + "_captured", false):
		return {"stand": place, "axis": axis, "target": true, "offset": 0}
	return found[axis]


func _place(place: int, axis: int) -> Variant:
	var places: Array = catalog.get("places", [])
	if place < 0 or place >= places.size():
		return null
	var at: Vector2i = places[place].at
	return at.x if axis == 0 else at.y


static func _erase(table: Dictionary, plane: int) -> void:
	for key: Array in table.keys():
		if key[0] == plane:
			table.erase(key)
