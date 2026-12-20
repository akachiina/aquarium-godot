extends RefCounted
## Runtime narrative additions. Registered data is compiled once, never executes
## mod script on a story worker, and is not written into the original importer.
const Composition := preload("res://mods/mod_story_composition.gd")
const Progress := preload("res://story/story_progress.gd")
const GraphPatch := preload("res://mods/mod_graph_patch.gd")
const EffectsCatalog := preload("res://mods/mod_effect_catalog.gd")
const VisualCatalog := preload("res://mods/mod_visual_catalog.gd")
const Table := preload("res://config/button_table.gd")
const Samples := preload("res://presentation/story_sample.gd")
const StandCatalog := preload("res://installation/stand_catalog.gd")
const Manifest := preload("res://mods/mod_manifest.gd")
const Locales := preload("res://mods/mod_locale.gd")
static var locales: Locales
const SCHEMA := 1 # Frozen input for the release 0.2/0.3 exact-content hash.
const SAVE_FORMAT := 2
const COMPOSITION_ID := "aquarium.composition/default"
const COMPOSITION_ENTRY := COMPOSITION_ID + "/aqu_01_01"
const COMPOSITION_EXTRA := COMPOSITION_ID + "/append"
static var _compositions := {}
static var _campaigns := {}

static func clear() -> void:
	_campaigns.clear()
	_compositions = {}

static func remove_owner(owner: String) -> void:
	for key: String in _campaigns.keys():
		if _campaigns[key].owner == owner:
			_campaigns.erase(key)

static func register(owner: String, id: String, title: String, start: String, chapters: Dictionary, game_root := "") -> bool:
	var key := owner + "/" + id
	if not Manifest.valid_id(owner) or not _component(id) or title.strip_edges().is_empty() \
			or title.length() > 120 or _campaigns.has(key) or not chapters.has(start) \
			or chapters.size() > 128:
		return false
	var compiled := {}
	var source_assets := {"root": game_root, "owner": owner}
	var ids := chapters.keys()
	# Deterministic fingerprint independent of insertion order of the chapters.
	if not ids.all(func(chapter): return chapter is String and _component(chapter)):
		return false
	ids.sort()
	for chapter: String in ids:
		var nodes := _compile(chapters[chapter], key, chapter, chapters, source_assets)
		if nodes.is_empty():
			return false
		compiled[chapter] = {"ok": true, "name": key + "/" + chapter, "entry": 0, "nodes": nodes}
	_campaigns[key] = {"id": key, "owner": owner, "title": title,
		"entry": key + "/" + start, "chapters": compiled,
		"revision": var_to_str([SCHEMA, start, compiled]).sha256_text(),
		"save_revision": _save_revision("campaign", [start, _chapter_structure(compiled)])}
	return true

## An opt-in variant of the original campaign, not a patch to the vanilla
## cache. The anchor is a published beat ID. An absent anchor fails closed.
static func register_branch(owner: String, id: String, title: String, chapter: String,
		beat: String, prompt_enter: String, prompt_continue: String, added_line: String) -> bool:
	var key := owner + "/" + id
	if not Manifest.valid_id(owner) or not _component(id) or not _component(chapter) \
			or not beat.begins_with(chapter + ":") or not beat.get_slice(":", 1).is_valid_int() \
			or beat.get_slice_count(":") != 2 or title.strip_edges().is_empty() or title.length() > 120 \
			or _campaigns.has(key) or prompt_enter.strip_edges().is_empty() or prompt_continue.strip_edges().is_empty() \
			or added_line.strip_edges().is_empty():
		return false
	var patch := {"chapter": chapter, "beat": beat, "enter": prompt_enter,
		"continue": prompt_continue, "text": added_line}
	_campaigns[key] = {"id": key, "owner": owner, "title": title,
		"entry": key + "/aqu_01_01", "patch": patch,
		"revision": var_to_str([SCHEMA, patch]).sha256_text(),
		"save_revision": _save_revision("branch", _patch_structure(patch))}
	return true

## Register multiple explicit anchor recipes as one opt-in route. The
## chapter/beat pair, not array order, determines the injected identifiers.
static func register_variant(owner: String, id: String, title: String, recipes: Array, game_root := "") -> bool:
	var key := owner + "/" + id
	if not Manifest.valid_id(owner) or not _component(id) or title.strip_edges().is_empty() \
			or title.length() > 120 or _campaigns.has(key) or recipes.is_empty() or recipes.size() > 32:
		return false
	var adopted := {}
	var source_assets := {"root": game_root, "owner": owner}
	for recipe: Variant in recipes:
		if not recipe is Dictionary:
			return false
		var beat: Variant = recipe.get("beat")
		if not beat is String or not _original_beat(beat) or adopted.has(beat):
			return false
		var chapter: String = beat.get_slice(":", 0)
		var patch: Dictionary
		if recipe.has("option"):
			var caption: Variant = recipe.option
			var resume: Variant = recipe.get("resume_option")
			if not caption is String or caption.strip_edges().is_empty() or caption.length() > 120 \
					or not resume is int or resume < 0 or resume > 7 or recipe.has("when") \
					or recipe.has("enter") or recipe.has("continue"):
				return false
			patch = {"chapter": chapter, "beat": beat, "option": caption, "resume_option": resume}
		else:
			var enter: Variant = recipe.get("enter")
			var skip: Variant = recipe.get("continue")
			if not enter is String or enter.strip_edges().is_empty() or not skip is String or skip.strip_edges().is_empty():
				return false
			patch = {"chapter": chapter, "beat": beat, "enter": enter, "continue": skip}
		if recipe.has("nodes"):
			var authored: Variant = recipe.nodes
			if not authored is Array or authored.is_empty() or authored.size() > 128 \
					or not authored.any(func(node): return node is Dictionary and node.get("type") in ["return", "title"]):
				return false
			var nodes := _compile(authored, key, chapter, {chapter: authored}, source_assets, true)
			if nodes.is_empty():
				return false
			patch["nodes"] = nodes
		else:
			var lines := _variant_lines(recipe, source_assets)
			if lines.is_empty():
				return false
			patch["lines"] = lines
		var condition: Variant = recipe.get("when", {})
		if not condition is Dictionary:
			return false
		if not condition.is_empty():
			var choice: Variant = condition.get("choice")
			var option: Variant = condition.get("option")
			if not choice is String or not _original_beat(choice) or not option is int or option < 0 or option > 7:
				return false
			patch["when"] = {"choice": choice, "option": option}
		adopted[beat] = patch
	var keys := adopted.keys()
	keys.sort()
	var patches: Array = keys.map(func(beat: String): return adopted[beat])
	_campaigns[key] = {"id": key, "owner": owner, "title": title,
		"entry": key + "/aqu_01_01", "patches": patches,
		"revision": var_to_str([SCHEMA, "variant", patches]).sha256_text(),
		"save_revision": _save_revision("variant", patches.map(_patch_structure))}
	return true

