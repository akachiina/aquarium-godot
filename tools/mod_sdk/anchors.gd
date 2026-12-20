extends SceneTree
## Inspect stable narrative endpoints from a local licensed installation.
## Emits only structure and IDs, never the dialogue or choice captions.
const Library := preload("res://story/story_library.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 4 or args[1] not in ["jp", "en"]:
		_fail("Usage: -- INSTALL_DIR jp|en NEW_OUTPUT.json CHAPTER [CHAPTER …]")
		return
	var destination := args[2]
	if not destination.is_absolute_path() or FileAccess.file_exists(destination) or not destination.ends_with(".json"):
		_fail("Pass a new absolute .json destination.")
		return
	Library.game_root = args[0]
	var report := {"locale": args[1], "chapters": []}
	for chapter: String in args.slice(3):
		if not chapter.is_valid_ascii_identifier() or not (chapter.begins_with("aqu_") or chapter == "append"):
			_fail("Invalid stock chapter ID: " + chapter)
			return
		var graph := Library.read(args[1], chapter)
		if not graph.ok:
			_fail(graph.error)
			return
		report.chapters.append({"chapter": chapter, "anchors": anchors(graph)})
	var out := FileAccess.open(destination, FileAccess.WRITE)
	if out == null or not out.store_string(JSON.stringify(report, "\t") + "\n"):
		_fail("Could not save the anchor catalog.")
		return
	out.close()
	print("AQUARIUM_MOD_ANCHORS_OK")
	quit()

static func anchors(graph: Dictionary) -> Array[Dictionary]:
	var output: Array[Dictionary] = []
	for node: Dictionary in graph.nodes:
		if node.type == "line":
			output.append({"beat": node.id, "kind": "after_line"})
		elif node.type == "choice":
			output.append({"beat": node.id, "kind": "choice", "options": node.options.size()})
	return output

func _fail(error: String) -> void:
	printerr(error)
	quit(1)
