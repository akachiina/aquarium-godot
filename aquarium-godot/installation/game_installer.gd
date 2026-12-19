extends RefCounted
## Installs user-provided PC data. A ready manifest is published last, so a stopped, failed or interrupted
## install is never taken for a finished one (is_installed()), and the next run resumes it:
## - every file is written to "<name>.<pid>.partial" and renamed when whole (PacReader);
## - a pack done is recorded in .installed/<Pack> with the source's size and date; a pack is reused only
##   when that receipt matches and every file it lists has its size; leftover .partial files are removed;
## - stopping is asked between files and leaves only whole files and the receipts of finished packs.
## `control` (InstallJob) receives the stage, a monotonic fraction, packs as they become usable and the
## reason of a failure as a code the interface translates; `progress` keeps the plain English messages.

const StoryImporter := preload("res://installation/story_importer.gd")
const Archive := preload("res://installation/pac_reader.gd")
const SpritePages := preload("res://presentation/sprite_pages.gd")
const Assets := preload("res://presentation/game_assets.gd")
const PACKS := [
	"Bgm", "Config", "Config-en", "Face", "Language", "Movie", "Script", "Se",
	"Stand", "System", "System-en", "Thumbnail", "Visual", "Voice",
]
## Extraction order: what a welcome scene needs (message window, fonts, colours, standing sprites) first,
## the films last.
const ORDER := [
	"System", "System-en", "Config", "Config-en", "Language", "Stand", "Face",
	"Visual", "Se", "Voice", "Bgm", "Thumbnail", "Script", "Movie",
]
const VERSION := 1
## Share of the progress bar each part takes (the story conversion is long on slow machines).
const EXTRACT_SHARE := 0.70
const TITLE_SHARE := 0.04
const STORY_SHARE := 0.25 # up to 0.99: the last step is the manifest

var _control: Object
var _progress := Callable()


## Android's native picker returns a tree URI. Godot resolves its fragment relative to that tree.
static func source_file(folder: String, filename: String) -> String:
	if folder.begins_with("content://"):
		var fragment := folder.find("#")
		if fragment < 0:
			return folder + "#" + filename
		if fragment == folder.length() - 1:
			return folder + filename
	return folder.path_join(filename)


static func is_installed(target: String) -> bool:
	var marker := target.path_join("manifest.json")
	if not FileAccess.file_exists(marker):
		return false
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(marker))
	if not value is Dictionary or value.get("version") != VERSION:
		return false
	for pack: String in PACKS:
		if not DirAccess.dir_exists_absolute(target.path_join(pack.to_lower())):
			return false
	for relative_path: String in Assets.PATHS.values():
		if not FileAccess.file_exists(target.path_join(relative_path)):
			return false
	return true


## True when an install was started here and has not finished: some pack was recorded, no manifest.
static func was_interrupted(target: String) -> bool:
	if FileAccess.file_exists(target.path_join("manifest.json")):
		return false
	var receipts := target.path_join(".installed")
	return DirAccess.dir_exists_absolute(receipts) and not DirAccess.get_files_at(receipts).is_empty()


