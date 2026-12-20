extends RefCounted
## What the BONUS modes list, read from the original's tables and shared by all of them: the CG groups
## (cgmode.dat over visual.dat), the music (musicmode.dat over bgm.dat) and the events (event.dat). It holds no
## state of the player: whether an entry is open is asked of the global progress (story_progress.gd).
##
## A CG flag is the row of visual.dat (806 of them),
## a BGM flag the row of bgm.dat (18), an event flag the row of event.dat (46).

const UiLocale := preload("res://presentation/ui_locale.gd")
const Table := preload("res://config/button_table.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const ImageSource := preload("res://presentation/image_source.gd")

const GROUP_FIRST_COLUMN := 2 # the two columns before the CG rows of a group are `0, -1`
const EVENT_SCRIPT_COLUMN := 4
const EVENT_TITLE_COLUMN := 1
const EVENT_TYPE_COLUMN := 0

## An event's script, as the language's event.dat names it and as the install has it.
enum Resolution { OK, CASE, SUBSTITUTED, MISSING }

var language := ""
## [{index, entries: [{flag, base, overlay, x, y, thumbnail, image}]}]; `image` is false when the picture is not in
## the original's data at all (the entry can then never be shown).
var groups: Array[Dictionary] = []
## [{bgm, file, title, loop}] in the order the screen lists them.
var tracks: Array[Dictionary] = []
## [{index, title, type, script, status, named}]; `script` is the installed id ("" when none) and `named` the name
## this language's event.dat gave.
var events: Array[Dictionary] = []

var _root := ""


static func open(root: String, lang: String) -> RefCounted:
	var catalog: RefCounted = load("res://extra/extra_catalog.gd").new()
	return catalog if catalog._read(root, lang) else null


func _read(root: String, lang: String) -> bool:
	_root = root
	language = lang
	var grid: Dictionary = Table.new().load_table(root.path_join("config/cgmode.dat"))
	var visual: Dictionary = Table.new().load_table(root.path_join("config/visual.dat"))
	var order: Dictionary = Table.new().load_table(root.path_join("config/musicmode.dat"))
	var bgm: Dictionary = Table.new().load_table(Localized.table(root, lang, "bgm.dat"))
	var event_table: Dictionary = Table.new().load_table(Localized.table(root, lang, "event.dat"))
	for table: Dictionary in [grid, visual, order, bgm, event_table]:
		if not table.get("ok", false):
			return false
	_read_groups(grid.rows, visual.rows)
	for row: Array in order.rows:
		var index := int(row[1])
		if index < 0 or index >= bgm.rows.size():
			return false
		tracks.append({"bgm": index, "file": str(bgm.rows[index][0]), "title": UiLocale.text("music.track.%d.title" % index, str(bgm.rows[index][1])),
			"loop": int(bgm.rows[index][2]), "volume": int(bgm.rows[index][3])})
	return _read_events(event_table.rows, root)


func _read_groups(grid_rows: Array, visual_rows: Array) -> void:
	for group in grid_rows.size():
		var entries: Array[Dictionary] = []
		for flag in grid_rows[group].slice(GROUP_FIRST_COLUMN):
			if int(flag) < 0 or int(flag) >= visual_rows.size():
				continue
			var row: Array = visual_rows[int(flag)]
			var base := str(row[8])
			var overlay := str(row[9])
			entries.append({"flag": int(flag), "base": base, "overlay": overlay, "x": int(row[10]), "y": int(row[11]),
				"thumbnail": thumbnail_of(base, overlay),
				"image": _has_visual(base) and (overlay.is_empty() or _has_visual(overlay))})
		groups.append({"index": group, "entries": entries})


## The thumbnail of a CG, by logical name, or "": `t_` plus the name of its top layer, or the same with the `z` prefix
## the originals use for the second set of thumbnails. Not every CG has one (see the plan's section 1.2).
func thumbnail_of(base: String, overlay: String) -> String:
	var top := (overlay if not overlay.is_empty() else base).get_basename().to_lower()
	for name: String in ["thumbnail/t_" + top, "thumbnail/t_z" + top]:
		if ImageSource.has(name):
			return name
	return ""


func _has_visual(file: String) -> bool:
	return ImageSource.has("visual/" + file.to_lower()) or ImageSource.has("system/" + file.to_lower())


## The events of this language. The script is resolved against the install: names differ in case (`aqu_02_14B`) or
## are the other language's (the English table names `aqu_04_01` where the Japanese one names `mar_01_01`).
func _read_events(rows: Array, root: String) -> bool:
	var own: Dictionary = Table.new().load_table(root.path_join("config/event.dat"))
	if not own.get("ok", false):
		return false
	for index in rows.size():
		var named := str(rows[index][EVENT_SCRIPT_COLUMN]).get_basename()
		var script := _installed(named)
		var status := Resolution.OK if script == named else Resolution.CASE
		if script.is_empty() and index < own.rows.size():
			script = _installed(str(own.rows[index][EVENT_SCRIPT_COLUMN]).get_basename())
			status = Resolution.SUBSTITUTED
		if script.is_empty():
			status = Resolution.MISSING
		events.append({"index": index, "title": UiLocale.text("gallery.event.%d.title" % index, str(rows[index][EVENT_TITLE_COLUMN])),
			"type": int(rows[index][EVENT_TYPE_COLUMN]), "script": script, "status": status, "named": named})
	return true


## The installed script id for `name`, whatever its case, or "".
func _installed(name: String) -> String:
	if name.is_empty():
		return ""
	var wanted := name.to_lower()
	for file: String in DirAccess.get_files_at(_root.path_join("script")):
		if file.to_lower() == wanted + ".bin":
			return file.get_basename()
	return ""


func group_open(progress: RefCounted, group: int) -> bool:
	return groups[group].entries.any(func(entry: Dictionary) -> bool: return progress.cg_unlocked(entry.flag))


## The entries of a group the player can look at, in the group's order (what viewing a group steps through).
func open_entries(progress: RefCounted, group: int) -> Array[Dictionary]:
	var shown: Array[Dictionary] = []
	for entry: Dictionary in groups[group].entries:
		if progress.cg_unlocked(entry.flag):
			shown.append(entry)
	return shown


func track_open(progress: RefCounted, track: int) -> bool:
	return progress.bgm_unlocked(tracks[track].bgm)


func event_open(progress: RefCounted, event: int) -> bool:
	return progress.event_seen(events[event].index)


## [open, total] by mode. Only what can ever be shown counts: a CG whose picture is absent from the data, or an
## event with no script, is left out of the total.
func completion(progress: RefCounted) -> Dictionary:
	var cg := [0, 0]
	for entry: Dictionary in _showable():
		cg[1] += 1
		cg[0] += int(progress.cg_unlocked(entry.flag))
	var music := [0, tracks.size()]
	for track in tracks.size():
		music[0] += int(track_open(progress, track))
	var played := [0, 0]
	for event: Dictionary in events:
		if event.status != Resolution.MISSING:
			played[1] += 1
			played[0] += int(progress.event_seen(event.index))
	return {"cg": cg, "music": music, "event": played}


func _showable() -> Array[Dictionary]:
	var all: Array[Dictionary] = []
	for group: Dictionary in groups:
		for entry: Dictionary in group.entries:
			if entry.image:
				all.append(entry)
	return all
