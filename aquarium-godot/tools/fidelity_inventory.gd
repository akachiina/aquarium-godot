extends SceneTree
## Read-only audit from original PAC indexes and pre-cue script execution.
## --path aquarium-godot --script res://tools/fidelity_inventory.gd -- PAC_DIR GAME_DIR OUTPUT

const Pac := preload("res://installation/pac_reader.gd")
const Install := preload("res://installation/game_installer.gd")
const Importer := preload("res://installation/story_importer.gd")
const Evaluator := preload("res://installation/story_evaluator.gd")
const Reader := preload("res://story/nexas_script_reader.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const Commands := preload("res://installation/story_commands.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3:
		printerr("Usage: fidelity_inventory.gd -- PAC_DIR GAME_DIR OUTPUT.json")
		quit(2)
		return
	var data := {"schema": 1, "packs": {}, "scripts": {}, "errors": []}
	_packs(args[0], args[1], data)
	_scripts(args[1], data)
	var out := FileAccess.open(args[2], FileAccess.WRITE)
	if out == null:
		printerr("Could not open report output.")
		quit(2)
		return
	out.store_string(JSON.stringify(data, "\t", true) + "\n")
	out.close()
	print("Inventory: %d PACs, %d scripts, %d errors" % [data.packs.size(), data.scripts.size(), data.errors.size()])
	quit(0 if data.errors.is_empty() else 1)


func _packs(source: String, installed: String, data: Dictionary) -> void:
	for pack: String in Install.PACKS:
		var path := Install.source_file(source, pack + ".pac")
		var file := FileAccess.open(path, FileAccess.READ) if not path.is_empty() else null
		var index := Pac.read_index(file) if file != null else []
		if index.is_empty():
			data.errors.append("Missing or invalid PAC index: " + pack)
			continue
		var items := {}
		for entry: Dictionary in index:
			var key := str(entry.name).to_lower()
			var extracted := installed.path_join(pack.to_lower()).path_join(key)
			var local := FileAccess.open(extracted, FileAccess.READ) if FileAccess.file_exists(extracted) else null
			var status := "not_checked"
			if not installed.is_empty():
				status = "size_match" if local != null and local.get_length() == int(entry.unpacked_size) else "missing_or_wrong_size"
			items[key] = {"bytes": entry.unpacked_size, "extraction": status}
		data.packs[pack.to_lower()] = items


func _scripts(installed: String, data: Dictionary) -> void:
	var scenes := Importer.scenes(installed)
	if scenes.is_empty():
		data.errors.append("No extracted story scripts found.")
		return
	var context := Importer.context_for(installed)
	var by_name := {}
	for pack: String in data.packs:
		for file: String in data.packs[pack]:
			if not by_name.has(file):
				by_name[file] = []
			by_name[file].append(pack + "/" + file)
	var voice_tag := RegEx.create_from_string("@v([0-9]+)([A-Za-z]?)")
	for scene: String in scenes:
		for language: String in ["jp", "en"]:
			var path := Localized.script(installed, language, scene)
			var key := "%s/%s" % [language, scene]
			if not FileAccess.file_exists(path):
				data.errors.append("Missing script: " + key)
				continue
			var parsed := Reader.new().parse(FileAccess.get_file_as_bytes(path))
			if not parsed.get("ok", false):
				data.errors.append("Invalid script: " + key)
				continue
			var source := Evaluator.run(parsed, context.fork())
			if not source.ok:
				data.errors.append("Evaluation failed: " + key)
				continue
			var calls := {}
			var source_refs := {}
			for block: Dictionary in source.blocks:
				for call: Dictionary in block.calls:
					var native: int = call.native
					var id := "0x%03X" % native if native >= 0 else str(native)
					if not calls.has(id):
						calls[id] = {"count": 0, "label": Commands.label(native),
							"declared_no_effect": Commands.NO_EFFECT.has(native),
							"declared_gap": Commands.GAPS.has(native)}
					calls[id].count += 1
					for arg: Variant in call.args:
						if arg is String:
							var name := str(arg).to_lower().get_file()
							for asset: String in by_name.get(name, []):
								source_refs[asset] = int(source_refs.get(asset, 0)) + 1
					if native == Commands.MESSAGE and call.args.size() == 4 and call.args[3] is String:
						for tag: RegExMatch in voice_tag.search_all(call.args[3]):
							var stem := tag.get_string(1)
							var variant := stem + tag.get_string(2).to_lower() + ".ogg"
							var asset := "voice/" + (variant if data.packs.get("voice", {}).has(variant) else stem + ".ogg")
							source_refs[asset] = int(source_refs.get(asset, 0)) + 1
			var imported := Importer.scene_graph(parsed, scene, context.fork(), installed.path_join("voice"))
			var cues := {}
			var cue_refs := {}
			var gaps := {}
			var blocked := {}
			if imported.ok:
				for node: Dictionary in imported.nodes:
					var voice := str(node.get("voice", ""))
					if not voice.is_empty():
						var asset := "voice/" + voice.to_lower() + ".ogg"
						cue_refs[asset] = int(cue_refs.get(asset, 0)) + 1
					for cue: Dictionary in node.get("cues", []) + node.get("after", []):
						for asset: String in by_name.get(str(cue.get("name", "")).to_lower().get_file(), []):
							cue_refs[asset] = int(cue_refs.get(asset, 0)) + 1
						cues[cue.c] = int(cues.get(cue.c, 0)) + 1
					for gap: String in node.get("gaps", []):
						gaps[gap] = int(gaps.get(gap, 0)) + 1
					for reason: String in node.get("blocked", []):
						blocked[reason] = int(blocked.get(reason, 0)) + 1
			else:
				data.errors.append("Import failed: " + key + ": " + str(imported.error))
			data.scripts[key] = {"file": path.get_file(), "sha256": FileAccess.get_sha256(path),
				"native_calls": calls, "imported_cues": cues, "exact_source_refs": source_refs,
				"exact_cue_refs": cue_refs, "gaps": gaps, "blocked": blocked}
