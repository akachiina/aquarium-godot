extends RefCounted
## Experimental registry. Resolving text never changes the engine or game locale.

var _entries: Dictionary = {}

## A single mod owns a locale. First successful registration wins; rejected entries
## do not change any data. JP/JA and EN (including variants) belong to the base game.
func register(owner: String, locale: String, display_name: String, ui: Dictionary, story: Dictionary) -> bool:
	var tag := normalize(locale)
	if owner.is_empty() or display_name.strip_edges().is_empty() or display_name.length() > 60 or tag.is_empty():
		return false
	if _reserved(tag) or _entries.has(tag) or (ui.is_empty() and story.is_empty()):
		return false
	if not _valid_messages(ui, false) or not _valid_messages(story, true):
		return false
	_entries[tag] = {"owner": owner, "name": display_name.strip_edges(),
		"ui": ui.duplicate(), "story": story.duplicate(), "revision": JSON.stringify(story).sha256_text()}
	return true


## Case-insensitive lookup, with underscore accepted at input for OS locale strings.
static func normalize(locale: String) -> String:
	var tag := locale.strip_edges().replace("_", "-").to_lower()
	if tag.length() > 48:
		return ""
	var parts := tag.split("-")
	for i in parts.size():
		var part := parts[i]
		if part.is_empty() or part.length() > 8 or (i == 0 and part.length() < 2):
			return ""
		for code in part:
			var letter: bool = code >= "a" and code <= "z"
			var digit: bool = code >= "0" and code <= "9"
			if not letter and (i == 0 or not digit):
				return ""
	return tag


func remove_owner(owner: String) -> void:
	for tag: String in _entries.keys():
		if _entries[tag].owner == owner:
			_entries.erase(tag)


func supports(domain: String, locale: String) -> bool:
	if domain != "ui" and domain != "story":
		return false
	var entry: Dictionary = _entries.get(normalize(locale), {})
	return entry.has(domain) and not entry[domain].is_empty()


func locales(domain: String) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var tags := _entries.keys()
	tags.sort()
	for tag: String in tags:
		if supports(domain, tag):
			var entry: Dictionary = _entries[tag]
			results.append({"locale": tag, "name": entry.name, "owner": entry.owner})
	return results


## Choices for START/EXTRA exclude catalogues that translate only a mod's
## independent campaign. Prefix matching is on the script identifier only.
func original_story_locales(first: String) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	for entry: Dictionary in locales("story"):
		var messages: Dictionary = _entries[entry.locale].story
		for key: String in messages:
			var script := key.get_slice(":", 0)
			var matches := script == first if first == "append" else script.begins_with("aqu_")
			if matches:
				results.append(entry)
				break
	return results


func installer_strings(locale: String) -> Dictionary:
	var original: Dictionary = _entries.get(normalize(locale), {}).get("ui", {})
	var selected := {}
	for key: String in original:
		if key.begins_with("installer.") and original[key].length() <= 4000:
			selected[key] = original[key]
			if selected.size() >= 256:
				break
	return selected


func owner(locale: String) -> String:
	return _entries.get(normalize(locale), {}).get("owner", "")


func story_revision(locale: String) -> String:
	return _entries.get(normalize(locale), {}).get("revision", "")


func resolve_ui(locale: String, key: String, fallback: String) -> String:
	return _resolve("ui", locale, key, fallback)


func resolve_story(locale: String, script_id: String, line_id: String, fallback: String) -> String:
	return _resolve("story", locale, "%s:%s" % [script_id, line_id], fallback)


## A speaker translation is display-only. It doesn't turn narration into
## dialogue and can't carry line breaks, inline commands or speaker IDs.
func resolve_speaker(locale: String, script_id: String, line_id: String, original: String) -> String:
	if original.is_empty():
		return original
	var name := resolve_story(locale, script_id, line_id + ".speaker", original).strip_edges()
	return original if name.is_empty() or name.length() > 80 or "\n" in name or "\r" in name else name


func _resolve(domain: String, locale: String, key: String, fallback: String) -> String:
	var entry: Dictionary = _entries.get(normalize(locale), {})
	var values: Dictionary = entry.get(domain, {})
	return values.get(key, fallback)


static func _reserved(tag: String) -> bool:
	return tag.get_slice("-", 0) in ["jp", "ja", "en"]


static func _valid_messages(table: Dictionary, story: bool) -> bool:
	for key in table:
		if not key is String or key.is_empty() or key.strip_edges() != key or not table[key] is String:
			return false
		if story:
			var parts: PackedStringArray = key.split(":")
			if parts.size() != 2 or parts[0].strip_edges().is_empty() or parts[1].strip_edges().is_empty():
				return false
	return true