static func _variant_lines(recipe: Dictionary, assets: Dictionary) -> Array:
	var single := {"text": recipe.get("text")}
	if recipe.has("voice_clip"):
		single["voice_clip"] = recipe.voice_clip
	if recipe.has("after_presentation"):
		single["after_presentation"] = recipe.after_presentation
	var authored: Variant = recipe.get("lines", [single])
	if not authored is Array or authored.is_empty() or authored.size() > 16:
		return []
	var normalized := []
	for line: Variant in authored:
		if not line is Dictionary or not line.get("text") is String or line.text.strip_edges().is_empty() \
				or line.text.length() > 800 or not line.get("speaker", "") is String or str(line.get("speaker", "")).length() > 60:
			return []
		var result := {"text": line.text, "speaker": line.get("speaker", "")}
		if line.has("voice_clip"):
			var voice := _line_voice(line.voice_clip, assets)
			if voice.is_empty():
				return []
			result["voice"] = voice
		if line.has("after_presentation"):
			var after: Variant = _compile_cues(line.after_presentation, assets)
			if after == null:
				return []
			if not after.is_empty():
				result["after"] = after
		normalized.append(result)
	return normalized

static func _original_beat(beat: String) -> bool:
	var ordinal := beat.get_slice(":", 1)
	return beat.get_slice_count(":") == 2 and _component(beat.get_slice(":", 0)) \
		and ordinal.is_valid_int() and ordinal.to_int() >= 0 and ordinal.to_int() < 1000000 \
		and ordinal == "%04d" % ordinal.to_int()

static func _patches(campaign: Dictionary) -> Array:
	return [campaign.patch] if campaign.has("patch") else campaign.get("patches", [])

## The given loader reads only stock graphs. Copy before replacing any edge.
static func branch_scene(name: String, stock: Callable) -> Dictionary:
	var key := _key(name)
	var campaign: Dictionary = _campaigns.get(key, {})
	var patches := _patches(campaign)
	if patches.is_empty():
		return {"ok": false, "error": "Branch is unavailable."}
	var chapter := name.get_file()
	if not _component(chapter):
		return {"ok": false, "error": "Invalid original chapter."}
	var original: Dictionary = stock.call(chapter)
	if not original.get("ok", false):
		return original
	var result := original.duplicate(true)
	result.name = name
	for node: Dictionary in result.nodes:
		if node.type == "transfer":
			node.scene = key + "/" + str(node.scene)
	for patch: Dictionary in patches:
		if patch.chapter == chapter and not _inject_branch(result, patch, campaign.has("patch")):
			return {"ok": false, "error": "This branch's original anchor is unavailable in the selected language."}
	return result

static func _append_choice_option(scene: Dictionary, choice: Dictionary, patch: Dictionary, offset: int) -> bool:
	if choice.options.size() >= 8 or patch.resume_option >= choice.options.size():
		return false
	var continuation: int = choice.options[patch.resume_option].next
	choice.options.append({"text": patch.option, "next": scene.nodes.size()})
	_append_variant_body(scene, patch, offset, continuation, patch.get("lines", []))
	return true

static func _append_variant_body(scene: Dictionary, patch: Dictionary, offset: int,
		continuation: int, lines: Array) -> void:
	if patch.has("nodes"):
		_append_insert_nodes(scene, patch.nodes, offset, continuation)
		return
	var first: int = scene.nodes.size()
	for index in lines.size():
		var added: Dictionary = lines[index]
		scene.nodes.append({
			"id": "%s:%d" % [scene.name, offset + 1 + index], "type": "line", "blocked": [], "cues": [],
			"after": added.get("after", []),
			"text": added.text, "speaker": added.speaker, "character": -1, "voice": added.get("voice", ""),
			"next": continuation if index == lines.size() - 1 else first + 1 + index,
			"stops": [], "glyph_scale": Vector2.ONE, "ruby": [], "text_speed": -1, "auto_advance": false, "voice_marks": []
		})


static func _inject_branch(scene: Dictionary, patch: Dictionary, legacy: bool) -> bool:
	for node: Dictionary in scene.nodes.duplicate():
		if node.id != patch.beat:
			continue
		var offset: int = 1000000 if legacy else 1000000 + 2048 * patch.beat.get_slice(":", 1).to_int()
		if patch.has("option"):
			return node.type == "choice" and _append_choice_option(scene, node, patch, offset)
		if node.type != "line":
			return false
		var continuation: int = node.next
		var has_condition := patch.has("when")
		var first: int = scene.nodes.size()
		var choice := first + int(has_condition)
		node.next = first
		if has_condition:
			scene.nodes.append({"id": "%s:%d" % [scene.name, offset + 2047], "type": "branch", "blocked": [], "cues": [],
				"choice_id": patch.when.choice, "option": patch.when.option, "yes": choice, "no": continuation})
		scene.nodes.append({
			"id": "%s:%d" % [scene.name, offset], "type": "choice", "blocked": [], "cues": [],
			"options": [{"text": patch.enter, "next": choice + 1}, {"text": patch.continue, "next": continuation}]
		})
		var lines: Array = [{"text": patch.text, "speaker": ""}] if legacy else patch.get("lines", [])
		_append_variant_body(scene, patch, offset, continuation, lines)
		return true
	return false

## Inline an authored graph so it uses the native runner, choice history
## and save replay. Rebase only graph edges; no stock chapter is copied by
## the author and the explicit return rejoins the unmodified successor.
static func _append_insert_nodes(scene: Dictionary, authored: Array, offset: int, continuation: int) -> void:
	var base: int = scene.nodes.size()
	var identifiers := {}
	for original: Dictionary in authored:
		identifiers[original.id] = "%s:%d" % [scene.name, offset + 1 + original.id.get_slice(":", 1).to_int()]
	for source: Dictionary in authored:
		var node := source.duplicate(true)
		node.id = identifiers[source.id]
		match node.type:
			"line", "set_state":
				node.next += base
			"if_state":
				node.yes += base
				node.no += base
			"choice":
				for option: Dictionary in node.options:
					option.next += base
			"branch":
				node.choice_id = identifiers[node.choice_id]
				node.yes += base
				node.no += base
			"return":
				node.type = "pass"
				node["next"] = continuation
		scene.nodes.append(node)

