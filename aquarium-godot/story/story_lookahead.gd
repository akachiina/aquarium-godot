extends RefCounted
## Gets ready what the next lines take, before they are reached: pictures (on the cache's workers),
## voices and sounds, and the glyphs of their text.

const Runner := preload("res://story/story_runner.gd")
const Visuals := preload("res://story/story_visuals.gd")
const NarrationGlyphs := preload("res://story/narration_glyphs.gd")
const Limits := preload("res://presentation/resource_limits.gd")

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
	Visuals.cache().pin(_pinned)


## Asks for the pictures; returns their keys.
func request(pictures: Array, priority := 0) -> Array:
	var keys: Array = []
	for picture: Dictionary in pictures:
		keys.append_array(_visuals.request(picture, priority))
	return keys


## Asks for the glyphs of a line that is about to be shown, before any other work.
func request_text(text: String, ink: Color) -> void:
	_due = [[text, ink]]


func ready(pictures: Array) -> bool:
	return pictures.all(_visuals.ready) and _due.all(func(due: Array) -> bool: return _glyphs.has_all(due[0], due[1]))


## A frame's share of the work that stays on the main thread, up to `usec`.
func work(usec := 4000) -> void:
	var until := Time.get_ticks_usec() + usec
	Visuals.cache().pump(usec)
	while not _due.is_empty() and Time.get_ticks_usec() < until:
		if _glyphs.prepare(_due[0][0], _due[0][1], until):
			_due.pop_front()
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
		cache.keep_only(wanted)
		cache.pin(_pinned)
		return
	var keys := request(entry.pictures, entry.distance)
	_read.append(keys)
	if entry.distance <= Limits.pinned_lines(cache.budget):
		_pinned.append_array(keys)
		cache.pin(_pinned)
	var node: Dictionary = entry.node
	_sounds.append({"voice": node.get("voice", ""), "cues": entry.cues, "after": node.get("after", [])})
	if node.type == "line":
		_texts.append([node.text, _ink.call(node.get("character", -1))])
