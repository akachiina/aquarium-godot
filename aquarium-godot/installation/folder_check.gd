extends RefCounted
## Is this folder the original game, and is there room to unpack it? A pure check on what is on disk (no
## install, no scan beyond a few conventional places), so the screen can run it as the folder changes.

const Installer := preload("res://installation/game_installer.gd")

const MARGIN := 50 * 1024 * 1024 # reserve for the generated title catalog and story data

## {state, count?, file?, need?, have?}; state: none, no_exe, missing_pac, no_space, ok.
static func check(folder: String, space_left: int, target := "", repair_title := false) -> Dictionary:
	if folder.is_empty():
		return {"state": "none"}
	if not FileAccess.file_exists(Installer.source_file(folder, "Aquarium.exe")):
		return {"state": "no_exe"}
	var need := MARGIN
	for pack: String in Installer.PACKS:
		var path := Installer.source_file(folder, pack + ".pac")
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() <= 0:
			return {"state": "missing_pac", "file": pack + ".pac"}
		need += file.get_length()
	# The packed total is only a fresh-install estimate. The worker checks
	# which packs need extraction on resume or repair.
	if repair_title or (not target.is_empty() and Installer.was_interrupted(target)):
		return {"state": "ok", "count": Installer.PACKS.size(), "have": space_left}
	if space_left < need:
		return {"state": "no_space", "need": need, "have": space_left}
	return {"state": "ok", "count": Installer.PACKS.size(), "have": space_left, "need": need}


static func space_left(target: String) -> int:
	var dir := DirAccess.open(target if DirAccess.dir_exists_absolute(target) else target.get_base_dir())
	return dir.get_space_left() if dir != null else 0


## Places a copy of the game is commonly kept, checked in order: the first that holds Aquarium.exe wins.
static func suggest() -> String:
	var candidates: Array[String] = []
	var env := OS.get_environment("AQUARIUM_ORIGINAL")
	if not env.is_empty():
		candidates.append(env)
	var home := OS.get_environment("HOME")
	if home.is_empty():
		home = OS.get_environment("USERPROFILE")
	for relative in ["Games/Aquarium", "Games/AQUARIUM", "Documents/Aquarium", "Documentos/Aquarium", "Downloads/Aquarium", "Desktop/Aquarium"]:
		candidates.append(home.path_join(relative))
	for candidate in candidates:
		if not candidate.is_empty() and FileAccess.file_exists(Installer.source_file(candidate, "Aquarium.exe")):
			return candidate
	return ""


static func gigabytes(bytes: int) -> String:
	return "%.1f GB" % (bytes / 1073741824.0)