static func verify_variant(name: String, stock: Callable) -> Dictionary:
	var key := _key(name)
	var stock_chapters := {}
	for patch: Dictionary in _patches(_campaigns[key]):
		var fields := [{"beat": patch.beat, "type": "line"}]
		if patch.has("option"):
			fields = [{"beat": patch.beat, "type": "choice", "option": patch.resume_option, "appending": true}]
		if patch.has("when"):
			fields.append({"beat": patch.when.choice, "type": "choice", "option": patch.when.option})
		for field: Dictionary in fields:
			var chapter: String = field.beat.get_slice(":", 0)
			if not stock_chapters.has(chapter):
				var script: Dictionary = stock.call(chapter)
				if not script.get("ok", false):
					return script
				stock_chapters[chapter] = script
			var found := false
			for node: Dictionary in stock_chapters[chapter].nodes:
				if node.id == field.beat and node.type == field.type \
						and (not field.has("option") or field.option < node.options.size()) \
						and (not field.get("appending", false) or node.options.size() < 8):
					found = true
					break
			if not found:
				return {"ok": false, "error": "This mod variant has an unavailable original anchor or choice: " + field.beat}
	return {"ok": true}

static func is_branch(name: String) -> bool:
	return not _patches(_campaigns.get(_key(name), {})).is_empty()

static func _component(token: String) -> bool:
	return token.length() <= 64 and token == token.to_lower() and token.is_valid_ascii_identifier()

static func _compile(source: Variant, key: String, chapter: String, chapters: Dictionary, source_assets: Dictionary, inline := false) -> Array:
	if not source is Array or source.is_empty() or source.size() > 4096:
		return []
	var seen := {}
	var nodes := []
	for raw: Variant in source:
		if not raw is Dictionary or not raw.get("id") is int or raw.id < 0 or raw.id > (1023 if inline else 999999) or seen.has(raw.id):
			return []
		seen[raw.id] = true
		var cues: Variant = _compile_cues(raw.get("presentation", []), source_assets)
		if cues == null or (raw.has("after_presentation") and raw.get("type") != "line"):
			return []
		var node := {"id": "%s/%s:%04d" % [key, chapter, raw.id], "blocked": [], "cues": cues}
		match raw.get("type", ""):
			"set_state", "if_state":
				if not raw.get("key") is String or not _component(raw.key) or not _state_scalar(raw.get("value")):
					return []
				node.merge({"type":raw.type, "key":raw.key, "value":raw.value})
				if raw.type == "set_state":
					if not _edge(raw.get("next"), source.size()):
						return []
					node["next"] = raw.next
				else:
					if not _edge(raw.get("yes"), source.size()) or not _edge(raw.get("no"), source.size()):
						return []
					node.merge({"yes":raw.yes, "no":raw.no})
			"line":
				if not raw.get("text") is String or not raw.get("speaker", "") is String or not _edge(raw.get("next"), source.size()):
					return []
				var after: Variant = _compile_cues(raw.get("after_presentation", []), source_assets)
				if after == null:
					return []
				var voice := _line_voice(raw.voice_clip, source_assets) if raw.has("voice_clip") else ""
				if voice.is_empty() and raw.has("voice_clip"):
					return []
				node.merge({"type": "line", "text": raw.text, "speaker": raw.get("speaker", ""),
					"character": -1, "voice": voice, "after": after, "next": raw.next,
					"stops": [], "glyph_scale": Vector2.ONE, "ruby": [], "text_speed": -1,
					"auto_advance": false, "voice_marks": []})
			"choice":
				var options: Variant = raw.get("options")
				if not options is Array or options.size() < 2 or options.size() > 8:
					return []
				var choices := []
				for option in options:
					if not option is Dictionary or not option.get("text") is String or not _edge(option.get("next"), source.size()):
						return []
					choices.append({"text": option.text,"next": option.next})
				node.merge({"type": "choice", "options": choices})
			"branch":
				var condition := _compile_condition(raw, key, chapter, chapters, source.size())
				if condition.is_empty():
					return []
				node.merge(condition)
			"return":
				if not inline:
					return []
				node["type"] = "return"
			"transfer":
				if inline or not raw.get("chapter") is String or not chapters.has(raw.chapter):
					return []
				node.merge({"type": "transfer", "scene": key + "/" + raw.chapter})
			"title":
				node["type"] = "title"
			_:
				return []
		nodes.append(node)
	return nodes

static func _state_scalar(value: Variant) -> bool:
	return value is bool or value is int or (value is String and value.length() <= 256)


static func _compile_condition(raw: Dictionary, key: String, chapter: String, chapters: Dictionary, count: int) -> Dictionary:
	var choice: Variant = raw.get("choice")
	var option: Variant = raw.get("option")
	if not option is int or option < 0 or not _edge(raw.get("yes"), count) or not _edge(raw.get("no"), count):
		return {}
	var chapter_name := chapter
	var ordinal := -1
	if choice is int:
		ordinal = choice
	elif choice is String and choice.get_slice_count(":") == 2 and choice.get_slice(":", 1).is_valid_int():
		chapter_name = choice.get_slice(":", 0)
		ordinal = choice.get_slice(":", 1).to_int()
	var target: Variant = chapters.get(chapter_name)
	if ordinal < 0 or ordinal > 999999 or not target is Array:
		return {}
	for possible in target:
		if possible is Dictionary and possible.get("type") == "choice" and possible.get("id") == ordinal \
				and possible.get("options") is Array and option < possible.options.size():
			return {"type": "branch", "choice_id": "%s/%s:%04d" % [key, chapter_name, ordinal],
				"option": option, "yes": raw.yes, "no": raw.no}
	return {}

