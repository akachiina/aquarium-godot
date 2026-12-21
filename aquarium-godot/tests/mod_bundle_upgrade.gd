extends SceneTree
const Runtime := preload("res://mods/mod_runtime.gd")
const ID := "io.github.akachiina.aquarium_qol"
var failures := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 2:
		quit(2)
		return
	var root := "user://bundle-upgrade-%d" % randi()
	var old := root.path_join("old")
	var new := root.path_join("new")
	for directory: String in [old, new]:
		DirAccess.make_dir_recursive_absolute(directory)
	_check(DirAccess.copy_absolute(args[0], old.path_join("qol.zip")) == OK, "stage old bundle")
	_check(DirAccess.copy_absolute(args[1], new.path_join("qol.zip")) == OK, "stage new bundle")
	for test: String in ["legacy_enabled", "owned_disabled", "modified", "bad_consent", "removed", "manual", "safe", "interrupted"]:
		var profile := root.path_join(test)
		var before := Runtime.new(profile)
		if test == "manual":
			_check(before.import_package(old.path_join("qol.zip")).ok, test + ": manual install")
		else:
			_check(before.seed_bundled_packages(old).size() == 1, test + ": first install")
		if test in ["legacy_enabled", "bad_consent", "interrupted"]:
			_check(before._set_state("bundled", ID, true), test + ": legacy marker")
			_check(before.set_enabled(ID, true), test + ": enable")
		var digest: String = before._digest(ID)
		if test == "modified":
			var file := FileAccess.open(before._folder(ID).path_join("manifest.json"), FileAccess.READ_WRITE)
			file.seek_end()
			file.store_string("\n")
			file.close()
			digest = before._digest(ID)
		if test == "bad_consent":
			_check(before._set_state("enabled", ID, "wrong"), test + ": mismatch fixture")
		if test == "removed":
			_check(before.remove_package(ID), test + ": remove")
		if test == "safe":
			_check(before.set_safe_mode(true), test + ": safe mode")
		if test == "interrupted":
			var backup := profile.path_join("bundle-previous-" + ID)
			_check(DirAccess.rename_absolute(before._folder(ID), backup) == OK, test + ": after old rename")
			_check(before.import_package(new.path_join("qol.zip")).ok, test + ": after new rename, before state")
		var data_dir := profile.path_join("data").path_join(ID)
		DirAccess.make_dir_recursive_absolute(data_dir)
		var pref := data_dir.path_join("data.bin")
		var original := PackedByteArray([34, 15, 10])
		var data := FileAccess.open(pref, FileAccess.WRITE)
		data.store_buffer(original)
		data.close()
		var after := Runtime.new(profile)
		_check(after.seed_bundled_packages(new).is_empty(), test + ": no new consent prompt")
		_check(FileAccess.get_file_as_bytes(pref) == original, test + ": preferences untouched")
		var rows := after.list_packages()
		if test == "removed":
			_check(rows.is_empty(), test + ": not reinstalled")
			continue
		if rows.size() != 1:
			_check(false, test + ": package present")
			continue
		var updated := test in ["legacy_enabled", "owned_disabled", "interrupted"]
		_check(rows[0].version == ("0.7.2" if updated else "0.7.1"), test + ": installed version")
		_check((after._digest(ID) != digest) == updated, test + ": digest")
		if updated:
			var enabled := test in ["legacy_enabled", "interrupted"]
			_check(rows[0].enabled == enabled, test + ": activation preserved")
			if enabled:
				_check(after._state.get_value("enabled", ID) == after._digest(ID), test + ": consent rebound")
			_check(after.seed_bundled_packages(old).is_empty() and after.list_packages()[0].version == "0.7.2", test + ": no downgrade")
	print("Bundled mod upgrade: %d failures" % failures)
	quit(failures)


func _check(ok: bool, message: String) -> void:
	if not ok:
		printerr("FAIL: " + message)
		failures += 1
