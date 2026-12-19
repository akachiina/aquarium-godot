extends SceneTree
## The install's guarantees: a failed or stopped install is never taken for a finished one, leaves only
## whole files, is recognised as interrupted, and the next run reuses what was done; progress only grows;
## failures come as codes the interface translates.
##
## Without AQUARIUM_ORIGINAL only the quick checks run. With it (and XDG_DATA_HOME on a disposable profile,
## about 4 GB free), a real install is stopped after the first packs, inspected, resumed and finished:
##   XDG_DATA_HOME=$HOME/.cache/aquarium-recovery AQUARIUM_ORIGINAL="Original Game/Aquarium" \
##     godot --headless --path aquarium-godot --script res://tests/installer_recovery.gd

const Job := preload("res://installation/install_job.gd")
const Installer := preload("res://installation/game_installer.gd")
const FolderCheck := preload("res://installation/folder_check.gd")
const Assets := preload("res://presentation/game_assets.gd")
const StoryImporter := preload("res://installation/story_importer.gd")

const TARGET := "user://recovery_game"

var _failed := false
var _finished := false


func _initialize() -> void:
	create_timer(600.0).timeout.connect(func() -> void:
		if not _finished:
			printerr("installer_recovery: checks did not finish")
			quit(1))
	await _quick()
	var original := OS.get_environment("AQUARIUM_ORIGINAL")
	if original.is_empty():
		print("installer_recovery: full run skipped (set AQUARIUM_ORIGINAL)")
	else:
		await _full(original)
	_finished = true
	print("installer_recovery: ", "FAILED" if _failed else "ok")
	quit(1 if _failed else 0)


func _quick() -> void:
	var tree := "content://com.android.externalstorage.documents/tree/primary%3ADownload%2FAQUARIUM"
	_check(Installer.source_file(tree, "Aquarium.exe") == tree + "#Aquarium.exe",
		"a folder selected by Android SAF resolves a child by fragment")
	_check(Installer.source_file(tree, "System-en.pac") == tree + "#System-en.pac",
		"pack names retain their on-disk casing")
	_check(Installer.source_file(tree + "#", "Voice.pac") == tree + "#Voice.pac"
		and Installer.source_file(tree + "#disc", "Voice.pac") == tree + "#disc/Voice.pac",
		"an existing fragment is not escaped or duplicated")
	for source: String in ["/games/AQUARIUM", "C:/Games/AQUARIUM", "games/AQUARIUM"]:
		_check(Installer.source_file(source, "System.pac") == source + "/System.pac",
			"desktop source paths still use normal path joining")
	var base := ProjectSettings.globalize_path("user://recovery_quick")
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(base.path_join("source"))
	var job := Job.new()
	var result := await _run(job, base.path_join("nowhere"), base.path_join("game"))
	_check(not result.ok and result.code == "source", "a missing folder fails as 'source' (%s)" % result.code)
	FileAccess.open(base.path_join("source/Aquarium.exe"), FileAccess.WRITE).close()
	result = await _run(job, base.path_join("source"), base.path_join("game"))
	_check(not result.ok and result.code == "missing" and result.error == "System.pac", "without a manual, the first missing pack is named (%s %s)" % [result.code, result.error])
	_write_fixture(base.path_join("source/System.pac"), "Not a PAC archive")
	result = await _run(job, base.path_join("source"), base.path_join("game"))
	_check(not result.ok and result.code == "corrupt" and result.error == "System.pac", "without a manual, a nonempty corrupt PAC still fails (%s %s)" % [result.code, result.error])
	_check(not Installer.is_installed(base.path_join("game")), "a failed install is not installed")
	_check(not Installer.was_interrupted(base.path_join("game")), "nothing was started, so nothing was interrupted")
	DirAccess.make_dir_recursive_absolute(base.path_join("game/.installed"))
	FileAccess.open(base.path_join("game/.installed/System"), FileAccess.WRITE).close()
	_check(Installer.was_interrupted(base.path_join("game")), "a receipt without a manifest is an interrupted install")
	var source := base.path_join("source")
	var target := base.path_join("game")
	for pack: String in Installer.PACKS:
		_write_fixture(source.path_join(pack + ".pac"), "nonempty check fixture")
	var remaining := FolderCheck.MARGIN + 1
	_check(FolderCheck.check(source, remaining).state == "no_space", "fresh install still checks the size estimate")
	var resume := FolderCheck.check(source, remaining, target)
	_check(resume.state == "ok" and not resume.has("need") and resume.have == remaining,
		"a packed total does not block resume; the worker validates the remaining size")
	DirAccess.remove_absolute(source.path_join("Voice.pac"))
	_check(FolderCheck.check(source, remaining, target).state == "missing_pac", "resume still needs the original files")
	_check_discard_prepared()
	await _check_graph_retirement()
	# progress never goes back and only the manifest makes it whole
	job.report("unpack", "a", 0.5)
	job.report("unpack", "a", 0.2)
	job.report("unpack", "a", 1.0)
	_check(job.snapshot().fraction == 0.99, "progress only grows and stops short of 1 before the end (%f)" % job.snapshot().fraction)
	_check(Installer.ORDER.size() == Installer.PACKS.size() and Installer.ORDER.all(func(p: String) -> bool: return p in Installer.PACKS), "the extraction order covers every pack")
	_check(Installer.ORDER.slice(0, 2) == ["System", "System-en"], "the message window and fonts come first")
	_write_fixture(source.path_join("Voice.pac"), "nonempty check fixture")
	var ready := base.path_join("ready")
	_check_ready_install(ready)
	await _check_repair_picker(source, ready)
	_remove_tree(base)


