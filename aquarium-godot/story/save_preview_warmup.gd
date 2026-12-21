extends RefCounted
## Speculative work is limited to the page the player would see on opening
## SAVE/LOAD, and requests never reserve or pin story cache entries.

const Saves := preload("res://story/story_saves.gd")
const Runner := preload("res://story/story_runner.gd")
const Visuals := preload("res://story/story_visuals.gd")
const Cache := preload("res://presentation/asset_cache.gd")
const SLOTS_PER_PAGE := 12
const POLL_MSEC := 80

var _active := false
var _target: Array = []
var _language := ""
var _todo: Array[Dictionary] = []
var _next_poll := 0


func prepare(saves: Saves, language: String, page: int) -> void:
	var target := [saves.get_instance_id(), saves.catalog_revision, page]
	if target == _target and language == _language:
		return
	reset(saves)
	_active = true
	_target = target
	_language = language
	var first := page * SLOTS_PER_PAGE + 1
	for slot in range(first, mini(first + SLOTS_PER_PAGE, Saves.TOTAL_SLOTS + 1)):
		var snapshot: Dictionary = saves.display_source(slot).get("snapshot", {})
		if snapshot.is_empty() or not Runner.Campaigns.restore_error(snapshot).is_empty() 				or not Runner.opening_scene_of(snapshot).is_empty():
			continue
		var locale := Runner.language_of(snapshot, language)
		var key := saves.cards.lookup_key(snapshot, locale)
		var entry := {"snapshot": snapshot, "language": locale, "key": key}
		if not saves.cards.get_card(snapshot, locale, key).is_empty() 				or saves.cards.request(snapshot, locale, key, true):
			_todo.append(entry)


func pump(saves: Saves, visuals: Visuals, now: int) -> void:
	if _todo.is_empty() or visuals == null or now < _next_poll:
		return
	_next_poll = now + POLL_MSEC
	var cache := Visuals.cache()
	if cache.budget == 0 or not cache.idle() or cache.bytes() >= cache.budget * 3 / 4:
		return
	for index in _todo.size():
		var entry := _todo[index]
		if saves.cards.pending(entry.key):
			continue
		var card := saves.cards.get_card(entry.snapshot, entry.language, entry.key)
		_todo.remove_at(index)
		if card.has("stage"):
			visuals.request_thumbnail(card.stage, Cache.SPECULATIVE_PRIORITY)
		break # one card per slice, on otherwise idle cache workers


func reset(saves: Saves) -> void:
	if not _active:
		return
	_active = false
	saves.cards.cancel_speculative()
	Visuals.cache().cancel_speculative()
	_target.clear()
	_todo.clear()
	_next_poll = 0