## Turn public presentation events into native stage cues. Do not expose
## native opcodes or arbitrary engine dictionaries as a saved contract.
static func _compile_cues(events: Variant, assets: Dictionary) -> Variant:
	if not events is Array or events.size() > 32:
		return null
	var cues := []
	for event in events:
		if not event is Dictionary:
			return null
		var frames: Variant = event.get("frames", 0)
		var wait: Variant = event.get("wait", false)
		var frame_limit := 36000 if event.get("type") == "native_movie" else 600
		if not frames is int or frames < 0 or frames > frame_limit or not wait is bool:
			return null
		match event.get("type", ""):
			"flash", "fade":
				var opacity: Variant = event.get("percent")
				if not opacity is int or opacity < 0 or opacity > 100:
					return null
				cues.append({"c": event.type, "to": opacity, "frames": frames, "wait": wait})
			"zoom":
				var zoom: Variant = event.get("percent")
				if not zoom is int or zoom < 25 or zoom > 400:
					return null
				cues.append({"c": "screen_zoom", "zoom": zoom, "frames": frames, "wait": wait})
			"background", "illustration":
				var id: Variant = event.get("asset")
				if not id is String:
					return null
				if not assets.has("visuals"):
					assets["visuals"] = VisualCatalog.discover(assets.root)
				if not assets.visuals.has(id):
					return null
				var row: int = assets.visuals[id]
				if event.type == "background":
					cues.append({"c": "background", "row": row, "x": 0, "y": 0, "zoom": 100, "gray": false})
				else:
					var layer: Variant = event.get("layer")
					var x: Variant = event.get("x", 0)
					var y: Variant = event.get("y", 0)
					if not _layer_id(layer) or not _coordinate(x) or not _coordinate(y):
						return null
					cues.append({"c": "layer", "id": layer, "row": row, "x": x, "y": y})
			"remove_illustration":
				var layer: Variant = event.get("layer")
				if not _layer_id(layer):
					return null
				cues.append({"c": "remove", "id": layer})
			"camera_pan":
				var x: Variant = event.get("x")
				var y: Variant = event.get("y")
				if not _coordinate(x) or not _coordinate(y):
					return null
				cues.append({"c": "pan", "x": x, "y": y, "frames": frames, "ease": 0, "wait": wait})
			"crossfade":
				cues.append({"c": "crossfade", "frames": frames, "wait": wait})
			"rule_crossfade":
				var asset: Variant = event.get("asset")
				var flip_x: Variant = event.get("flip_x", false)
				var flip_y: Variant = event.get("flip_y", false)
				var invert: Variant = event.get("invert", false)
				if not asset is String or not flip_x is bool or not flip_y is bool or not invert is bool:
					return null
				var mask := EffectsCatalog.rule_number(assets.root, asset)
				if mask == 0:
					return null
				cues.append({"c": "crossfade", "frames": frames, "wait": wait, "mask": mask,
					"flip_x": flip_x, "flip_y": flip_y, "invert": invert})
			"emotion", "animation":
				var asset: Variant = event.get("asset")
				var layer: Variant = event.get("layer")
				var x: Variant = event.get("x", 0)
				var y: Variant = event.get("y", 0)
				var screen: Variant = event.get("screen", false)
				if not asset is String or not _layer_id(layer) or not _coordinate(x) or not _coordinate(y) or not screen is bool:
					return null
				var cue := EffectsCatalog.animation(assets.root, asset, event.get("cell")) if event.type == "animation" \
					else EffectsCatalog.emotion(assets.root, asset)
				if cue.is_empty():
					return null
				cue.merge({"c": "icon", "id": layer, "x": x, "y": y, "screen": screen, "visible_on_create": true})
				cues.append(cue)
			"effect", "music":
				var id: Variant = event.get("asset")
				var volume: Variant = event.get("volume", 100)
				if assets.root.is_empty() or not id is String or not volume is int or volume < 0 or volume > 100:
					return null
				if event.type == "effect":
					if not id.begins_with("original:se/"):
						return null
					var leaf: String = id.trim_prefix("original:se/")
					if not Manifest.relative_path(leaf) or "/" in leaf or leaf.get_extension() not in ["ogg", "wav"] \
							or not FileAccess.file_exists(assets.root.path_join("se").path_join(leaf)):
						return null
					var name := leaf.get_basename()
					var sample := Samples.load_sample(assets.root, name)
					if sample == null:
						return null
					cues.append({"c": "sound", "name": name, "volume": volume,
						"frames": ceili(sample.get_length() * 60.0), "wait": wait})
				else:
					if not id.begins_with("original:bgm/"):
						return null
					var leaf: String = id.trim_prefix("original:bgm/")
					if not Manifest.relative_path(leaf) or "/" in leaf or not leaf.ends_with(".ogg") \
							or not FileAccess.file_exists(assets.root.path_join("bgm").path_join(leaf)):
						return null
					if not assets.has("bgm"):
						assets["bgm"] = Table.new().load_table(assets.root.path_join("config/bgm.dat"))
					var music: Dictionary = assets.bgm
					var track := -1
					if music.ok:
						for index in music.rows.size():
							if str(music.rows[index][0]).to_lower() == leaf.get_basename().to_lower():
								track = index
								break
					if track < 0:
						return null
					cues.append({"c": "music", "track": track, "volume": volume})
			"native_effect", "native_music":
				var is_music: bool = event.type == "native_music"
				var file := _authored_audio(event.get("clip"), assets, is_music)
				var volume: Variant = event.get("volume", 100)
				if file.is_empty() or not volume is int or volume < 0 or volume > 100:
					return null
				if is_music:
					cues.append({"c":"music", "track":-1, "music_asset":file, "volume":volume})
				else:
					var stream := ResourceLoader.load(file, "AudioStream") as AudioStream
					cues.append({"c":"sound", "name":file, "volume":volume,
						"frames":ceili(stream.get_length() * 60.0), "wait":wait})
			"stop_music":
				cues.append({"c": "music_stop", "frames": frames})
			"sprite", "remove_sprite", "move_sprite", "scale_sprite", "wait_sprite":
				if assets.root.is_empty():
					return null
				if not assets.has("stands"):
					assets["stands"] = StandCatalog.load_catalog(assets.root)
				var stand: Dictionary = assets.stands
				var place: Variant = event.get("place", -1 if event.type == "wait_sprite" else null)
				var all_places: bool = event.type == "wait_sprite" and place == -1
				if not stand.ok or not place is int or (not all_places and (place < 0 or place >= stand.places.size())):
					return null
				if event.type == "wait_sprite":
					var finish: Variant = event.get("finish", false)
					if not finish is bool:
						return null
					cues.append({"c": "stand_wait", "place": place, "finish": finish})
					continue
				if event.type in ["move_sprite", "scale_sprite"]:
					var moving: bool = event.type == "move_sprite"
					var x: Variant = event.get("x")
					var y: Variant = event.get("y")
					var queued: Variant = event.get("queued", false)
					if not queued is bool:
						return null
					if moving:
						if (x == null and y == null) or (x != null and not _coordinate(x)) or (y != null and not _coordinate(y)):
							return null
					elif not _sprite_scale(x) or not _sprite_scale(y):
						return null
					cues.append({"c": "stand_move" if moving else "stand_scale", "place": place, "x": x,
						"y": y, "frames": frames, "ease": 0, "queued": queued, "wait": wait})
					continue
				if event.type == "remove_sprite":
					cues.append({"c": "stand_erase", "place": place, "to": 0,
						"frames": frames, "ease": 0, "wait": wait})
					continue
				var id: Variant = event.get("asset")
				if not id is String or not id.begins_with("original:sprite/"):
					return null
				var index := StandCatalog.row_named(stand, id.trim_prefix("original:sprite/"))
				if index < 0:
					return null
				var row: Dictionary = stand.rows[index]
				if not FileAccess.file_exists(assets.root.path_join("stand").path_join(row.file)):
					return null
				cues.append({"c": "stand", "place": place, "row": index, "character": row.character,
					"file": row.file, "page": row.page, "from": 0, "frames": frames, "ease": 0, "wait": wait})
			"native_texture":
				var path: Variant = event.get("texture")
				var layer: Variant = event.get("layer")
				var x: Variant = event.get("x", 0)
				var y: Variant = event.get("y", 0)
				var behind: Variant = event.get("behind_sprites", false)
				var owner := str(assets.get("owner", ""))
				if not Manifest.valid_id(owner) or not path is String or not Manifest.relative_path(path) \
						or not _layer_id(layer) or not _coordinate(x) or not _coordinate(y) or not behind is bool:
					return null
				var imported: String = Manifest.CONTENT_ROOT + owner + "/" + path
				if not ResourceLoader.exists(imported, "Texture2D") or not ResourceLoader.load(imported, "Texture2D") is Texture2D:
					return null
				cues.append({"c": "object", "id": layer, "x": x, "y": y, "name": imported,
					"mask": false, "packed_texture": true, "behind_sprites": behind})
			"move_layer", "scale_layer", "rotate_layer", "fade_layer":
				var layer: Variant = event.get("layer")
				var queued: Variant = event.get("queued", false)
				if not _layer_id(layer) or not queued is bool:
					return null
				var change := {"id": layer, "frames": frames, "wait": wait, "queue": queued}
				match event.type:
					"move_layer", "scale_layer":
						var x: Variant = event.get("x")
						var y: Variant = event.get("y")
						var move: bool = event.type == "move_layer"
						if (move and (not _coordinate(x) or not _coordinate(y))) \
								or (not move and (not _sprite_scale(x) or not _sprite_scale(y))):
							return null
						change.merge({"c": "move" if move else "scale", "x": x, "y": y})
					"rotate_layer":
						var angle: Variant = event.get("degrees")
						if not angle is int or absi(angle) > 3600:
							return null
						change.merge({"c": "rotate", "angle": angle})
					"fade_layer":
						var alpha: Variant = event.get("percent")
						if not alpha is int or alpha < 0 or alpha > 100:
							return null
						change.merge({"c": "alpha", "to": alpha})
				cues.append(change)
			"original_movie":
				var id: Variant = event.get("asset")
				var layer: Variant = event.get("layer")
				var x: Variant = event.get("x", 0)
				var y: Variant = event.get("y", 0)
				var full: Variant = event.get("fullscreen", false)
				var volume: Variant = event.get("volume", 100)
				if not id is String or not _layer_id(layer) or not _coordinate(x) or not _coordinate(y) \
						or not full is bool or not volume is int or volume < 0 or volume > 100 or event.has("frames"):
					return null
				if not assets.has("movies"):
					assets.movies = EffectsCatalog.movies(assets.root)
				var info: Dictionary = assets.movies.get(id, {})
				if info.is_empty() or (full and info.kind != "video") or (not full and event.has("volume")):
					return null
				cues.append({"c": "movie", "id": layer, "name": id.trim_prefix("original:movie/"),
					"media": info.kind, "frames": ceili(info.ms * 0.06), "w": info.w, "h": info.h, "scale": info.scale,
					"x": x, "y": y, "full": full, "color": [0, 0, 0], "volume": volume, "wait": wait})
			"native_movie":
				var clip: Variant = event.get("clip")
				var poster: Variant = event.get("poster")
				var layer: Variant = event.get("layer")
				var x: Variant = event.get("x", 0)
				var y: Variant = event.get("y", 0)
				var width: Variant = event.get("width", 1920)
				var height: Variant = event.get("height", 1080)
				var volume: Variant = event.get("volume", 100)
				var owner := str(assets.get("owner", ""))
				if not Manifest.valid_id(owner) or not clip is String or not Manifest.relative_path(clip) \
						or clip.get_extension().to_lower() != "ogv" or not poster is String \
						or not Manifest.relative_path(poster) or not _layer_id(layer) or not _coordinate(x) \
						or not _coordinate(y) or not _movie_dimension(width) or not _movie_dimension(height) \
						or not volume is int or volume < 0 or volume > 100 or frames <= 0:
					return null
				var prefix := Manifest.CONTENT_ROOT + owner + "/"
				var clip_path: String = prefix + clip
				var poster_path: String = prefix + poster
				if not ResourceLoader.exists(clip_path, "VideoStreamTheora") \
						or not ResourceLoader.exists(poster_path, "Texture2D") \
						or not ResourceLoader.load(poster_path, "Texture2D") is Texture2D:
					return null
				cues.append({"c": "movie", "id": layer, "media": "theora", "name": clip_path, "poster": poster_path,
					"x": x, "y": y, "w": width, "h": height, "scale": 100, "frames": frames, "wait": wait, "volume": volume})

			"dialogue_window":
				var visible: Variant = event.get("visible")
				if not visible is bool:
					return null
				cues.append({"c": "window", "open": visible})
			_:
				return null
	return cues

