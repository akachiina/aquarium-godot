extends SceneTree

const Saves := preload("res://story/story_saves.gd")

var _failures := 0


func _initialize() -> void:
	var root_path := "user://choice-history-%d" % OS.get_process_id()
	var history := root_path.path_join("chosen.dat")
	var blocked := "%s.%d.partial" % [history, OS.get_process_id()]
	var saves := Saves.new(root_path)
	saves.mark_chosen("scene:0001", 0)
	var previous := FileAccess.get_file_as_bytes(history)
	_check(not previous.is_empty(), "The first choice was written")
	_check(DirAccess.make_dir_absolute(blocked) == OK, "The staging path is blocked")
	saves.mark_chosen("scene:0002", 1)
	_check(FileAccess.get_file_as_bytes(history) == previous, "A failed write leaves prior history intact")
	_check(not saves.was_chosen("scene:0002", 1), "A failed write does not suppress retry")
	_check(DirAccess.remove_absolute(blocked) == OK, "The staging path is no longer blocked")
	saves.mark_chosen("scene:0002", 1)
	var reopened := Saves.new(root_path)
	_check(reopened.was_chosen("scene:0001", 0) and reopened.was_chosen("scene:0002", 1),
		"A retry persists both choices across reopen")

	var file := FileAccess.open(history, FileAccess.WRITE)
	if file == null:
		_check(false, "The corrupt history fixture could not be written")
	else:
		file.store_var("not a history catalogue", false)
		file.close()
		var corrupt := FileAccess.get_file_as_bytes(history)
		Saves.new(root_path).mark_chosen("scene:0003", 0)
		_check(FileAccess.get_file_as_bytes(history) == corrupt, "Unreadable history is not overwritten")
	DirAccess.remove_absolute(history)
	DirAccess.remove_absolute(root_path)
	if _failures == 0:
		print("Choice history checks passed")
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		push_error(label)