func _check_ready_install(target: String) -> void:
	for pack: String in Installer.PACKS:
		DirAccess.make_dir_recursive_absolute(target.path_join(pack.to_lower()))
	for relative_path: String in Assets.PATHS.values():
		var path := target.path_join(relative_path)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		_write_fixture(path, "fixture")
	var marker := target.path_join("manifest.json")
	_check(not Installer.is_installed(target), "the extracted files alone do not mark an install as ready")
	_write_fixture(marker, JSON.stringify({"version": Installer.VERSION + 1}))
	_check(not Installer.is_installed(target), "an unsupported manifest version is rejected")
	_write_fixture(marker, JSON.stringify({"version": Installer.VERSION}))
	_check(Installer.is_installed(target), "a complete install without a manual is recognised")
	var manual := target.path_join("manual/readme.txt")
	DirAccess.make_dir_recursive_absolute(manual.get_base_dir())
	_write_fixture(manual, "Already installed")
	_check(Installer.is_installed(target), "an older install with a manual is still recognised")
	var result := Installer.new().install(target.path_join("missing_original"), target)
	_check(result.is_empty() and FileAccess.get_file_as_string(manual) == "Already installed", "an older install needs no source or changes to its manual")
	DirAccess.remove_absolute(target.path_join("bgm"))
	_check(not Installer.is_installed(target), "a missing pack directory is rejected")
	DirAccess.make_dir_recursive_absolute(target.path_join("bgm"))
	var atlas := target.path_join(Assets.PATHS["title.buttons"])
	DirAccess.remove_absolute(atlas)
	_check(not Installer.is_installed(target), "a missing title asset is rejected")
	_write_fixture(atlas, "fixture")