static func _line_voice(clip: Variant, assets: Dictionary) -> String:
	if clip is String and clip.begins_with("original:"):
		return clip if not Samples.original_voice_path(assets.root, clip).is_empty() else ""
	return _authored_audio(clip, assets)


## Imported audio is named inside its owning PCK. Reject streams without a finite
## duration for one-shots; a looping BGM must carry the author's own loop settings.
static func _authored_audio(file: Variant, assets: Dictionary, looping := false) -> String:
	var owner := str(assets.get("owner", ""))
	if not Manifest.valid_id(owner) or not file is String or not Manifest.relative_path(file):
		return ""
	var path: String = Manifest.CONTENT_ROOT + owner + "/" + file
	if not ResourceLoader.exists(path, "AudioStream"):
		return ""
	var sample := ResourceLoader.load(path, "AudioStream") as AudioStream
	if not (sample is AudioStreamOggVorbis or sample is AudioStreamMP3 or sample is AudioStreamWAV):
		return ""
	if sample == null or sample.get_length() <= 0.0 or not is_finite(sample.get_length()):
		return ""
	var repeats: bool = sample.loop if sample is AudioStreamOggVorbis or sample is AudioStreamMP3 \
		else sample.loop_mode != AudioStreamWAV.LOOP_DISABLED if sample is AudioStreamWAV else false
	return path if repeats == looping else ""


