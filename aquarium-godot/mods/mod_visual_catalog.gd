extends RefCounted
## Stable, installation-backed keys. The row disambiguates distinct stock
## placements of the same image; the file name prevents silent row drift.
const Table := preload("res://config/button_table.gd")
const Manifest := preload("res://mods/mod_manifest.gd")

static func discover(root: String) -> Dictionary:
	if root.is_empty():
		return {}
	var table := Table.new().load_table(root.path_join("config/visual.dat"))
	if not table.ok or table.columns.size() < 12:
		return {}
	var visuals := {}
	for index in table.rows.size():
		var row: Array = table.rows[index]
		var base := str(row[8]).to_lower()
		var overlay := str(row[9]).to_lower()
		if not _installed(root, base) or (not overlay.is_empty() and not _installed(root, overlay)):
			continue
		visuals["original:visual/%s#%d" % [base, index]] = index
	return visuals

static func _installed(root: String, leaf: String) -> bool:
	if not Manifest.relative_path(leaf) or "/" in leaf:
		return false
	var path := root.path_join("visual").path_join(leaf)
	return FileAccess.file_exists(path if leaf.ends_with(".png") else path + ".png")
