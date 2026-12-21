extends RefCounted
## Strict reader of a generated scene graph. A manifest is used whole or not at all.
## Nodes: line, choice, pass (only changes the picture), transfer (to another scene), title (back to the title screen), end, gap.

# Bump whenever the importer or its command classification changes: it is what retires cached manifests.
const VERSION := 102

# The fields of standing sprite cues. OFFSET can keep the current coordinate,
# specify a fixed position, or refer to the camera or to a standing sprite.
const OFFSET := -1
const STAND_FIELDS := {
	"stand": {"place": TYPE_INT, "row": TYPE_INT, "character": TYPE_INT, "file": TYPE_STRING, "page": TYPE_INT,
		"from": TYPE_INT, "frames": TYPE_INT, "ease": TYPE_INT, "wait": TYPE_BOOL},
	"stand_erase": {"place": TYPE_INT, "to": TYPE_INT, "frames": TYPE_INT, "ease": TYPE_INT, "wait": TYPE_BOOL},
	"stand_move": {"place": TYPE_INT, "x": OFFSET, "y": OFFSET, "frames": TYPE_INT, "ease": TYPE_INT,
		"queued": TYPE_BOOL, "wait": TYPE_BOOL},
	"stand_scale": {"place": TYPE_INT, "x": TYPE_INT, "y": TYPE_INT, "frames": TYPE_INT, "ease": TYPE_INT,
		"queued": TYPE_BOOL, "wait": TYPE_BOOL},
	"stand_sway": {"place": TYPE_INT, "frames": TYPE_INT, "from_deg": TYPE_INT, "to_deg": TYPE_INT,
		"queued": TYPE_BOOL},
	"stand_shake": {"place": TYPE_INT, "total": TYPE_INT, "direction": TYPE_INT, "size": TYPE_INT, "frames": TYPE_INT,
		"queued": TYPE_BOOL, "wait": TYPE_BOOL},
	"stand_wait": {"place": TYPE_INT, "finish": TYPE_BOOL},
	"expression": {"at": TYPE_INT, "row": TYPE_INT, "character": TYPE_INT, "file": TYPE_STRING, "page": TYPE_INT},
}

var manifest := {}


## Returns an empty string and fills `manifest`, or says why the text cannot be used.
func parse(text: String) -> String:
	manifest = {}
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return "not a JSON object"
	var data: Dictionary = json.data
	var problem := validate(data)
	if problem.is_empty():
		manifest = _with_integers(data)
	return problem


## Check the same schema before publishing generated data and after reading it.
static func validate(data: Dictionary) -> String:
	if not _is_integer(data.get("version")) or int(data.version) != VERSION:
		return "importer version differs"
	if not data.get("sha256") is String or not data.get("scene") is String \
			or not data.get("nodes") is Array or data.nodes.is_empty() or not _is_target(data.get("entry"), data.nodes):
		return "missing hash, nodes or entry"
	for index in data.nodes.size():
		var problem := _node_problem(data.nodes[index], data.nodes)
		if not problem.is_empty():
			return "node %d: %s" % [index, problem]
	return ""


static func _node_problem(node: Variant, nodes: Array) -> String:
	if not node is Dictionary or not node.get("cues") is Array or not node.get("gaps") is Array \
			or not node.get("blocked") is Array:
		return "malformed"
	var cues: Array = node.cues
	match node.get("type"):
		"line":
			if not node.get("id") is String or not node.get("voice") is String or not node.get("after") is Array \
					or not _is_integer(node.get("text_index")) or not _is_integer(node.get("character")) \
					or not _is_integer(node.get("speaker_index")) or not _is_target(node.get("next"), nodes):
				return "malformed line"
			if node.has("add_indices") and not (node.add_indices is Array and node.add_indices.all(_is_integer)):
				return "malformed line"
			cues = cues + node.after
		"choice":
			if not node.get("id") is String or not node.get("options") is Array or node.options.is_empty():
				return "malformed choice"
			for option: Variant in node.options:
				if not option is Dictionary or not _is_integer(option.get("text_index")) \
						or not _is_target(option.get("next"), nodes):
					return "malformed option"
		"pass":
			if not _is_target(node.get("next"), nodes):
				return "malformed pass"
		"transfer":
			if not node.get("scene") is String:
				return "malformed transfer"
		"gap":
			if not node.get("reason") is String:
				return "malformed gap"
		"end", "title":
			pass
		_:
			return "unknown type"
	for cue: Variant in cues:
		if not cue is Dictionary or not cue.get("c") is String:
			return "malformed cue"
		var fields: Dictionary = STAND_FIELDS.get(cue.c, {})
		for field: String in fields:
			if not _is_field(cue, field, fields[field]):
				return "malformed %s cue: %s" % [cue.c, field]
	return ""


static func _is_field(cue: Dictionary, field: String, type: int) -> bool:
	if not cue.has(field):
		return false
	var value: Variant = cue[field]
	match type:
		TYPE_INT:
			return _is_integer(value)
		OFFSET:
			return value == null or stand_coordinate(value, field)
	return typeof(value) == type


## The expression shapes emitted by the evaluator and resolved by StoryStage.
static func stand_coordinate(value: Variant, axis: String) -> bool:
	if _is_integer(value):
		return true
	if not value is Dictionary or not _is_integer(value.get("offset")):
		return false
	if value.has("camera"):
		return value.camera == axis and value.size() == 2
	if not _is_integer(value.get("stand")) or value.get("axis") != axis:
		return false
	for key: Variant in value:
		match key:
			"stand", "axis", "offset":
				pass
			"target", "minus_target":
				if not value[key] is bool:
					return false
			"minus":
				if value[key] not in ["x", "y"]:
					return false
			_:
				return false
	return not (value.get("target", false) and value.get("minus_target", false))


static func _is_target(value: Variant, nodes: Array) -> bool:
	return _is_integer(value) and value >= 0 and value < nodes.size()


static func _is_integer(value: Variant) -> bool:
	return value is int or (value is float and value == floorf(value))


## JSON has one number type; the manifest only holds integers.
static func _with_integers(value: Variant) -> Variant:
	if value is float:
		return int(value)
	if value is Dictionary:
		var result := {}
		for key: Variant in value:
			result[key] = _with_integers(value[key])
		return result
	if value is Array:
		return value.map(func(item: Variant) -> Variant: return _with_integers(item))
	return value
