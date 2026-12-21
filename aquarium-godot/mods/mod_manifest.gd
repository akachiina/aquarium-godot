extends RefCounted
## Distribution format and public API versions have independent lifecycles.
const FORMAT := 1
const API := "0.7"
## Package format 1 understands these exact API contracts. Keep old
## contracts explicit rather than accepting an untested major/minor range.
const COMPATIBLE_APIS := ["0.1", "0.2", "0.3", "0.4", "0.5", "0.6", "0.7"]
const CAPABILITIES := [
	"assets.textures", "assets.audio", "assets.original_visuals", "assets.original_sprites", "assets.texture_override", "assets.optional_visual_priority",
	"media.native_video", "mod.compatibility", "mod.services", "mod.data", "ui.kit", "ui.controls", "ui.settings", "ui.settings_feedback", "ui.title_actions", "ui.title_button", "ui.help", "mod.surfaces", "ui.config_pages", "ui.config_restore", "story.touch_policy", "story.touch_layout", "presentation.window_frames", "input.feedback", "story.accessibility",
	"story.campaigns", "story.branch", "story.variants", "story.conditions", "story.notifications", "story.native_texture", "story.native_audio", "story.original_effects", "story.installed_presentation", "story.choice_options", "story.composition", "story.cross_campaign", "story.compatibility", "story.state", "localization", "localization.textures", "localization.regions", "localization.native_strings", "localization.fonts", "localization.story_layout"
]
const MAX_BYTES := 64 * 1024
const CONTENT_ROOT := "res://mod_content/"

static func parse(text: String) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_BYTES:
		return fail("The manifest is too large.")
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return fail("The manifest is not a JSON object.")
	var data: Dictionary = json.data
	if data.get("format") != FORMAT or data.get("api") not in COMPATIBLE_APIS:
		return fail("This mod requires a different package format or AQUARIUM mod API.")
	var extended: bool = data.api not in ["0.1", "0.2", "0.3", "0.4"]
	var id: Variant = data.get("id")
	var title: Variant = data.get("title")
	var description: Variant = data.get("description", "")
	var author: Variant = data.get("author", "")
	var version: Variant = data.get("version")
	var entry: Variant = data.get("entry")
	if not id is String or not valid_id(id):
		return fail("The manifest needs a lowercase, namespaced mod ID.")
	if not title is String or title.strip_edges().is_empty() or title.length() > 100:
		return fail("The manifest needs a title of 1–100 characters.")
	if not version is String or version_parts(version).is_empty():
		return fail("The manifest needs a numeric X.Y.Z version.")
	if not entry is String or not relative_path(entry) or not entry.ends_with(".gd"):
		return fail("The entry must be a relative GDScript path inside the mod.")
	if not description is String or description.length() > 4000:
		return fail("The mod description is invalid.")
	if not author is String or author.length() > 120:
		if extended:
			return fail("The mod author is invalid.")
		author = ""
	var dependencies: Variant = data.get("dependencies", [])
	if not dependencies is Array or dependencies.size() > 32:
		return fail("The dependency list is invalid.")
	var needs := {}
	var ceilings := {}
	for dependency: Variant in dependencies:
		if not dependency is Dictionary:
			return fail("A dependency is not a JSON object.")
		var required: Variant = dependency.get("id")
		var minimum: Variant = dependency.get("min_version")
		if not required is String or not valid_id(required) or required == id or needs.has(required) \
				or not minimum is String or version_parts(minimum).is_empty():
			return fail("A dependency ID or minimum version is invalid.")
		if extended and dependency.has("before_version"):
			var ceiling: Variant = dependency.before_version
			if not ceiling is String or version_parts(ceiling).is_empty() \
					or compare_versions(minimum, ceiling) >= 0:
				return fail("A dependency ceiling must be higher than its minimum and requires API 0.5.")
			ceilings[required] = ceiling
		needs[required] = minimum
	var conflicts: Variant = data.get("conflicts", []) if extended else []
	if not conflicts is Array or conflicts.size() > 32:
		return fail("A conflict list requires API 0.5 and at most 32 IDs.")
	var incompatible: Array[String] = []
	for conflict: Variant in conflicts:
		if not conflict is String or conflict == id or not valid_id(conflict) \
				or incompatible.has(conflict) or needs.has(conflict):
			return fail("A conflicting mod ID is invalid or also a dependency.")
		incompatible.append(conflict)
	incompatible.sort()
	var ordering := {"load_after": [], "load_before": [], "priority": 0}
	if data.api in ["0.6", "0.7"]:
		for key: String in ["load_after", "load_before"]:
			var list: Variant = data.get(key, [])
			if not list is Array or list.size() > 32:
				return fail("Invalid ordering constraint: " + key)
			for target: Variant in list:
				if not target is String or not valid_id(target) or target == id or target in ordering[key]:
					return fail("Invalid or duplicate ordering target in " + key)
				if key == "load_before" and (target in ordering.load_after or needs.has(target)):
					return fail("Contradictory ordering for " + target)
				ordering[key].append(target)
			ordering[key].sort()
		var priority: Variant = data.get("priority", 0)
		if not (priority is int or priority is float) or not is_finite(float(priority)) or absf(float(priority)) > 1000 or floorf(float(priority)) != float(priority):
			return fail("Priority must be an integer between -1000 and 1000.")
		ordering.priority = int(priority)
	return {"ok": true, "api": data.api, "id": id, "title": title, "version": version, "entry": entry,
		"priority": ordering.priority, "load_before": ordering.load_before, "load_after": ordering.load_after,
		"dependencies": needs, "ceilings": ceilings, "conflicts": incompatible, "author": author, "description": description}

static func valid_id(id: String) -> bool:
	if id.length() > 80 or id.begins_with("original.") or id.begins_with("aquarium.") or id == "original":
		return false
	var found := RegEx.create_from_string("^[a-z][a-z0-9_-]*(\\.[a-z][a-z0-9_-]*)+$").search(id)
	return found != null and found.get_end() == id.length()

static func relative_path(path: String) -> bool:
	if path.is_empty() or path.length() > 224 or path.begins_with("/") or ":" in path or "\\" in path:
		return false
	for part in path.split("/"):
		if part in ["", ".", ".."]:
			return false
	for i in path.length():
		var code := path.unicode_at(i)
		if code < 32 or code == 127:
			return false
	return true

static func version_parts(version: String) -> Array[int]:
	var parts := version.split(".")
	var numbers: Array[int] = []
	if parts.size() != 3:
		return numbers
	for part in parts:
		if part.is_empty() or part.length() > 5:
			return []
		for i in part.length():
			if part.unicode_at(i) < 48 or part.unicode_at(i) > 57:
				return []
		if int(part) > 65535 or str(int(part)) != part:
			return []
		numbers.append(int(part))
	return numbers

static func satisfies(version: String, minimum: String, before := "") -> bool:
	var candidate := version_parts(version)
	var required := version_parts(minimum)
	if candidate.is_empty() or required.is_empty() or candidate[0] != required[0]:
		return false
	return compare_versions(version, minimum) >= 0 and (before.is_empty() or compare_versions(version, before) < 0)


## Call with validated versions only.
static func compare_versions(left: String, right: String) -> int:
	var a := version_parts(left)
	var b := version_parts(right)
	for i in 3:
		if a[i] != b[i]:
			return -1 if a[i] < b[i] else 1
	return 0


static func fail(message: String) -> Dictionary:
	return {"ok": false, "error": message}