## Selecting a folder clears the visible warning, not the request to repair the installation.
func _check_repair_picker(source: String, target: String) -> void:
	_check(Installer.is_installed(target), "repair starts with a ready marker")
	var port := SubViewport.new()
	port.size = Vector2i(1920, 1080)
	root.add_child(port)
	var screen: Control = load("res://installation/install_screen.tscn").instantiate()
	screen.animate = false
	screen.setup(target, "Could not open the title assets.", "en", "", true)
	port.add_child(screen)
	await process_frame
	var picker: FileDialog = screen.get_node("%FolderPicker")
	picker.dir_selected.emit(source)
	screen.get("_install").pressed.emit()
	var job: RefCounted = screen.get("_job")
	while job.running():
		await process_frame
	var result: Dictionary = job.snapshot()
	_check(not result.ok and result.code == "corrupt" and result.error == "System.pac",
		"repair checks the selected PAC instead of accepting the existing marker")
	_check(Installer.is_installed(target), "a failed repair preflight leaves the existing marker intact")
	port.queue_free()
	await process_frame


## Retiring the converted graphs removes the folder with its stamp and tolerates a folder left by an
## interrupted earlier retirement. A scratch folder keeps the profile's own story data untouched.
func _check_discard_prepared() -> void:
	var folder := "user://recovery_quick/story"
	var retired := folder + ".retired"
	DirAccess.make_dir_recursive_absolute(folder)
	DirAccess.make_dir_recursive_absolute(retired.path_join("left"))
	_write_fixture(folder.path_join("aqu_01_01_en.json"), "{}")
	_write_fixture(folder.path_join("prepared"), "0")
	_write_fixture(retired.path_join("left/aqu_01_01_jp.json"), "{}")
	_check(StoryImporter.discard_prepared(folder), "converted graphs can be retired")
	_check(not DirAccess.dir_exists_absolute(folder) and not DirAccess.dir_exists_absolute(retired),
		"no graph, stamp or retired folder remains")
	_check(StoryImporter.discard_prepared(folder), "retiring nothing succeeds")


## The installer retires converted graphs before it extracts any pack again, and only then. Synthetic packs
## with one file each reach the title stage, which fails without the original title sheet; the graphs are
## stand-in files, so these checks need neither the game nor a converted script.
func _check_graph_retirement() -> void:
	var story := StoryImporter.DIRECTORY
	if DirAccess.dir_exists_absolute(story):
		_check(false, "the graph retirement checks need a fresh profile")
		return
	var base := ProjectSettings.globalize_path("user://recovery_graphs")
	var source := base.path_join("source")
	var target := base.path_join("game")
	_remove_tree(base)
	DirAccess.make_dir_recursive_absolute(source)
	FileAccess.open(source.path_join("Aquarium.exe"), FileAccess.WRITE).close()
	for pack: String in Installer.PACKS:
		_write_pac(source.path_join(pack + ".pac"), {"%s.txt" % pack.to_lower(): pack.to_utf8_buffer()})
	var job := Job.new()
	var graph := story.path_join("aqu_01_01_en.json")
	var movie := target.path_join("movie/movie.txt")

	_place_graphs()
	var result := await _run(job, source, target)
	_check(result.code == "title" and FileAccess.file_exists(movie), "the synthetic install extracts every pack (%s)" % result.code)
	_check(not FileAccess.file_exists(graph) and not StoryImporter.prepared(), "extracting packs retires earlier graphs")

	_place_graphs()
	var stamp_time := FileAccess.get_modified_time(graph)
	result = await _run(job, source, target)
	_check(result.code == "title" and FileAccess.file_exists(graph) and StoryImporter.prepared()
		and FileAccess.get_modified_time(graph) == stamp_time, "an intact resume keeps the graphs (%s)" % result.code)

	result = await _run(job, source, target, true)
	_check(result.code == "title" and not FileAccess.file_exists(graph), "a title repair retires the graphs")

	# Stopped before the first pack: the graphs are already gone, and the resume cannot bring old ones back.
	_place_graphs()
	DirAccess.remove_absolute(movie)
	var stop := StopAtFirstPack.new()
	Installer.new().install(source, target, Callable(), false, stop)
	_check(stop.code == "cancelled" and not FileAccess.file_exists(graph), "a stopped re-extraction leaves no old graph (%s)" % stop.code)
	result = await _run(job, source, target)
	_check(result.code == "title" and FileAccess.file_exists(movie) and not FileAccess.file_exists(graph),
		"the restarted install restores the movie and still has no old graph")

	# A pack that fails mid-extraction: the graphs were retired before anything changed on disk.
	_place_graphs()
	DirAccess.remove_absolute(movie)
	_write_pac(source.path_join("Movie.pac"), {"movie.txt": "Movie".to_utf8_buffer()}, true)
	result = await _run(job, source, target)
	_check(result.code == "extract" and not FileAccess.file_exists(graph) and not Installer.is_installed(target),
		"a failed re-extraction leaves no old graph and no install marker (%s)" % result.code)

	# A corrupt index is found before anything changes, so the graphs stay.
	_place_graphs()
	_write_fixture(source.path_join("Movie.pac"), "Not a PAC archive")
	result = await _run(job, source, target)
	_check(result.code == "corrupt" and FileAccess.file_exists(graph), "a preflight failure leaves the graphs (%s)" % result.code)
	StoryImporter.discard_prepared()
	_remove_tree(base)


