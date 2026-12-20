extends RefCounted
## The standing sprites the game knows (config/stand.dat) and the places they stand on
## (config/standpos.dat).

const Table := preload("res://config/button_table.gd")


## {ok, reason, rows: [{character, name, portrait, anchor, file, page}], places: [{at, instant}]}
static func load_catalog(root: String) -> Dictionary:
	var stands: Dictionary = Table.new().load_table(root.path_join("config/stand.dat"))
	var positions: Dictionary = Table.new().load_table(root.path_join("config/standpos.dat"))
	for table: Dictionary in [stands, positions]:
		if not table.ok:
			return {"ok": false, "reason": str(table.error.message), "rows": [], "places": []}
	if stands.columns.size() < 7 or positions.columns.size() != 3:
		return {"ok": false, "reason": "unexpected columns in the standing sprite tables", "rows": [], "places": []}
	var rows: Array = stands.rows.map(func(row: Array) -> Dictionary:
		return {"character": row[0], "name": row[1], "portrait": str(row[2]).to_lower(), "anchor": Vector2i(row[3], row[4]),
			"file": str(row[5]).to_lower(), "page": row[6]})
	var places: Array = positions.rows.map(func(row: Array) -> Dictionary:
		return {"at": Vector2i(row[0], row[1]), "instant": row[2] != 0})
	return {"ok": true, "reason": "", "rows": rows, "places": places}


static func row_named(catalog: Dictionary, name: String) -> int:
	var rows: Array = catalog.rows
	for index in rows.size():
		if rows[index].name == name:
			return index
	return -1
