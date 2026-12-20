extends RefCounted
## Logical keys for original transitions and stage animations. Neither
## catalogs nor validation load atlas pixels or alter the local installation.
const Manifest := preload("res://mods/mod_manifest.gd")
const MovieInfo := preload("res://installation/movie_info.gd")
const Movie := preload("res://presentation/movie.gd")
const Reader := preload("res://presentation/spm_reader.gd")


## Only headers are read. Video files require the existing VLC backend; NMV does not.
static func movies(root: String) -> Dictionary:
	var result := {}
	if root.is_empty() or not DirAccess.dir_exists_absolute(root.path_join("movie")):
		return result
	var source := MovieInfo.scan(root)
	for leaf: String in source:
		var row: Dictionary = source[leaf]
		if Manifest.relative_path(leaf) and row.ms > 0 and row.w > 0 and row.h > 0 and row.scale > 0 \
				and (row.kind == "nmv" or Movie.decoder_available()) and FileAccess.file_exists(root.path_join("movie").path_join(leaf)):
			result["original:movie/" + leaf] = row
	return result


static func rule_ids(root: String) -> PackedStringArray:
	var ids := PackedStringArray()
	if root.is_empty():
		return ids
	for leaf in DirAccess.get_files_at(root.path_join("system")):
		var id := "original:system/" + leaf
		if rule_number(root, id) > 0:
			ids.append(id)
	ids.sort()
	return ids


static func rule_number(root: String, id: String) -> int:
	if root.is_empty() or not id.begins_with("original:system/rule") or not id.ends_with(".fil"):
		return 0
	var key := id.trim_prefix("original:system/rule").trim_suffix(".fil")
	if not key.is_valid_int():
		return 0
	var number := int(key)
	if number < 1 or number > 999 or key != "%02d" % number:
		return 0
	var file := FileAccess.open(root.path_join("system/rule%02d.fil" % number), FileAccess.READ)
	if file == null or file.get_length() < 8:
		return 0
	var width := file.get_32()
	var height := file.get_32()
	return number if width > 0 and width <= 4096 and height > 0 and height <= 4096 \
		and file.get_length() == 8 + width * height else 0


## A family is an optional literal filename prefix, not a glob.
static func animation_ids(root: String, prefix: String) -> PackedStringArray:
	var ids := PackedStringArray()
	var dir := root.path_join("system")
	if root.is_empty() or not DirAccess.dir_exists_absolute(dir):
		return ids
	for leaf in DirAccess.get_files_at(dir):
		if leaf.begins_with(prefix) and leaf.ends_with(".spm"):
			var model := _object_model(root, leaf)
			for i in model.get("sequences", []).size():
				if _object_sequence(model, i):
					ids.append("original:animation/%s#%d" % [leaf, i])
	ids.sort()
	return ids


static func animation(root: String, id: String, cell: Variant) -> Dictionary:
	var key := id.trim_prefix("original:animation/")
	var leaf := key.get_slice("#", 0)
	var ordinal := key.get_slice("#", 1)
	if key == id or key.get_slice_count("#") != 2 or not ordinal.is_valid_int() or ordinal != str(int(ordinal)):
		return {}
	var model := _object_model(root, leaf)
	var i := int(ordinal)
	if not _object_sequence(model, i):
		return {}
	var result := {"name":leaf, "page":i}
	if cell != null:
		if not cell is int or cell < 0 or cell >= model.sequences[i].size():
			return {}
		result.cell = cell
	return result


static func _object_model(root: String, leaf: String) -> Dictionary:
	if root.is_empty() or not leaf.ends_with(".spm") or not Manifest.relative_path(leaf) or "/" in leaf:
		return {}
	var folder := root.path_join("system")
	var model := Reader.new().read(folder.path_join(leaf))
	if not model.get("ok", false) or model.sequence_groups.is_empty() or model.sequence_groups[0].layer_count != 1:
		return {}
	# The native drawing path opens all atlas sheets before drawing any frame.
	for image: String in model.images:
		if not Manifest.relative_path(image) or "/" in image or not FileAccess.file_exists(folder.path_join(image.to_lower())):
			return {}
	return model


static func _object_sequence(model: Dictionary, i: int) -> bool:
	if i < 0 or i >= model.get("sequences", []).size():
		return false
	var visible := false
	for index: int in model.sequences[i]:
		if index < 0 or index >= model.pages.size():
			return false
		for chip: Dictionary in model.pages[index].chips:
			if chip.image_index < 0 or chip.image_index >= model.images.size():
				return false
			visible = true
	return visible


static func emotion_ids(root: String) -> PackedStringArray:
	var ids := PackedStringArray()
	if root.is_empty():
		return ids
	for leaf in DirAccess.get_files_at(root.path_join("system")):
		if not leaf.begins_with("feelicon_") or not leaf.ends_with(".spm"):
			continue
		var model := _model(root, leaf)
		if model.is_empty():
			continue
		for sequence in model.sequences.size():
			if _available(root, model, sequence):
				ids.append("original:emotion/%s#%d" % [leaf, sequence])
	ids.sort()
	return ids


static func emotion(root: String, id: String) -> Dictionary:
	if root.is_empty() or not id.begins_with("original:emotion/"):
		return {}
	var key := id.trim_prefix("original:emotion/")
	var leaf := key.get_slice("#", 0)
	var ordinal := key.get_slice("#", 1)
	if key.get_slice_count("#") != 2 or not ordinal.is_valid_int() or int(ordinal) < 0 or ordinal != str(int(ordinal)):
		return {}
	var model := _model(root, leaf)
	if not model.is_empty() and _available(root, model, int(ordinal)):
		return {"name": leaf, "page": int(ordinal)}
	return {}


static func _model(root: String, leaf: String) -> Dictionary:
	if not leaf.begins_with("feelicon_") or not leaf.ends_with(".spm") \
			or not Manifest.relative_path(leaf) or "/" in leaf:
		return {}
	var path := root.path_join("system").path_join(leaf)
	if not FileAccess.file_exists(path):
		return {}
	var model := Reader.new().read(path)
	return model if model.get("ok", false) else {}


static func _available(root: String, model: Dictionary, sequence: int) -> bool:
	if sequence >= model.sequences.size() or model.sequences[sequence].is_empty():
		return false
	for page: int in model.sequences[sequence]:
		if page < 0 or page >= model.pages.size() or model.pages[page].chips.is_empty():
			return false
		for chip: Dictionary in model.pages[page].chips:
			var i: int = chip.image_index
			if i < 0 or i >= model.images.size():
				return false
			var asset := str(model.images[i]).to_lower()
			if not Manifest.relative_path(asset) or "/" in asset \
					or not FileAccess.file_exists(root.path_join("system").path_join(asset)):
				return false
	return true