## Answers the installer's progress calls and stops it at its first pack.
class StopAtFirstPack:
	var code := ""

	func stopped() -> bool:
		return true

	func report(_stage: String, _detail: String, _fraction: float) -> void:
		pass

	func pack_ready(_pack: String) -> void:
		pass

	func fail(failure: String, _detail: String) -> void:
		code = failure


func _place_graphs() -> void:
	DirAccess.make_dir_recursive_absolute(StoryImporter.DIRECTORY)
	_write_fixture(StoryImporter.DIRECTORY.path_join("aqu_01_01_en.json"), "{}")
	_write_fixture(StoryImporter.STAMP, str(preload("res://story/story_graph_data.gd").VERSION))


## A PACv7 archive with stored entries. The index uses the identity Huffman tree (every byte is its own
## eight-bit code), inverted as the reader expects. `broken` stores data that cannot be unpacked.
static func _write_pac(path: String, files: Dictionary, broken := false) -> void:
	var body := PackedByteArray()
	var index := PackedByteArray()
	for name: String in files:
		var data: PackedByteArray = files[name]
		var entry := PackedByteArray()
		entry.resize(0x4C)
		entry.fill(0)
		var raw := name.to_utf8_buffer()
		for i in raw.size():
			entry[i] = raw[i]
		entry.encode_u32(0x40, 12 + body.size())
		entry.encode_u32(0x44, data.size() + (1 if broken else 0))
		entry.encode_u32(0x48, data.size())
		index.append_array(entry)
		body.append_array(data)
	var bits: Array[int] = []
	_tree_bits(bits, 0, 0)
	for value in index:
		for shift in range(7, -1, -1):
			bits.append((value >> shift) & 1)
	var encoded := PackedByteArray()
	encoded.resize((bits.size() + 7) / 8)
	encoded.fill(0)
	for i in bits.size():
		if bits[i] != 0:
			encoded[i / 8] |= 0x80 >> (i % 8)
	for i in encoded.size():
		encoded[i] = (~encoded[i]) & 0xFF
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer("PACv".to_ascii_buffer())
	file.store_32(files.size())
	file.store_32(7)
	file.store_buffer(body)
	file.store_buffer(encoded)
	file.store_32(encoded.size())
	file.close()


static func _tree_bits(bits: Array[int], prefix: int, depth: int) -> void:
	if depth == 8:
		bits.append(0)
		for shift in range(7, -1, -1):
			bits.append((prefix >> shift) & 1)
		return
	bits.append(1)
	_tree_bits(bits, prefix << 1, depth + 1)
	_tree_bits(bits, (prefix << 1) | 1, depth + 1)


