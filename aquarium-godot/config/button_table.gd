class_name NexasTableLoader
extends RefCounted
## Generic reader for PC NeXAS DAT tables with string and int32 columns.

const TYPE_STRING := 1
const TYPE_INT32 := 2


func load_table(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return _error("table_file_unavailable", "DAT table does not exist: %s" % path)
	var data := FileAccess.get_file_as_bytes(path)
	if data.size() < 4:
		return _error("invalid_table_data", "DAT table has no column header: %s" % path)
	var column_count := data.decode_u32(0)
	if column_count == 0 or column_count > data.size() / 4:
		return _error("invalid_table_schema", "DAT table has an invalid column count")
	var offset := 4
	var columns: Array[int] = []
	for _column in range(column_count):
		if offset + 4 > data.size():
			return _error("invalid_table_data", "DAT table has a truncated column header")
		var column_type := data.decode_s32(offset)
		if column_type != TYPE_STRING and column_type != TYPE_INT32:
			return _error("invalid_table_schema", "DAT table contains an unsupported column type")
		columns.append(column_type)
		offset += 4

	var rows: Array = []
	while offset < data.size():
		var row: Array = []
		for column_type in columns:
			if column_type == TYPE_INT32:
				if offset + 4 > data.size():
					return _error("invalid_table_data", "DAT table has a truncated record")
				row.append(data.decode_s32(offset))
				offset += 4
			else:
				var string_end := offset
				while string_end < data.size() and data[string_end] != 0:
					string_end += 1
				if string_end >= data.size():
					return _error("invalid_table_data", "DAT table has an unterminated string")
				row.append(data.slice(offset, string_end).get_string_from_utf8())
				offset = string_end + 1
		rows.append(row)
	return {"ok": true, "rows": rows, "columns": columns, "error": {}}


func _error(code: String, message: String) -> Dictionary:
	return {
		"ok": false,
		"rows": [],
		"columns": [],
		"error": {"code": code, "message": message},
	}
