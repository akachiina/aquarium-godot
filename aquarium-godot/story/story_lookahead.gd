extends RefCounted
## Gets ready what the next lines take, before they are reached: pictures (on the cache's workers),
## voices and sounds, and the glyphs of their text.

const Runner := preload("res://story/story_runner.gd")
const ImageSource := preload("res://presentation/image_source.gd")
const Visuals := preload("res://story/story_visuals.gd")
const NarrationGlyphs := preload("res://story/narration_glyphs.gd")
const Limits := preload("res://presentation/resource_limits.gd")
const TURN_PRIORITY := -1

var _visuals: Visuals
var _audio: Node
var _glyphs: NarrationGlyphs
var _ink: Callable # character -> Color
var _walk: Runner.Walk # the reading under way, a little of it each frame
var _read: Array = [] # [keys] of what the walk has met, nearest first
var _pinned: Array = []
var _sounds: Array = [] # still to load, nearest first
var _texts: Array = [] # [text, ink] still to rasterize, nearest first
var _due: Array = [] # [text, ink] being waited for
var _required: Dictionary[String, Callable] = {} # deduplicated asset plan for the active turn
var _turn_expressions := {}
var _playing_expressions := {} # held until the next line is presented
var _preparing := false
var _pinned_cache_id := 0


func _init(visuals: Visuals, audio: Node, glyphs: NarrationGlyphs, ink: Callable) -> void:
	_visuals = visuals
	_audio = audio
	_glyphs = glyphs
	_ink = ink


## Starts reading ahead from where the runner stands. The next line is asked for at once.
func update(runner: Runner, rush: bool) -> void:
	_sounds.clear()
	_texts.clear()
	_read = [request([runner.picture()])]
	_pinned = _read[0].duplicate()
	_walk = runner.walk(Limits.depth(rush, OS.has_feature("mobile"), Visuals.cache().budget))
	_read_one()
	_pin_required()


## Asks for the pictures; returns their keys.
func request(pictures: Array, priority := 0) -> Array:
	var keys: Array = []
	for picture: Dictionary in pictures:
		for need: Array in _needs(picture):
			Visuals.cache().request(need[0], need[1], priority)
			keys.append(need[0])
	return keys


## The requested turn owns its assets until it can be presented. An optional
## lookahead pass must not evict them or repeatedly derive the same picture plan.
func prepare_turn(pictures: Array, text: String, ink: Color, portrait := "") -> void:
	var former := _required.keys()
	_required.clear()
	_turn_expressions = {}
	if not portrait.is_empty():
		pictures = pictures + [_portrait_plan(portrait)]
	for picture: Dictionary in pictures:
		for need: Array in _needs(picture):
			if not _required.has(need[0]):
				_required[need[0]] = need[1]
			if picture.get("expression_assets", false):
				_turn_expressions[need[0]] = true
	var cache := Visuals.cache()
	for key: String in former:
		if not _required.has(key):
			cache.release_urgency(key, TURN_PRIORITY, _pinned.has(key))
	_due = [[text, ink]]
	_preparing = true
	_pin_required()


func turn_ready() -> bool:
	var cache := Visuals.cache()
	for key: String in _required:
		if not cache.has(key) and not cache.failed(key):
			return false
	return _due.is_empty() or _glyphs.has_all(_due[0][0], _due[0][1])


func finish_turn() -> void:
	_playing_expressions = _turn_expressions
	_turn_expressions = {}
	_preparing = false
	_required.clear()
	_due.clear()
	_pin_required()


func _pin_required() -> void:
	var cache := Visuals.cache()
	cache.pin(_pinned + _required.keys() + _playing_expressions.keys())
	_pinned_cache_id = cache.get_instance_id()


## A frame's share of the work that stays on the main thread, up to `usec`.
func work(usec := 4000) -> void:
	var until := Time.get_ticks_usec() + usec
	var cache := Visuals.cache()
	if _preparing:
		# A different overlay may have pruned the queue. Reuse the compact plan;
		# never re-resolve atlases or touch already resident textures here.
		if cache.get_instance_id() != _pinned_cache_id:
			_pin_required()
		for key: String in _required:
			if not cache.has(key) and not cache.failed(key):
				cache.request(key, _required[key], TURN_PRIORITY)
	cache.pump_frame(usec)
	while not _due.is_empty() and Time.get_ticks_usec() < until:
		if _glyphs.prepare(_due[0][0], _due[0][1], until):
			_due.pop_front()
	if _preparing:
		return
	while _walk != null:
		_read_one()
		if Time.get_ticks_usec() >= until:
			break
	while not _sounds.is_empty() and Time.get_ticks_usec() < until:
		_audio.prepare([_sounds.pop_front()])
	while not _texts.is_empty() and Time.get_ticks_usec() < until:
		if _glyphs.prepare(_texts[0][0], _texts[0][1], until):
			_texts.pop_front()


func busy() -> bool:
	return _walk != null or not Visuals.cache().idle() or not _sounds.is_empty() or not _texts.is_empty() \
		or not _due.is_empty()


func _read_one() -> void:
	var entry := _walk.next()
	var cache := Visuals.cache()
	if entry.is_empty():
		_walk = null
		var wanted: Array = []
		# Farthest first: the nearest are then the most recently used, the last the cache would drop.
		for index in range(_read.size() - 1, -1, -1):
			wanted.append_array(_read[index])
		for key: String in wanted:
			cache.texture(key)
		cache.keep_only(wanted + _required.keys() + _playing_expressions.keys())
		_pin_required()
		return
	var portrait := str(entry.node.get("portrait", ""))
	var pictures: Array = entry.pictures if portrait.is_empty() else entry.pictures + [_portrait_plan(portrait)]
	var keys := request(pictures, entry.distance)
	_read.append(keys)
	if entry.distance <= Limits.pinned_lines(cache.budget):
		_pinned.append_array(keys)
		_pin_required()
	var node: Dictionary = entry.node
	_sounds.append({"voice": node.get("voice", ""), "cues": entry.cues, "after": node.get("after", [])})
	if node.type == "line":
		_texts.append([node.text, _ink.call(node.get("character", -1))])


func _needs(picture: Dictionary) -> Array:
	var needs := _visuals.needs(picture)
	var portrait: String = picture.get("dialogue_portrait", "")
	if not portrait.is_empty() and portrait == portrait.get_file() and portrait.ends_with(".png"):
		var path := "face/b" + portrait
		if ImageSource.has(path):
			needs.append([path, ImageSource.image.bind(path)])
	return needs


static func _portrait_plan(portrait: String) -> Dictionary:
	return {"background": null, "layers": {}, "expression_assets": true, "dialogue_portrait": portrait}
