extends RefCounted
## Owns the position in the story: scene, node, the options taken and what the screen holds there.
## It plays nothing and makes no sound; the story screen presents the steps it hands out.
## A step is {kind: "line", line, cues} or {kind: "choice", choice, cues} or {kind: "stop", reason}.

const Library := preload("res://story/story_library.gd")
const Stage := preload("res://story/story_stage.gd")
const Progress := preload("res://story/story_progress.gd")
const SAVE_VERSION := 2
const OLD_SCENE := "usual_dream" # what version 1 saves call the opening
const STEP_LIMIT := 20000

var language: String
## Every line met, oldest first: the backlog. Each carries "stage", the screen it leaves, and the menus
## answered just before it in "menus".
var lines: Array[Dictionary] = []
## The menu waiting for an answer, or {}.
var choice := {}
## Menus answered that no line has followed yet.
var pending: Array = [] # {id, options, chosen, stage, mark}

var _load: Callable
var _installed: bool # scenes come from the installed game, which can read them ahead
var _scene := {}
var _node := -1
var _entry := {} # the screen when the current scene began
var _choices: Array = [] # [{id, option}] taken in the current scene
var _history: Array = [] # [{scene, choices}] of the scenes before it
var _flags := {} # the story's own variables; no ported scene sets one yet
var _model := Stage.new() # the screen with every cue finished


## `loader` is (language, scene name) -> scene, by default the installed game's.
func _init(story_language: String, loader := Callable()) -> void:
	language = story_language
	_load = loader if loader.is_valid() else Library.scene
	_installed = not loader.is_valid()


func scene_name() -> String:
	return _scene.get("name", "")


## The screen at the current position.
func picture() -> Dictionary:
	return _model.state()


func start(first := Library.FIRST_SCENE) -> Dictionary:
	var scene: Dictionary = _load.call(language, first)
	if not scene.get("ok", false):
		return {"kind": "stop", "reason": scene.get("error", "the story is not installed")}
	_scene = scene
	_node = -1
	_entry = Stage.new().state()
	_choices = []
	_history = []
	_flags = {}
	_model = Stage.new()
	lines = []
	choice = {}
	pending = []
	return advance()


## The next line or menu. With `commit` false it only looks, and nothing moves.
func advance(commit := true) -> Dictionary:
	if _scene.is_empty():
		return {"kind": "stop", "reason": "the story has not started"}
	if not choice.is_empty():
		return {"kind": "choice", "choice": choice, "cues": []}
	return _follow(_scene.entry if _node < 0 else _scene.nodes[_node].next, _choices, commit)


## What an advance, or answering the menu with `option`, would bring. Nothing moves.
func peek(option := -1) -> Dictionary:
	if option < 0:
		return advance(false)
	if choice.is_empty() or option >= choice.options.size():
		return {}
	return _follow(choice.options[option].next, _choices + [{"id": choice.id, "option": option}], false)