static func _layer_id(id: Variant) -> bool:
	return id is int and id >= 0 and id <= 255

static func _coordinate(value: Variant) -> bool:
	return value is int and value >= -16384 and value <= 16384

static func _movie_dimension(value: Variant) -> bool:
	return value is int and value > 0 and value <= 4096

static func _sprite_scale(value: Variant) -> bool:
	return value is int and value >= 1 and value <= 400

static func _edge(index: Variant, count: int) -> bool:
	return index is int and index >= 0 and index < count

## Stable even while the author or an expansion is unavailable.
static func expanded_campaign_id(campaign: String) -> String:
	if campaign.is_empty() or campaign == COMPOSITION_ID:
		return COMPOSITION_ID
	return "aquarium.composition/c_" + campaign.sha256_text()


static func is_composition(name: String) -> bool:
	return _composition_key(_key(name))


static func _composition_key(id: String) -> bool:
	return id == COMPOSITION_ID or (id.begins_with("aquarium.composition/c_")
		and _valid_revision(id.trim_prefix("aquarium.composition/c_")))


static func independent_campaign(id: String) -> Dictionary:
	var source: Dictionary = _campaigns.get(id, {})
	if not source.has("chapters"):
		return {}
	var chapters: Array = source.chapters.keys()
	chapters.sort()
	return {"id": id, "entry": source.entry, "title": source.title,
		"owner": source.owner, "revision": source.save_revision, "chapters": PackedStringArray(chapters)}


static func independent_anchors(id: String, chapter: String) -> PackedStringArray:
	var result := PackedStringArray()
	var data: Dictionary = _campaigns.get(id, {}).get("chapters", {}).get(chapter, {})
	for node: Dictionary in data.get("nodes", []):
		if node.has("id"):
			result.append(node.id)
	return result


static func clear_composition() -> void:
	_compositions = {}


static func clear_composition_scope(source_campaign: String) -> void:
	_compositions.erase(expanded_campaign_id(source_campaign))


## Compile authored content on the main thread before publishing the immutable
## composition. Backlog, save-card workers and lookahead never call mod code.
static func compile_composition(operations: Array, revision: String, stock: Callable, game_root: String,
		source_campaign := "") -> Dictionary:
	var key := expanded_campaign_id(source_campaign)
	if operations.is_empty():
		return {"ok": true, "spec": {}}
	var source := independent_campaign(source_campaign)
	if not source_campaign.is_empty() and source.is_empty():
		return {"ok": false, "error": "The independent source campaign is unavailable: " + source_campaign}
	if source.is_empty() and not stock.is_valid():
		return {"ok": false, "error": "No installed story is available to check the composition."}
	var reader := stock
	if not source.is_empty():
		reader = func(language: String, chapter: String): return scene(source_campaign + "/" + chapter, language)
	var roots: Array = ["aqu_01_01", "append"] if source.is_empty() else [str(source.entry).get_file()]
	var chapters := {}
	var bodies := {}
	var transfers := {}
	for operation: Dictionary in operations:
		chapters.get_or_add(operation.chapter, []).append(operation)
		if not operation.has("nodes"):
			continue
		var inline: bool = operation.kind != "replace_scene"
		var scope := {operation.chapter: operation.nodes}
		if not inline:
			for node: Variant in operation.nodes:
				if node is Dictionary and node.get("type") == "transfer" and node.get("chapter") is String \
						and _component(node.chapter):
					scope[node.chapter] = []
					transfers[node.chapter] = true
		var compiled := _compile(operation.nodes, key, operation.chapter, scope,
			{"root": game_root, "owner": operation.owner}, inline)
		if compiled.is_empty():
			return {"ok": false, "error": "Invalid authored story body: " + operation.id}
		bodies[_body_key(operation.owner, operation.chapter, operation.nodes, inline)] = compiled
	var next := {"revision": revision, "chapters": chapters, "bodies": bodies, "id": key,
		"base": source_campaign, "title": "Modded story" if source.is_empty() else source.title,
		"base_chapters": source.get("chapters", PackedStringArray())}
	var effective := {}
	for language in ["jp", "en"]:
		var outgoing := {}
		var silent := {}
		var silent_additions := {}
		var changes_routes := false
		for chapter: String in chapters:
			var original: Dictionary = reader.call(language, chapter)
			var graph := _apply_to_graph(next, language, chapter, original)
			if not graph.ok:
				return {"ok": false, "error": "%s (%s): %s" % [chapter, language, graph.get("error", "Invalid composition.")]}
			outgoing[chapter] = _outgoing_chapters(graph)
			silent[chapter] = _outgoing_chapters(graph, true)
			var stock_silent := _outgoing_chapters(original, true)
			silent_additions[chapter] = silent[chapter].filter(func(target: String): return not target in stock_silent)
			changes_routes = changes_routes or outgoing[chapter] != _outgoing_chapters(original)
			effective[language + "/" + chapter] = _composition_graph_structure(graph)
		for chapter: String in silent_additions:
			if _silent_cycle(chapter, silent_additions[chapter], silent, language, reader):
				return {"ok": false, "error": "Story transfers can loop without reaching a line or choice: %s (%s)" % [chapter, language]}
		if changes_routes or not source.is_empty():
			var unreachable := _inaccessible_chapter(chapters.keys(), outgoing, language, reader, roots)
			if not unreachable.is_empty():
				return {"ok": false, "error": "The composition makes a modified chapter unreachable: %s (%s)" % [unreachable, language]}
		for chapter: String in transfers:
			var target: Dictionary = reader.call(language, chapter)
			if not target.get("ok", false):
				return {"ok": false, "error": "Missing composition transfer destination: " + chapter}
	# Distinct edit orders can leave identical edges using different array
	# positions. Only the effective beats/edges, not storage position, count.
	next.revision = Composition.digest([revision, effective] if source.is_empty() else [source.revision, revision, effective])
	return {"ok": true, "spec": next}


static func publish_composition_scope(source_campaign: String, spec: Dictionary) -> void:
	if spec.is_empty():
		clear_composition_scope(source_campaign)
	else:
		_compositions[expanded_campaign_id(source_campaign)] = spec