func install(source: String, target: String, progress: Callable = Callable(), repair := false, control: Object = null) -> String:
	_control = control
	_progress = progress
	if not repair and is_installed(target):
		return ""
	_tell("check", "", 0.0, "Checking the original files…")
	if not FileAccess.file_exists(source_file(source, "Aquarium.exe")):
		return _fail("source", "", "Select the folder that contains Aquarium.exe and the PAC files.")

	var archives := {}
	var required_bytes := 50 * 1024 * 1024 # Reserve for the generated title catalog and story data.
	var work_bytes := 0
	for pack: String in ORDER:
		var filename := pack + ".pac"
		var path := source_file(source, filename)
		if not FileAccess.file_exists(path):
			return _fail("missing", filename, "Missing original file: " + filename)
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			return _fail("open", filename, "Could not open " + filename)
		var entries := Archive.read_index(file)
		if entries.is_empty():
			return _fail("corrupt", filename, "Incompatible or corrupted PAC: " + filename)
		var fingerprint := "%d:%d" % [file.get_length(), FileAccess.get_modified_time(path)]
		var destination := target.path_join(pack.to_lower())
		var pending := entries.any(func(entry: Dictionary) -> bool:
			return not _file_has_size(destination.path_join(entry.name), entry.unpacked_size)
		)
		var receipt := target.path_join(".installed/" + pack)
		# A corrupt title texture can still have the expected size.
		var reusable := not (repair and pack == "System") and FileAccess.file_exists(receipt) and \
			FileAccess.get_file_as_string(receipt) == fingerprint and not pending
		var sizes := {}
		var bytes := 0
		for entry: Dictionary in entries:
			sizes[entry.name] = int(entry.unpacked_size)
			bytes += int(entry.unpacked_size)
		if not reusable:
			required_bytes += bytes
			work_bytes += bytes
		archives[pack] = {"path": path, "receipt": receipt, "fingerprint": fingerprint, "reuse": reusable, "sizes": sizes}

	if DirAccess.make_dir_recursive_absolute(target.path_join(".installed")) != OK:
		return _fail("write", target, "Could not create the user data folder.")
	var storage := DirAccess.open(target)
	if storage.get_space_left() < required_bytes:
		return _fail("space", "%d" % required_bytes, "Not enough free space to extract the game.")

	var marker := target.path_join("manifest.json")
	if FileAccess.file_exists(marker) and DirAccess.remove_absolute(marker) != OK:
		return _fail("write", marker.get_file(), "Could not reset the installation marker.")
	# Converted graphs read files from several packs. Retire them before any pack changes, so neither a
	# repair nor an interrupted one keeps a graph built from the old files.
	if archives.values().any(func(archive: Dictionary) -> bool: return not archive.reuse) \
			and not StoryImporter.discard_prepared():
		return _fail("write", "story", "Could not reset the prepared story data.")

	var done_bytes := 0
	for pack: String in ORDER:
		var archive: Dictionary = archives[pack]
		if _stopped():
			return _fail("cancelled", "", "Cancelled.")
		_tell("unpack", pack + ".pac", _share(done_bytes, work_bytes) * EXTRACT_SHARE, "Importing " + pack + ".pac…")
		if archive.reuse:
			_mark_ready(pack)
			continue
		if FileAccess.file_exists(archive.receipt) and DirAccess.remove_absolute(archive.receipt) != OK:
			return _fail("write", pack, "Could not reset the receipt for " + pack + ".pac.")
		var output := target.path_join(pack.to_lower())
		_remove_partials(output)
		var base := done_bytes
		var counted := [0]
		var sizes: Dictionary = archive.sizes
		var unpacked := Archive.extract_detailed(archive.path, output,
			func(_current: int, _total: int, name: String) -> void:
				counted[0] += int(sizes.get(name, 0))
				_tell("unpack", pack + ".pac", _share(base + counted[0], work_bytes) * EXTRACT_SHARE, ""),
			_stopped)
		if unpacked.stopped:
			return _fail("cancelled", "", "Cancelled.")
		if not unpacked.ok:
			return _fail("extract", pack + ".pac", "Failed to extract " + pack + ".pac.")
		if not _write_receipt(archive.receipt, archive.fingerprint):
			return _fail("write", pack, "Could not register " + pack + ".pac.")
		done_bytes = base + int(_sum(sizes))
		_mark_ready(pack)

	_tell("title", "", EXTRACT_SHARE, "Preparing the title images…")
	var pages := SpritePages.new()
	var catalog := target.path_join(Assets.PATHS["title.buttons"])
	if DirAccess.make_dir_recursive_absolute(catalog.get_base_dir()) != OK \
			or not pages.open(target.path_join("system/title_button.spm")) \
			or not pages.save_catalog(catalog):
		return _fail("title", "title_button.spm", "Could not prepare title_button.spm.")
	for relative_path: String in Assets.PATHS.values():
		if not FileAccess.file_exists(target.path_join(relative_path)):
			return _fail("missing", relative_path, "Missing asset required by the title: " + relative_path)
	_tell("story", "", EXTRACT_SHARE + TITLE_SHARE, "Preparing the story data…")
	var story: Dictionary = StoryImporter.ensure_all(target, func(done: int, total: int) -> void:
		_tell("story", "%d/%d" % [done, total], EXTRACT_SHARE + TITLE_SHARE + STORY_SHARE * done / maxf(1.0, total),
			"Preparing the story data… %d/%d" % [done, total]), [], _stopped)
	if _stopped():
		return _fail("cancelled", "", "Cancelled.")
	if not story.ok:
		return _fail("story", str(story.error), "Could not prepare the story: " + str(story.error))
	var opening: Array = story.skipped.filter(func(entry: Dictionary) -> bool: return entry.scene == StoryImporter.SCENE)
	if not opening.is_empty():
		return _fail("story", str(opening[0].error), "Could not prepare the story: " + str(opening[0].error))
	_tell("finish", "", EXTRACT_SHARE + TITLE_SHARE + STORY_SHARE, "Finishing…")
	if not _write_receipt(marker, JSON.stringify({"version": VERSION})):
		return _fail("finish", "", "Could not finish the installation.")
	return ""


func _stopped() -> bool:
	return _control != null and _control.stopped()


func _tell(stage: String, detail: String, fraction: float, message: String) -> void:
	if _control != null:
		_control.report(stage, detail, fraction)
	if not message.is_empty() and _progress.is_valid():
		_progress.call(message)


func _mark_ready(pack: String) -> void:
	if _control != null:
		_control.pack_ready(pack)


func _fail(code: String, detail: String, message: String) -> String:
	if _control != null:
		_control.fail(code, detail)
	return message


static func _share(done: int, total: int) -> float:
	return 1.0 if total <= 0 else clampf(float(done) / total, 0.0, 1.0)


static func _sum(sizes: Dictionary) -> int:
	var total := 0
	for size: int in sizes.values():
		total += size
	return total


## What an interrupted run left half written in a pack's folder (any process id) goes before it is redone.
static func _remove_partials(directory: String) -> void:
	if not DirAccess.dir_exists_absolute(directory):
		return
	for file: String in DirAccess.get_files_at(directory):
		if file.ends_with(".partial"):
			DirAccess.remove_absolute(directory.path_join(file))
	for child: String in DirAccess.get_directories_at(directory):
		_remove_partials(directory.path_join(child))


static func _file_has_size(path: String, expected: int) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	return file != null and file.get_length() == expected


static func _write_receipt(path: String, content: String) -> bool:
	var temporary := "%s.%d.partial" % [path, OS.get_process_id()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null or not file.store_string(content):
		return false
	file.close()
	return DirAccess.rename_absolute(temporary, path) == OK
