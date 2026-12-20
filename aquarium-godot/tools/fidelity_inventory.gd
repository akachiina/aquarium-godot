extends SceneTree
## Read-only audit from original PAC indexes and pre-cue script execution.
## --path aquarium-godot --script res://tools/fidelity_inventory.gd -- PAC_DIR GAME_DIR OUTPUT

const Pac := preload("res://installation/pac_reader.gd")
const Install := preload("res://installation/game_installer.gd")
const Importer := preload("res://installation/story_importer.gd")
const Evaluator := preload("res://installation/story_evaluator.gd")
const Reader := preload("res://story/nexas_script_reader.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const Table := preload("res://config/button_table.gd")
const Spm := preload("res://presentation/spm_reader.gd")
var _stream: FileAccess
var _counts := {}
var _stand_rows := {}
var _stand_names := {}
var _visual_rows := {}
var _music_rows := {}
var _face_mark := RegEx.create_from_string("@t([0-9]{4})|@h([A-Z]+_[A-Z0-9][0-9]{3}[A-Z]{2}[0-9]?)")
var _decode_failures := []
var _voice_tag := RegEx.create_from_string("@v([0-9]+)([A-Za-z]?)")
const Commands := preload("res://installation/story_commands.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var raw_only := args.size() == 5 and args[4] == "--source-only"
	if args.size() not in [3, 4] and not raw_only:
		printerr("Usage: fidelity_inventory.gd -- PAC_DIR GAME_DIR OUTPUT.json [OCCURRENCES.ndjson [--source-only]]")
		quit(2)
		return
	var begin := Time.get_ticks_msec()
	var data := {"schema": 1, "packs": {}, "scripts": {}, "errors": [], "cost_ms": {}}
	# Missing VLC changes which original movie calls the importer can translate.
	# A diagnostic run without it must not be compared as though it had the same capabilities.
	data["preflight"] = {"engine": Engine.get_version_info().string,
		"vlc_registered": ClassDB.class_exists("VLCMediaPlayer"),
		"provenance": OS.get_environment("AQUARIUM_AUDIT_PROVENANCE") == "1",
		"installation_ready": Install.is_installed(args[1]), "source_only": raw_only}
	if args.size() >= 4:
		_stream = FileAccess.open(args[3], FileAccess.WRITE)
		if _stream == null:
			printerr("Cannot create the occurrence stream.")
			quit(2)
			return
	_packs(args[0], args[1], data)
	var after_packs := Time.get_ticks_msec()
	data.cost_ms["packs"] = after_packs - begin
	if _stream != null:
		data.schema = 2
		_raw_sources(args[0], args[1], data)
	var after_sources := Time.get_ticks_msec()
	data.cost_ms["raw_sources"] = after_sources - after_packs
	if not raw_only:
		_scripts(args[1], data)
	data.cost_ms["evaluate_and_import"] = Time.get_ticks_msec() - after_sources
	if _stream != null:
		_stream.close()
		data["occurrence_kinds"] = _counts
		data["raw_decode_failures"] = _decode_failures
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
			items[key] = {"original_name": entry.name, "bytes": entry.unpacked_size, "extraction": status}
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
			if not source.ok and parsed.opcodes.is_empty():
				# A valid header without a main instruction stream has no scene to evaluate.
				# Any local function bodies were still inspected by the raw scanner.
				data.scripts[key] = {"file": path.get_file(), "sha256": FileAccess.get_sha256(path),
					"scope": "function_library" if not parsed.functions.is_empty() else "metadata_only",
					"functions": parsed.functions.size(),
					"native_calls": {}, "imported_cues": {}, "exact_source_refs": {},
					"exact_cue_refs": {}, "gaps": {}, "blocked": {}}
				continue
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
						for tag: RegExMatch in _voice_tag.search_all(call.args[3]):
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
				for node_ix in imported.nodes.size():
					var node: Dictionary = imported.nodes[node_ix]
					if _stream != null:
						_imported_node(key, node_ix, node, by_name)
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


func _emit(row: Dictionary) -> void:
	_counts[row.kind] = 1 + int(_counts.get(row.kind, 0))
	_stream.store_line(JSON.stringify(row, "", false))


# Walk the PAC indexes themselves, including libraries/title and unvisited function bodies.
# This independent static scanner never asks the scene importer which code is reachable.
func _raw_sources(folder: String, installed: String, data: Dictionary) -> void:
	var names := {}
	for pack: String in data.packs:
		for key: String in data.packs[pack]:
			if not names.has(key):
				names[key] = []
			names[key].append(pack + "/" + key)
	for name: String in Install.PACKS:
		var pack := name.to_lower()
		if not data.packs.has(pack):
			continue
		var file := FileAccess.open(Install.source_file(folder, name + ".pac"), FileAccess.READ)
		for entry: Dictionary in Pac.read_index(file):
			var key := str(entry.name).to_lower()
			var id := pack + "/" + key
			var script := pack == "script" and key.ends_with(".bin")
			var table := pack in ["config", "config-en"] and key.ends_with(".dat")
			if not script and not table and not key.ends_with(".spm"):
				continue
			file.seek(entry.offset)
			var bytes := Pac.decompress_block(file.get_buffer(entry.packed_size), entry.unpacked_size)
			if bytes.size() != entry.unpacked_size:
				_decode_failures.append({"source": id, "reason": "PAC member not decoded"})
				continue
			if script:
				var hash := HashingContext.new()
				hash.start(HashingContext.HASH_SHA256)
				hash.update(bytes)
				data.packs[pack][key]["raw_sha256"] = hash.finish().hex_encode()
				var parsed := Reader.new().parse(bytes)
				if not parsed.ok:
					_decode_failures.append({"source": id, "reason": parsed.error})
					continue
				var scene := key.trim_suffix(".bin").trim_suffix("_en")
				_raw_code(scene, id, "", parsed.opcodes, parsed.constant_strings, names)
				for fn: Dictionary in parsed.functions:
					_raw_code(scene, id, "#fn%d" % int(fn.id), fn.opcodes, fn.constant_strings, names)
			elif table:
				# Table's existing reader accepts a path: verify its actual bytes against the PAC member.
				var path := installed.path_join(id)
				if not FileAccess.file_exists(path) or FileAccess.get_file_as_bytes(path) != bytes:
					_decode_failures.append({"source": id, "reason": "installed table differs or missing"})
					continue
				var dat := Table.new().load_table(path)
				if not dat.ok:
					_decode_failures.append({"source": id, "reason": dat.error.code})
					continue
				for r in dat.rows.size():
					var row: Array = dat.rows[r]
					if id == "config/visual.dat" and row.size() >= 10:
						_visual_rows[r] = [str(row[8]).to_lower(), str(row[9]).to_lower()]
					if id in ["config/bgm.dat", "config-en/bgm.dat"] and not row.is_empty():
						var member := "bgm/%s.ogg" % str(row[0]).to_lower()
						_music_rows["%s@%d" % [id, r]] = member
						_emit({"kind": "table_music_file", "evidence_type": "original_static", "context": id,
							"occurrence": "%s@%d:0" % [id, r], "id": str(row[0]),
							"assets": [member] if names.get(member.get_file(), []).has(member) else []})
					if (id == "config/cgmode.dat" or id == "config/musicmode.dat"):
						var cg := id.ends_with("/cgmode.dat")
						for col in range(2 if cg else 1, row.size()):
							if row[col] is int and row[col] >= 0:
								_emit({"kind": "table_mode_row", "evidence_type": "original_static", "context": id,
									"occurrence": "%s@%d:%d" % [id, r, col], "id": "visual" if cg else "music",
									"target_table": "config/visual.dat" if cg else "config/bgm.dat", "target_row": row[col]})
					if id == "config/stand.dat" and row.size() >= 7:
						_stand_names[str(row[1])] = r
						_stand_rows[r] = {"face": str(row[2]).to_lower(), "stand": str(row[5]).to_lower(),
							"page": int(row[6])}
					for c in row.size():
						if row[c] is String:
							var refs: Array = names.get(str(row[c]).to_lower(), [])
							if not refs.is_empty():
								_emit({"kind": "table_reference", "evidence_type": "original_static", "context": id,
									"occurrence": "%s@%d:%d" % [id, r, c], "id": str(row[c]), "assets": refs,
									"ambiguous": refs.size() > 1})
			else:
				var spm := Spm.new().read_bytes(bytes)
				if not spm.ok:
					_decode_failures.append({"source": id, "reason": "SPM could not be decoded"})
					continue
				# The chip, not just the atlas listed in the header, defines the page dependency.
				for page: Dictionary in spm.pages:
					for chip_ix in page.chips.size():
						var image := int(page.chips[chip_ix].image_index)
						var atlas := str(spm.images[image]) if image >= 0 and image < spm.images.size() else ""
						var asset := pack + "/" + atlas.to_lower()
						_emit({"kind": "spm_chip_reference", "evidence_type": "original_static", "context": id,
							"occurrence": "%s@p%d:c%d" % [id, page.index, chip_ix], "id": atlas,
							"assets": [asset] if data.packs[pack].has(atlas.to_lower()) else [],
							"image_index": image, "scope": "same_pack"})


func _raw_code(scene: String, source: String, fn: String, ops: Array, strings: Array, names: Dictionary) -> void:
	var message := 0
	for pc in ops.size():
		var op: Dictionary = ops[pc]
		if op.cmd != 7:
			continue
		var native := int(op.arg) & 0xffff
		var argc := (int(op.arg) >> 16) & 0xffff
		var id := "0x%03X" % native
		var site := "%s%s@%d" % [scene, fn, pc]
		var event := {"kind": "raw_function_call" if native & 0x8000 else "raw_native_call",
			"evidence_type": "original_static", "context": source, "occurrence": site, "id": id}
		if native == 0x7f and fn.is_empty():
			event["beat"] = "%s:%04d" % [scene, message]
			message += 1
		_emit(event)
		# Decode only an unbroken suffix of load-immediate + push-parameter pairs.
		# A computed argument stops the backward walk rather than guessing its origin.
		var pos := pc - 1
		for suffix in argc:
			if pos < 1 or ops[pos].cmd != 5 or ops[pos - 1].cmd != 0:
				break
			var idx := int(ops[pos - 1].arg)
			var arg := argc - suffix - 1
			if native == 0x7f and arg == 1 and ops[pos].arg == 0 and event.has("beat"):
				_stand_ref(event, idx, "message_row", -1, -1, names)
			if ops[pos].arg == 0 and arg == 0 and idx >= 0:
				if native == 0x98 and _visual_rows.has(idx):
					for layer in _visual_rows[idx].size():
						var image: String = _visual_rows[idx][layer]
						if not image.is_empty():
							_emit({"kind": "raw_visual_row", "evidence_type": "original_static",
								"context": source, "occurrence": site, "id": id, "table": "config/visual.dat",
								"row": idx, "column": 8 + layer, "assets": names.get(image, []),
								"ambiguous": names.get(image, []).size() > 1})
				elif native in [0x20b, 0x20c, 0x20f]:
					# Use JP/EN table names only when both physical tables agree or the locale
					# is explicit; the same unsuffixed script may also run in English.
					var member: String = _music_rows.get("config/bgm.dat@%d" % idx, "")
					var localized: String = _music_rows.get("config-en/bgm.dat@%d" % idx, member)
					var tracks := []
					for candidate: String in ([localized] if source.ends_with("_en.bin") else [member, localized]):
						if candidate not in tracks and names.get(candidate.get_file(), []).has(candidate):
							tracks.append(candidate)
					_emit({"kind": "raw_music_row", "evidence_type": "original_static", "context": source,
						"occurrence": site, "id": id, "table": "bgm.dat", "row": idx,
						"assets": tracks, "ambiguous": tracks.size() > 1})
			if ops[pos].arg != 0 and idx >= 0 and idx < strings.size():
				var literal := str(strings[idx])
				var refs: Array = names.get(literal.to_lower().get_file(), [])
				if (native == 0x218 and arg == 0) or (native in [0x21a, 0x225] and arg == 1):
					var samples := []
					for ext: String in [".ogg", ".wav"]:
						for sample: String in names.get(literal.to_lower() + ext, []):
							if sample.get_base_dir() in ["voice", "se"]:
								samples.append(sample)
					_emit({"kind": "raw_sample_name", "evidence_type": "original_static", "context": source,
						"occurrence": site, "id": literal, "argument": arg, "native": id,
						"assets": samples, "ambiguous": samples.size() > 1})
				if not refs.is_empty():
					_emit({"kind": "raw_literal_argument", "evidence_type": "original_static", "context": source,
						"occurrence": site, "argument": arg, "string_index": idx, "id": id,
						"assets": refs, "ambiguous": refs.size() > 1})
				if native == 0x7f and arg == 3 and event.has("beat"):
					var centis := 0
					var mark_index := 0
					for mark: RegExMatch in _face_mark.search_all(literal):
						if not mark.get_string(1).is_empty():
							centis = mark.get_string(1).to_int()
						else:
							var row := int(_stand_names.get(mark.get_string(2), -1))
							_stand_ref(event, row, "inline_expression", mark_index, centis, names)
							mark_index += 1
					var ordinal := 0
					for tag: RegExMatch in _voice_tag.search_all(literal):
						var stem := tag.get_string(1)
						var variant := stem + tag.get_string(2).to_lower() + ".ogg"
						# Keep an absent variant distinct from an observed fallback in the port.
						var asset := "voice/" + variant
						var exact: bool = names.get(variant, []).has(asset)
						var numeric := "voice/%s.ogg" % stem
						var possible := [asset] if exact else ([numeric] if names.get(stem + ".ogg", []).has(numeric) else [])
						_emit({"kind": "raw_voice_tag", "evidence_type": "original_static", "context": source,
							"occurrence": site, "beat": event.beat, "argument": arg, "tag": ordinal,
							"id": tag.get_string(0), "assets": possible,
							"lexical": "variant_or_numeric" if exact else "suffix_may_begin_dialogue"})
						ordinal += 1
			pos -= 2


# These are *conditional* resources: a named row need not be on screen (for
# example an existing stand suppresses a dialogue portrait). Never count this as a draw.
func _stand_ref(event: Dictionary, row: int, role: String, tag: int, centis: int, names: Dictionary) -> void:
	if not _stand_rows.has(row):
		return
	var stand: Dictionary = _stand_rows[row]
	var candidates := []
	for pair in [["stand", stand.stand], ["face", stand.face], ["face", "b" + str(stand.face)]]:
		var path := "%s/%s" % [pair[0], pair[1]]
		if names.get(pair[1], []).has(path):
			candidates.append(path)
	_emit({"kind": "raw_expression_row", "evidence_type": "original_static", "context": event.context,
		"occurrence": event.occurrence, "beat": event.beat, "id": role, "table": "config/stand.dat",
		"row": row, "tag": tag, "centiseconds": centis, "page": stand.page,
		"conditional_assets": candidates})


func _imported_node(context: String, node_ix: int, node: Dictionary, by_name: Dictionary) -> void:
	var beat := str(node.get("id", "node%d" % node_ix))
	var voice := str(node.get("voice", ""))
	if not voice.is_empty():
		_emit({"kind": "imported_voice", "evidence_type": "port_import", "context": context,
			"occurrence": beat + "#voice", "beat": beat, "id": voice, "assets": ["voice/" + voice.to_lower() + ".ogg"]})
	for phase: String in ["cues", "after"]:
		var cues: Array = node.get(phase, [])
		for n in cues.size():
			var cue: Dictionary = cues[n]
			_emit({"kind": "imported_cue", "evidence_type": "port_import", "context": context,
				"occurrence": "%s#%s:%d" % [beat, phase, n], "beat": beat, "id": str(cue.c),
				"assets": by_name.get(str(cue.get("name", "")).to_lower().get_file(), []),
				"origin": cue.get("audit_origin", {})})