## A noninteractive host can register a preflighted composition directly.
static func install_composition(operations: Array, revision: String, stock: Callable, game_root: String,
		source_campaign := "") -> String:
	var built := compile_composition(operations, revision, stock, game_root, source_campaign)
	if built.ok:
		publish_composition_scope(source_campaign, built.spec)
	return str(built.get("error", ""))


static func _body_key(owner: String, chapter: String, nodes: Array, inline: bool) -> String:
	return var_to_str([owner, chapter, nodes, inline]).sha256_text()


## The stock reader localizes the unmodified text before composition. Resolve
## authored labels separately, without feeding composition IDs into stock lookup.
static func composed_scene(language: String, name: String, stock: Callable) -> Dictionary:
	var spec: Dictionary = _compositions.get(_key(name), {})
	if spec.is_empty():
		return {"ok": false, "error": "The required story composition is unavailable."}
	var result := _composed_graph(spec, language, name.get_file(), stock)
	if not result.ok or locales == null or not locales.supports("story", language):
		return result
	for node: Dictionary in result.nodes:
		var reference := str(node.get("id", ""))
		var authored: bool = "/" in reference and (str(spec.base).is_empty() or not reference.begins_with(spec.base + "/"))
		var chapter := reference.get_slice(":", 0)
		var ordinal := reference.get_slice(":", 1)
		if node.type == "line" and authored:
			node.text = locales.resolve_story(language, chapter, ordinal, node.text)
			node.speaker = locales.resolve_speaker(language, chapter, ordinal, node.get("speaker", ""))
		elif node.type == "choice":
			for i in node.options.size():
				var label := str(node.options[i].get("mod_label", ""))
				if not label.is_empty():
					node.options[i].text = locales.resolve_story(language, label.get_slice(":", 0),
						label.get_slice(":", 1), node.options[i].text)
				elif authored:
					node.options[i].text = locales.resolve_story(language, chapter, "%s.%d" % [ordinal, i + 1], node.options[i].text)
	return result


static func _composition_graph_structure(graph: Dictionary) -> Dictionary:
	var nodes: Array = graph.nodes
	var normalized := {}
	for index in nodes.size():
		var node := _node_structure(nodes[index])
		_without_audit_provenance(node)
		if node.type == "line":
			for text_layout in ["stops", "ruby", "voice_marks", "glyph_scale", "text_index", "speaker_index", "add_indices"]:
				node.erase(text_layout)
		for key in ["next", "yes", "no"]:
			if node.get(key) is int and _edge(node[key], nodes.size()):
				node[key] = _graph_beat_id(nodes, node[key])
		if node.type == "choice":
			for option: Dictionary in node.options:
				if _edge(option.get("next"), nodes.size()):
					option.next = _graph_beat_id(nodes, option.next)
		normalized[_graph_beat_id(nodes, index)] = node
	return {"entry": _graph_beat_id(nodes, graph.entry), "nodes": normalized}


## Optional audit annotations do not change anything the runner executes.
static func _without_audit_provenance(value: Variant) -> void:
	if value is Dictionary:
		value.erase("audit_origin")
		for child: Variant in value.values():
			_without_audit_provenance(child)
	elif value is Array:
		for child: Variant in value:
			_without_audit_provenance(child)


## The importer names lines and choices, but may leave transfer, title,
## gap and pass nodes unnamed. Stock positions are stable within an
## imported scene; these private aliases are not authorable anchors.
static func _graph_beat_id(nodes: Array, index: int) -> String:
	var id := str(nodes[index].get("id", ""))
	return id if not id.is_empty() else "#stock:%d" % index


static func _composed_graph(spec: Dictionary, language: String, chapter: String, stock: Callable) -> Dictionary:
	var graph: Dictionary = stock.call(language, chapter) if str(spec.base).is_empty() else scene(spec.base + "/" + chapter, language)
	return _apply_to_graph(spec, language, chapter, graph)


static func _apply_to_graph(spec: Dictionary, language: String, chapter: String, graph: Dictionary) -> Dictionary:
	var operations: Array = spec.chapters.get(chapter, [])
	var base: String = spec.base
	if language == "en" or not base.is_empty():
		operations = operations.duplicate(true)
		for operation: Dictionary in operations:
			for field in ["anchor", "target", "yes", "no", "choice"]:
				if operation.get(field) is String:
					operation[field] = _composition_beat(operation[field], chapter, base, language)
			for option: Variant in operation.get("options", []):
				if option is Dictionary and option.get("target") is String:
					option.target = _composition_beat(option.target, chapter, base, language)
	return GraphPatch.apply_scene(graph, operations, spec.id,
		func(owner: String, part: String, nodes: Array, inline: bool) -> Array:
			return spec.bodies.get(_body_key(owner, part, nodes, inline), []))


static func _composition_beat(beat: String, chapter: String, base: String, language: String) -> String:
	if not base.is_empty():
		return base + "/" + beat if beat.begins_with(chapter + ":") else beat
	return Progress.localized_beat(beat, "jp", "en") if language == "en" else beat


## Explore native transfers only when an edit changes the list of outgoing
## chapters. This catches an inaccessible edited chapter without running
## the full story or evaluating user-authored code or flags.
static func _inaccessible_chapter(affected: Array, outgoing: Dictionary, language: String, stock: Callable, roots: Array) -> String:
	var waiting: Array = roots.duplicate()
	var seen := {}
	while not waiting.is_empty() and seen.size() < 128:
		var chapter: String = waiting.pop_back()
		if seen.has(chapter):
			continue
		seen[chapter] = true
		if not outgoing.has(chapter):
			outgoing[chapter] = _outgoing_chapters(stock.call(language, chapter))
		for next: String in outgoing[chapter]:
			waiting.append(next)
	affected.sort()
	for chapter: String in affected:
		if not seen.has(chapter):
			return chapter
	return ""


static func _silent_cycle(start: String, first: Array, cached: Dictionary, language: String, stock: Callable) -> bool:
	var waiting := first.duplicate()
	var seen := {}
	while not waiting.is_empty():
		var chapter: String = waiting.pop_back()
		if chapter == start:
			return true
		if seen.has(chapter):
			continue
		seen[chapter] = true
		if seen.size() > 128:
			return true # An unbounded silent path is not safe to publish.
		if not cached.has(chapter):
			cached[chapter] = _outgoing_chapters(stock.call(language, chapter), true)
		waiting.append_array(cached[chapter])
	return false


