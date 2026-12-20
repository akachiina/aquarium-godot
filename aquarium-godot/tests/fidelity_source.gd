extends SceneTree
## A command behind END is still present in the reference; identical resources at two PCs stay separate.
## No licensed data required. Use the normal disposable XDG_DATA_HOME.

const Inventory := preload("res://tools/fidelity_inventory.gd")

func _initialize() -> void:
	var scan := Inventory.new()
	var path := "user://source-fixture-%d.ndjson" % OS.get_process_id()
	scan._stream = FileAccess.open(path, FileAccess.WRITE)
	if scan._stream == null:
		scan.free()
		quit(2)
		return
	var ops := [{"cmd": 0, "arg": 0}, {"cmd": 5, "arg": 1}, {"cmd": 7, "arg": 0x10098},
		{"cmd": 28, "arg": 0}, {"cmd": 0, "arg": 0}, {"cmd": 5, "arg": 1}, {"cmd": 7, "arg": 0x10098},
		{"cmd": 0, "arg": 1}, {"cmd": 5, "arg": 1}, {"cmd": 7, "arg": 0x4007f}]
	scan._raw_code("fixture", "script/fixture.bin", "", ops, ["layer.png", "@v40123B"],
		{"layer.png": ["system/layer.png", "visual/layer.png"]})
	scan._raw_code("fixture", "script/fixture_en.bin", "", ops.slice(7), ["unused", "@v40123Of"],
		{"40123.ogg": ["voice/40123.ogg"]})
	scan._stream.close()
	scan.free()
	var records := []
	for line in FileAccess.get_file_as_string(path).split("\n", false):
		records.append(JSON.parse_string(line))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var ok: bool = (records.size() == 8 and records[0].occurrence == "fixture@2"
		and records[1].ambiguous and records[1].assets.size() == 2
		and records[2].occurrence == "fixture@6" and records[3].occurrence == "fixture@6"
		and records[4].beat == "fixture:0000" and records[5].id == "@v40123B"
		and records[5].assets.is_empty() and records[7].assets == ["voice/40123.ogg"]
		and records[7].lexical == "suffix_may_begin_dialogue")
	print("fidelity_source: ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
