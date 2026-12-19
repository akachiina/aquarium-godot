extends SceneTree
## A real Godot test without native iconv or original game assets.

const Reader := preload("res://presentation/spm_reader.gd")
const Cp932 := preload("res://presentation/spm_cp932.gd")
var failures := 0


func _initialize() -> void:
	check(Cp932.decode(PackedByteArray([0x81, 0x60, 0xb6, 0x81, 0x5c])) == "～ｶ―",
		"Windows wave dash, half-width kana and a trail byte that looks like a backslash")
	check(Cp932.decode(PackedByteArray([0x82])).is_empty(), "truncated lead byte")
	check(Cp932.decode(PackedByteArray([0x82, 0x7f])).is_empty(), "invalid trail byte")
	var ascii_atlas := Reader.new().read_bytes(spm("TitleButton_Off.png".to_ascii_buffer()))
	check(ascii_atlas.ok and ascii_atlas.images == ["TitleButton_Off.png"], "ASCII texture name")
	var filename := "FeelIcon_".to_ascii_buffer()
	filename.append_array(PackedByteArray([0x81, 0x49]))
	filename.append_array(".png".to_ascii_buffer())
	var emotion := Reader.new().read_bytes(spm(filename))
	check(emotion.ok and emotion.images == ["FeelIcon_！.png"], "CP932 emotion texture name")
	var invalid := Reader.new().read_bytes(spm(PackedByteArray([0x82])))
	check(not invalid.ok and invalid.error.code == "invalid_spm_string", "not an empty texture name on error")
	print("SPM encoding: ", failures, " failures")
	quit(int(failures > 0))


func check(ok: bool, note: String) -> void:
	if not ok:
		failures += 1
		push_error(note)


func spm(filename: PackedByteArray) -> PackedByteArray:
	var data := "SPM VER-2.00".to_ascii_buffer()
	data.append(0)
	data.append_array(PackedByteArray([0, 0, 0, 0])) # page count
	data.append_array(PackedByteArray([1, 0, 0, 0])) # image count
	data.append_array(filename)
	data.append(0)
	return data