static func _outgoing_chapters(graph: Dictionary, silent_only := false) -> Array[String]:
	var transfers: Array[String] = []
	if not graph.get("ok", false):
		return transfers
	var seen := {}
	var nodes: Array = graph.nodes
	var waiting: Array[int] = [graph.entry]
	while not waiting.is_empty():
		var index: int = waiting.pop_back()
		if not _edge(index, nodes.size()) or seen.has(index):
			continue
		seen[index] = true
		var node: Dictionary = nodes[index]
		match node.type:
			"transfer":
				var chapter: String = node.scene.get_file()
				if not transfers.has(chapter):
					transfers.append(chapter)
			"choice":
				if not silent_only:
					for option: Dictionary in node.options:
						waiting.append(option.next)
			"branch", "if_state":
				waiting.append(node.yes)
				waiting.append(node.no)
			"line":
				if not silent_only:
					waiting.append(node.next)
			"pass", "set_state":
				waiting.append(node.next)
	transfers.sort()
	return transfers


static func is_custom(scene: String) -> bool:
	return "/" in scene

static func _key(scene: String) -> String:
	var parts := scene.split("/")
	return parts[0] + "/" + parts[1] if parts.size() == 3 else ""

static func scene(name: String, language := "en") -> Dictionary:
	var data: Dictionary = _campaigns.get(_key(name), {})
	var source: Dictionary = data.get("chapters", {}).get(name.get_file(), {"ok": false, "error": "Campaign is unavailable."})
	if not source.ok or locales == null or not locales.supports("story", language):
		return source
	var translated := source.duplicate(true)
	for node: Dictionary in translated.nodes:
		var beat: String = node.id.get_slice(":", 1)
		if node.type == "line":
			node.text = locales.resolve_story(language, name, beat, node.text)
			node.speaker = locales.resolve_speaker(language, name, beat, node.get("speaker", ""))
		elif node.type == "choice":
			for option: int in node.options.size():
				node.options[option].text = locales.resolve_story(language, name, "%s.%d" % [beat, option + 1], node.options[option].text)
	return translated

static func entries(owner: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for campaign: Dictionary in _campaigns.values():
		if campaign.owner == owner:
			result.append({"id": campaign.id, "title": campaign.title, "entry": campaign.entry})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	return result

static func title_for_scene(scene: String) -> String:
	var known := requirement(scene)
	return "" if known.is_empty() else (str(_compositions[known.id].title) if _composition_key(known.id) else str(_campaigns[known.id].title))

static func requirement(name: String) -> Dictionary:
	var key := _key(name)
	if _composition_key(key):
		var spec: Dictionary = _compositions.get(key, {})
		var chapter := name.get_file()
		if spec.is_empty() or not _component(chapter) or (not str(spec.base).is_empty() and not chapter in spec.base_chapters):
			return {}
		return {"id": key, "revision": spec.revision}
	var data: Dictionary = _campaigns.get(key, {})
	if data.is_empty() or not _component(name.get_file()) \
			or (_patches(data).is_empty() and not data.chapters.has(name.get_file())):
		return {}
	return {"id": key, "revision": data.revision}


## Public prose can change without invalidating deterministic replay. Retain
## every other compiled field by default, including cues, order and option edges.
static func _node_structure(node: Dictionary) -> Dictionary:
	var structural := node.duplicate(true)
	if structural.type == "line":
		structural.erase("text")
		structural.erase("speaker")
	elif structural.type == "choice":
		for option: Dictionary in structural.options:
			option.erase("text")
	return structural

static func _chapter_structure(compiled: Dictionary) -> Dictionary:
	var result := {}
	for chapter: String in compiled:
		var graph: Dictionary = compiled[chapter]
		result[chapter] = {"entry": graph.entry, "nodes": graph.nodes.map(_node_structure)}
	return result

static func _patch_structure(recipe: Dictionary) -> Dictionary:
	var structural := recipe.duplicate(true)
	structural.erase("text")
	structural.erase("enter")
	structural.erase("continue")
	structural.erase("option")
	if structural.has("lines"):
		# The number of lines determines the graph and stable IDs, unlike prose.
		var trailing: Array = structural.lines.map(func(line: Dictionary): return line.get("after", []))
		structural["line_count"] = structural.lines.size()
		var voices: Array = structural.lines.map(func(line: Dictionary): return line.get("voice", ""))
		if voices.any(func(voice: String): return not voice.is_empty()):
			structural["voices"] = voices
		if trailing.any(func(cues: Array): return not cues.is_empty()):
			structural["trailing"] = trailing
		structural.erase("lines")
	if structural.has("nodes"):
		structural.nodes = structural.nodes.map(_node_structure)
	return structural

static func _save_revision(kind: String, graph: Variant) -> String:
	return var_to_str([SAVE_FORMAT, kind, graph]).sha256_text()

static func save_requirement(name: String) -> Dictionary:
	var content := requirement(name)
	if content.is_empty():
		return {}
	return {"id": content.id, "format": SAVE_FORMAT, "revision": content.revision \
		if _composition_key(content.id) else _campaigns[content.id].save_revision}


static func _valid_revision(value: Variant) -> bool:
	if not value is String or value.length() != 64:
		return false
	for digit in value:
		if digit not in "0123456789abcdef":
			return false
	return true


## The same executable graph must exist before replay, including chapters
## needed to reconstruct backlog. Vanilla snapshots need no metadata.
static func restore_error(saved: Dictionary) -> String:
	var current := str(saved.get("scene", ""))
	if not is_custom(current):
		if saved.has("campaign"):
			return "The save has invalid campaign metadata."
		return ""
	var id := _key(current)
	var metadata: Variant = saved.get("campaign")
	if id.is_empty() or not metadata is Dictionary or metadata.get("id") != id \
			or not _valid_revision(metadata.get("revision")) or (metadata.has("format") \
			and (not metadata.format is int or metadata.format != SAVE_FORMAT or metadata.size() != 3)) \
			or (not metadata.has("format") and metadata.size() != 2):
		return "The save has invalid campaign metadata."
	var expected := save_requirement(current) if metadata.has("format") else requirement(current)
	if expected.is_empty():
		if _compositions.has(id):
			return "A required campaign chapter is unavailable."
		return "Restore the required story composition before loading this save." if _composition_key(id) \
			else "Enable the mod that supplies this campaign and restart the game."
	if metadata != expected:
		return "This save requires a different story composition." if _composition_key(id) \
			else "This save requires a different revision of the mod campaign."
	var history: Variant = saved.get("history")
	if not history is Array:
		return "The save has invalid campaign history."
	for past in history:
		if not past is Dictionary or requirement(str(past.get("scene", ""))).get("id") != id:
			return "A required campaign chapter is unavailable."
	return ""