## Reads what comes after the current position, as the player could meet it, one line or menu at a
## time and nearest first: next() gives {distance, node, cues, pictures}, then {}. The walk is `count`
## lines deep, shared among the options of a menu. A scene not read yet is asked for and ends its
## branch for now. Nothing moves.
class Walk extends RefCounted:
	var _language: String
	var _load: Callable
	var _installed: bool
	var _branches: Array = [] # [scene, node, screen, distance, lines left]

	func _init(language: String, loader: Callable, installed: bool) -> void:
		_language = language
		_load = loader
		_installed = installed

	func add(scene: Dictionary, index: int, screen: Dictionary, distance: int, left: int) -> void:
		_branches.append([scene, index, screen, distance, left])

	func next() -> Dictionary:
		while not _branches.is_empty():
			var found := _follow_branch(_branches.pop_front())
			if not found.is_empty():
				return found
		return {}

	func _follow_branch(branch: Array) -> Dictionary:
		var scene: Dictionary = branch[0]
		var index: int = branch[1]
		var model := Stage.new()
		model.restore(branch[2])
		var distance: int = branch[3]
		var left: int = branch[4]
		var cues: Array = []
		var pictures: Array = []
		var runner: GDScript = load("res://story/story_runner.gd")
		for step in STEP_LIMIT:
			var node: Dictionary = scene.nodes[index]
			if not node.blocked.is_empty():
				break
			cues.append_array(node.cues)
			runner._collect(model, node.cues, pictures)
			if node.type == "pass":
				index = node.next
				continue
			if node.type == "transfer":
				if _installed and not Library.loaded(_language, node.scene):
					Library.prefetch(_language, node.scene)
					break
				var following: Dictionary = _load.call(_language, node.scene)
				if not following.get("ok", false):
					break
				scene = following
				index = scene.entry
				continue
			if node.type == "line":
				runner._collect(model, node.after, pictures)
			elif node.type != "choice":
				break
			pictures.append(model.picture())
			if node.type == "choice":
				var share := maxi(1, ceili((left - 1) / float(node.options.size())))
				for option: Dictionary in node.options:
					add(scene, option.next, model.state(), distance + 1, share)
			elif left > 1:
				add(scene, node.next, model.state(), distance + 1, left - 1)
			return {"distance": distance, "node": node, "cues": cues, "pictures": pictures}
		return {}


func walk(count: int) -> Walk:
	var reading := Walk.new(language, _load, _installed)
	if _scene.is_empty():
		return reading
	var starts: Array = [_scene.entry if _node < 0 else _scene.nodes[_node].next] if choice.is_empty() \
		else choice.options.map(func(option: Dictionary) -> int: return option.next)
	for start: int in starts:
		reading.add(_scene, start, _model.state(), 1, ceili(count / float(starts.size())))
	return reading


## The whole walk at once.
func upcoming(count: int) -> Array:
	var reading := walk(count)
	var found: Array = []
	var entry := reading.next()
	while not entry.is_empty():
		found.append(entry)
		entry = reading.next()
	return found


## The pictures the screen goes through while `cues` play from `screen`, and the one they leave.
static func pictures_of(screen: Dictionary, cues: Array) -> Array:
	var model := Stage.new()
	model.restore(screen)
	var pictures: Array = []
	_collect(model, cues, pictures)
	pictures.append(model.picture())
	return pictures


## Cue by cue, and all at once as well: cues that do not wait for each other show a change from the
## screen they started on, not from the one the cue before would have left.
static func _collect(model: Stage, cues: Array, pictures: Array) -> void:
	if cues.size() > 1:
		var together := Stage.new()
		together.restore(model.state())
		together.play(cues)
		pictures.append(together.picture())
	for cue: Dictionary in cues:
		model.play([cue])
		pictures.append(model.picture())
		model.complete()


## Answers the menu. {} when there is none or no such option.
func choose(option: int) -> Dictionary:
	if choice.is_empty() or option < 0 or option >= choice.options.size():
		return {}
	var asked := choice
	choice = {}
	pending.append(_record(asked, option, _model.state(), _mark(_scene.name, _node, _entry, _choices, _history)))
	var step := _follow(asked.options[option].next, _choices + [{"id": asked.id, "option": option}], true)
	if step.kind == "stop":
		choice = asked
		pending.pop_back()
	return step