## A graph built while a movie was missing kept a blocked node after the movie came back, because its
## script hash had not changed. A repair that extracts the pack again must rebuild it.
func _check_graph_dependencies(job: Job, original: String, target: String) -> void:
	var scene := "aqu_01_03"
	var movie := target.path_join("movie/cg03movie.wmv")
	if not FileAccess.file_exists(movie):
		_check(false, "the reference install has the movie used by the graph check")
		return
	var blocked := func(manifest: Dictionary) -> int:
		return manifest.nodes.filter(func(node: Dictionary) -> bool: return not node.blocked.is_empty()).size()
	var fresh: Dictionary = StoryImporter.build_scene(target, "en", scene)
	_check(fresh.ok, "the scene converts from the complete install")
	DirAccess.remove_absolute(movie)
	DirAccess.remove_absolute(StoryImporter.manifest_path("en", scene))
	var stale: Dictionary = StoryImporter.ensure(target, "en", scene)
	_check(stale.ok and blocked.call(stale.manifest) > blocked.call(fresh.manifest),
		"without the movie the cached graph has a blocked node")
	var done: Dictionary = await _run(job, original, target, true)
	_check(done.ok and FileAccess.file_exists(movie), "repair restores the movie (%s)" % done.get("code", ""))
	var again: Dictionary = StoryImporter.ensure(target, "en", scene)
	_check(again.ok and blocked.call(again.manifest) == blocked.call(fresh.manifest),
		"repair rebuilt the graph from the restored movie")
	var ids := func(manifest: Dictionary) -> Array:
		return manifest.nodes.map(func(node: Dictionary) -> String: return str(node.get("id", "")))
	_check(again.ok and again.manifest.entry == fresh.manifest.entry and ids.call(again.manifest) == ids.call(fresh.manifest),
		"the rebuilt graph keeps its entry and every line and choice ID")


