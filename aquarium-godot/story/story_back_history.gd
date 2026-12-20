extends RefCounted
## The native Previous command keeps the last three non-quick checkpoints.
## Ordinary saves carry stable targets, not mutable runner snapshots.

const UiLocale := preload("res://presentation/ui_locale.gd")
const Library := preload("res://story/story_library.gd")
const SAVE_KEY := "back_v1"
const LIMIT := 3


static func push(records: Array, target: Dictionary) -> Array:
	var result := records.duplicate()
	result.append(target)
	return result.slice(maxi(0, result.size() - LIMIT))


static func entry(scene: String, language: String) -> Dictionary:
	return {"kind": "entry", "scene": scene, "language": language}


static func answer_opening(records: Array, scene: String, language: String) -> Array:
	var before := [entry(scene, "jp")] if records.is_empty() else records
	var result := push(before, {"kind": "opening", "scene": scene})
	# English is a new script, whose AddBackStatus records its start before any line.
	return push(result, entry(scene, language)) if language != "jp" else result


## A missing/malformed history never invalidates the narrative position in an older save.
static func from_save(saved: Dictionary) -> Variant:
	var supplied: Variant = saved.get(SAVE_KEY)
	if not supplied is Array or supplied.size() > LIMIT:
		return null
	var result: Array = []
	for target: Variant in supplied:
		if not target is Dictionary or not target.get("scene") is String:
			return null
		var scene: String = target.scene
		match target.get("kind"):
			"entry":
				if scene not in [Library.FIRST_SCENE, Library.EXTRA_SCENE] or not target.get("language") is String:
					return null
				var language: String = target.language
				if Library._story_locale(language) != language:
					if saved.get("mod_text_source") != "jp" or Library.Campaigns.Locales.normalize(language).is_empty():
						return null
					language = "jp"
				result.append(entry(scene, language))
			"opening":
				if scene not in [Library.FIRST_SCENE, Library.EXTRA_SCENE]:
					return null
				result.append({"kind": "opening", "scene": scene})
			"choice":
				var id: Variant = target.get("id")
				if scene.is_empty() or not id is String or not id.begins_with(scene + ":"):
					return null
				result.append({"kind": "choice", "scene": scene, "id": id})
			_:
				return null
	return result


static func previous_message(language: String) -> String:
	return UiLocale.text("story.returned_previous_choice", "Returned to the previous choice." if language == "en" else "前の選択肢に戻りました")