func _follow(index: int, choices: Array, commit: bool) -> Dictionary:
	var scene := _scene
	var model := Stage.new()
	model.restore(_model.state())
	var entry := _entry
	var history := _history
	var cues: Array = []
	for step in STEP_LIMIT:
		var node: Dictionary = scene.nodes[index]
		if not node.blocked.is_empty():
			return {"kind": "stop", "reason": "commands not implemented yet in %s: %s" % [scene.name, ", ".join(node.blocked)]}
		cues.append_array(node.cues)
		_apply(model, node.cues)
		match str(node.type):
			"pass":
				index = node.next
				continue
			"transfer":
				var following: Dictionary = _load.call(language, node.scene)
				if not following.get("ok", false):
					return {"kind": "stop", "reason": following.get("error", "cannot open " + str(node.scene))}
				history = history + [{"scene": scene.name, "choices": choices}]
				choices = []
				entry = model.state()
				scene = following
				index = scene.entry
				continue
			"line", "choice":
				if node.type == "line":
					_apply(model, node.after)
				if commit:
					_scene = scene
					_node = index
					_entry = entry
					_choices = choices
					_history = history
					_model = model
				if node.type == "choice":
					if commit:
						choice = node
					return {"kind": "choice", "choice": node, "cues": cues}
				var line := _line(node, model.state(), _mark(scene.name, index, entry, choices, history))
				if commit:
					line["menus"] = pending
					pending = []
					lines.append(line)
				return {"kind": "line", "line": line, "cues": cues}
			"title":
				return {"kind": "stop", "reason": scene.name + " returns to the title", "title": true, "cues": cues}
			"gap":
				return {"kind": "stop", "reason": "%s: %s" % [scene.name, node.reason]}
			_:
				return {"kind": "stop", "reason": scene.name + " ends here"}
	return {"kind": "stop", "reason": scene.name + " goes in a circle"}


static func _apply(model: Stage, cues: Array) -> void:
	model.play(cues)
	model.complete()


static func _mark(scene: String, index: int, entry: Dictionary, choices: Array, history: Array) -> Dictionary:
	return {"scene": scene, "node": index, "entry": entry, "choices": choices, "history": history}


static func _line(node: Dictionary, stage: Dictionary, mark: Dictionary) -> Dictionary:
	var line := node.duplicate()
	line["stage"] = stage
	line["mark"] = mark
	line["menus"] = []
	return line


static func _record(menu: Dictionary, option: int, stage: Dictionary, mark: Dictionary) -> Dictionary:
	return {"id": menu.id, "chosen": option, "stage": stage, "mark": mark,
		"options": menu.options.map(func(entry: Dictionary) -> String: return entry.get("text", ""))}


## Goes back to a line of the backlog; what came after it is forgotten.
func jump(index: int) -> bool:
	if index < 0 or index >= lines.size() or not _return_to(lines[index].mark, lines[index].stage):
		return false
	choice = {}
	pending = []
	lines.resize(index + 1)
	return true


## Goes back to a menu of the backlog: number `menu` of those before line `index` (the number of lines
## stands for the pending ones).
func jump_menu(index: int, menu: int) -> bool:
	if index < 0 or index > lines.size():
		return false
	var menus: Array = pending if index == lines.size() else lines[index].menus
	if menu < 0 or menu >= menus.size() or not _return_to(menus[menu].mark, menus[menu].stage):
		return false
	choice = _scene.nodes[_node]
	pending = menus.slice(0, menu)
	lines.resize(index)
	return true


func _return_to(mark: Dictionary, stage: Dictionary) -> bool:
	var scene: Dictionary = _load.call(language, mark.scene)
	if not scene.get("ok", false):
		return false
	_scene = scene
	_node = mark.node
	_entry = mark.entry
	_choices = mark.choices
	_history = mark.history
	_model = Stage.new()
	_model.restore(stage)
	return true


## What a save holds. The screen and the backlog are worked out again from it.
func snapshot(text_complete: bool) -> Dictionary:
	var beat: String = choice.id if not choice.is_empty() else lines.back().id if not lines.is_empty() else ""
	return {"version": SAVE_VERSION, "language": language, "scene": scene_name(), "beat": beat, "text_complete": text_complete,
		"flags": _flags.duplicate(true), "entry": _entry.duplicate(true), "choices": _choices.duplicate(true),
		"history": _history.duplicate(true)}


## Older saves can be missing the locale. Do not take a corrupt value as a script language.
static func language_of(saved: Dictionary, fallback: String) -> String:
	var code := str(saved.get("language", ""))
	if code in ["jp", "en"]:
		return code
	return "jp" if not opening_scene_of(saved).is_empty() else fallback