static func _write_fixture(path: String, content: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(content)
	file.close()


func _full(original: String) -> void:
	var target := ProjectSettings.globalize_path(TARGET)
	_remove_tree(target)
	var job := Job.new()
	var started := Time.get_ticks_msec()
	_check(job.start(original, target), "the install starts")
	var fractions: Array[float] = []
	var ready_order: Array = []
	while not job.finished():
		var now := job.snapshot()
		fractions.append(now.fraction)
		for pack: String in now.ready:
			if pack not in ready_order:
				ready_order.append(pack)
		if ready_order.size() >= 3:
			job.stop()
		await process_frame
	job.collect()
	var stopped := job.snapshot()
	print("stopped after %d ms at %.3f with %s" % [Time.get_ticks_msec() - started, stopped.fraction, ready_order])
	_check(not stopped.ok and stopped.code == "cancelled", "stopping ends as cancelled (%s)" % stopped.code)
	_check(ready_order == Installer.ORDER.slice(0, ready_order.size()), "packs become usable in the extraction order")
	_check(_monotonic(fractions), "progress never went back")
	_check(not Installer.is_installed(target), "a stopped install is not installed")
	_check(Installer.was_interrupted(target), "a stopped install is recognised as interrupted")
	_check(_partials(target).is_empty(), "a stop leaves no half-written file: %s" % [_partials(target)])
	for pack: String in ready_order:
		_check(FileAccess.file_exists(target.path_join(".installed/" + pack)), "a finished pack has its receipt: " + pack)
	var probe := target.path_join("system").path_join(DirAccess.get_files_at(target.path_join("system"))[0])
	var probe_time := FileAccess.get_modified_time(probe)

	# resume
	fractions.clear()
	started = Time.get_ticks_msec()
	_check(job.start(original, target), "the install starts again")
	while not job.finished():
		fractions.append(job.snapshot().fraction)
		await process_frame
	job.collect()
	var done := job.snapshot()
	print("resumed and finished in %d ms" % [Time.get_ticks_msec() - started])
	_check(done.ok and done.fraction == 1.0 and done.stage == "done", "the resumed install finishes (%s %s)" % [done.code, done.message])
	_check(_monotonic(fractions), "progress never went back on resume")
	_check(FileAccess.get_modified_time(probe) == probe_time, "a finished pack is reused, not extracted again")
	_check(Installer.is_installed(target) and not Installer.was_interrupted(target), "installed, and no longer interrupted")
	_check(not DirAccess.dir_exists_absolute(target.path_join("manual")), "new installs do not copy the manual")
	_check(_partials(target).is_empty(), "no half-written file is left")
	_check(done.ready.size() == Installer.PACKS.size(), "every pack was announced")
	var logo := target.path_join(Assets.PATHS["title.logo"])
	var original_logo := FileAccess.get_file_as_bytes(logo)
	var invalid_logo := original_logo.duplicate()
	invalid_logo[0] ^= 0xFF
	var file := FileAccess.open(logo, FileAccess.WRITE)
	file.store_buffer(invalid_logo)
	file.close()
	_check(Installer.is_installed(target), "the same-size corrupt logo appears installed")
	done = await _run(job, original, target, true)
	_check(done.ok and FileAccess.get_file_as_bytes(logo) == original_logo,
		"repair restores a corrupt title image despite a matching pack receipt")
	await _check_graph_dependencies(job, original, target)
	_remove_tree(target)
	await _close_while_installing(original, target)


## Closing the window during an install: the screen keeps drawing (no frame waits on the thread), the
## install stops at the next file and the program ends only then, leaving an interrupted install.
func _close_while_installing(original: String, target: String) -> void:
	var port := SubViewport.new()
	port.size = Vector2i(1920, 1080)
	root.add_child(port)
	var screen: Control = load("res://installation/install_screen.tscn").instantiate()
	screen.animate = false
	screen.setup(target, "", "en")
	var asked := [false]
	screen.quit_program = func() -> void: asked[0] = true
	port.add_child(screen)
	await process_frame
	screen.get_node("%FolderPicker").dir_selected.emit(original)
	screen.get("_install").pressed.emit()
	var job: RefCounted = screen.get("_job")
	while job.snapshot().fraction < 0.05:
		await process_frame
	screen.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	_check(not asked[0] and screen.get("_mode") == "stopping", "closing first stops the install")
	var longest := 0
	var last := Time.get_ticks_msec()
	var deadline := last + 60000
	while not asked[0] and Time.get_ticks_msec() < deadline:
		await process_frame
		var now := Time.get_ticks_msec()
		longest = maxi(longest, now - last)
		last = now
	print("closed during install: longest frame %d ms" % longest)
	_check(asked[0], "the program ends once the install has stopped")
	_check(longest < 250, "no frame waited on the install (%d ms)" % longest)
	_check(Installer.was_interrupted(target) and not Installer.is_installed(target), "the closed install is interrupted, not installed")
	_check(_partials(target).is_empty(), "closing leaves no half-written file")
	port.free()
	_remove_tree(target)


func _run(job: Job, source: String, target: String, repair := false) -> Dictionary:
	if not job.start(source, target, repair):
		return {"ok": false, "code": "thread"}
	while not job.finished():
		await process_frame
	job.collect()
	return job.snapshot()


static func _monotonic(values: Array[float]) -> bool:
	for i in range(1, values.size()):
		if values[i] < values[i - 1]:
			return false
	return true


static func _partials(directory: String) -> Array:
	var found := []
	if not DirAccess.dir_exists_absolute(directory):
		return found
	for file: String in DirAccess.get_files_at(directory):
		if file.ends_with(".partial"):
			found.append(directory.path_join(file))
	for child: String in DirAccess.get_directories_at(directory):
		found.append_array(_partials(directory.path_join(child)))
	return found


## Removes a test folder, hidden entries (.installed) included.
static func _remove_tree(directory: String) -> void:
	var dir := DirAccess.open(directory)
	if dir == null:
		return
	dir.include_hidden = true
	for file: String in dir.get_files():
		DirAccess.remove_absolute(directory.path_join(file))
	for child: String in dir.get_directories():
		_remove_tree(directory.path_join(child))
	DirAccess.remove_absolute(directory)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed = true
		print("FAIL ", what)