## Rebuilds the position a save describes, without playing anything. False leaves this runner as it was.
func restore(saved: Dictionary) -> bool:
	var data := _normalized(saved)
	if data.is_empty():
		return false
	var rebuilt: RefCounted = get_script().new(language, _load)
	# The scenes before only feed the backlog: if one can no longer be replayed, the save still opens.
	var screen := Stage.new().state()
	for past: Dictionary in data.history:
		if not rebuilt._replay(past.scene, screen, past.choices, ""):
			rebuilt.lines.clear()
			rebuilt.pending = []
			break
		rebuilt._history = rebuilt._history + [past]
		screen = rebuilt.picture()
	rebuilt._history = data.history
	var beat := Progress.localized_beat(data.beat, str(saved.get("language", "")), language)
	if not rebuilt._replay(data.scene, data.entry, data.choices, beat):
		return false
	lines = rebuilt.lines
	choice = rebuilt.choice
	pending = rebuilt.pending
	_scene = rebuilt._scene
	_node = rebuilt._node
	_entry = rebuilt._entry
	_choices = rebuilt._choices
	_history = rebuilt._history
	_flags = data.flags
	_model = rebuilt._model
	return true


## Walks a scene from its start along the saved options until the line or menu `target`,
## or to its way out when `target` is empty.
func _replay(name: String, entry: Dictionary, choices: Array, target: String) -> bool:
	var scene: Dictionary = _load.call(language, name)
	if not scene.get("ok", false):
		return false
	_scene = scene
	_entry = entry
	_choices = []
	_model = Stage.new()
	_model.restore(entry)
	var index: int = scene.entry
	var taken := 0
	for step in STEP_LIMIT:
		var node: Dictionary = scene.nodes[index]
		if not node.blocked.is_empty():
			return false
		_apply(_model, node.cues)
		var arrived: bool = taken == choices.size() and not target.is_empty() \
			and (node.get("id") == target or node.get("alias") == target)
		match str(node.type):
			"pass":
				index = node.next
			"line":
				_apply(_model, node.after)
				var line := _line(node, _model.state(), _mark(name, index, entry, _choices, _history))
				line["menus"] = pending
				pending = []
				lines.append(line)
				if arrived:
					_node = index
					return true
				index = node.next
			"choice":
				if arrived:
					_node = index
					choice = node
					return true
				if taken >= choices.size() or choices[taken].id != node.id \
						or choices[taken].option >= node.options.size():
					return false
				pending.append(_record(node, choices[taken].option, _model.state(),
					_mark(name, index, entry, _choices, _history)))
				index = node.options[choices[taken].option].next
				_choices = _choices + [choices[taken]]
				taken += 1
			"transfer":
				return target.is_empty() and taken == choices.size()
			_:
				return false
	return false


## A save of either version as version 2, or {} when it is not one.
static func _normalized(saved: Dictionary) -> Dictionary:
	if not saved.get("beat") is String or not saved.get("text_complete") is bool:
		return {}
	var fresh := Stage.new().state()
	if saved.get("version") == 1:
		if saved.get("scene") != OLD_SCENE:
			return {}
		return {"scene": Library.FIRST_SCENE, "beat": saved.beat, "entry": fresh, "choices": [], "history": [], "flags": {}}
	if saved.get("version") != SAVE_VERSION or not saved.get("scene") is String or not saved.get("entry") is Dictionary \
			or not saved.get("flags") is Dictionary or not _valid_choices(saved.get("choices")) \
			or not saved.get("history") is Array:
		return {}
	for past: Variant in saved.history:
		if not past is Dictionary or not past.get("scene") is String or not _valid_choices(past.get("choices")):
			return {}
	# A stage that learns something new reads an older save with that part empty.
	for key: String in fresh:
		if saved.entry.has(key):
			var value: Variant = saved.entry[key]
			if typeof(value) != typeof(fresh[key]) and not (key == "background" and value is Dictionary):
				return {}
			fresh[key] = value
	# Older saves omit portrait fields. Replaying the same graph supplies the authored cues.
	if saved.entry.get("expression_portraits") is Dictionary:
		fresh["expression_portraits"] = saved.entry.expression_portraits
	if saved.entry.get("portraits_hidden") is bool:
		fresh["portraits_hidden"] = saved.entry.portraits_hidden
	# Present only while the screen is zoomed, so a fresh stage does not list it.
	if saved.entry.get("screen_zoom") is float:
		fresh["screen_zoom"] = saved.entry.screen_zoom
	if saved.entry.get("blur") is Array:
		fresh["blur"] = saved.entry.blur
	if saved.entry.get("groups") is Dictionary:
		fresh["groups"] = saved.entry.groups
	if saved.entry.get("loop_levels") is Dictionary:
		fresh["loop_levels"] = saved.entry.loop_levels
	return {"scene": saved.scene, "beat": saved.beat, "entry": fresh, "choices": saved.choices,
		"history": saved.history, "flags": saved.flags}


static func _valid_choices(choices: Variant) -> bool:
	return choices is Array and choices.all(func(taken: Variant) -> bool:
		return taken is Dictionary and taken.get("id") is String and taken.get("option") is int and taken.option >= 0)


## What SAVE/LOAD shows of where `runner` is: {id, text, speaker, character, stage, language}, or {}.
static func card_of(runner: RefCounted) -> Dictionary:
	if runner.lines.is_empty():
		return {}
	var line: Dictionary = runner.lines.back()
	var card := {"id": line.id, "text": line.text, "speaker": line.get("speaker", ""),
		"character": line.get("character", -1), "stage": runner.picture(), "language": runner.language}
	if not runner.choice.is_empty(): # the original lists the options in place of a line
		card.text = "".join(runner.choice.options.map(
			func(option: Dictionary) -> String: return "[%s]" % option.text.strip_edges()))
		card.speaker = ""
	return card


## The scene a save stands in, or "" when it is not a save.
static func scene_of(saved: Dictionary) -> String:
	var opening := opening_scene_of(saved)
	return _normalized(saved).get("scene", "") if opening.is_empty() else opening


## The opening menu has no narrative beat or selected language yet.
static func opening_scene_of(saved: Dictionary) -> String:
	var scene := str(saved.get("opening_scene", ""))
	return scene if saved.size() == 1 and scene in [Library.FIRST_SCENE, Library.EXTRA_SCENE] else ""


static func opening_card(saved: Dictionary) -> Dictionary:
	var scene := opening_scene_of(saved)
	if scene.is_empty():
		return {}
	var labels: Array = preload("res://presentation/localized_paths.gd").OPENING_LABELS
	return {"id": scene + ":opening", "text": "[%s][%s]" % [labels[0], labels[1]],
		"speaker": "", "character": -1, "stage": Stage.new().state(), "language": "jp"}


## Whether describe() already has this one, and costs nothing.
static func is_described(save_language: String, saved: Dictionary) -> bool:
	return Library.described.has(save_language + var_to_str(saved))


## The line a save shows (its text and screen), or {} when it cannot be resolved. IDs are the same in
## every language, so "" takes whichever can be read.
static func describe(save_language: String, saved: Dictionary) -> Dictionary:
	if saved.is_empty():
		return {}
	if not opening_scene_of(saved).is_empty():
		return opening_card(saved)
	var key := save_language + var_to_str(saved)
	if Library.described.has(key):
		return Library.described[key]
	for candidate: String in ([save_language] if not save_language.is_empty() else ["en", "jp"]):
		var runner: RefCounted = (load("res://story/story_runner.gd") as GDScript).new(candidate)
		if runner.restore(saved):
			var line := card_of(runner)
			if not line.is_empty():
				Library.described[key] = line
				return line
	# Not remembered: the story data may only be missing for now.
	return {}
