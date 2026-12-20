extends SceneTree
## Focused synthetic gates complement detached, fresh-process SDK integration.
const Model := preload("res://mods/mod_story_composition.gd")
const Runtime := preload("res://mods/mod_runtime.gd")
const Api := preload("res://mods/mod_api.gd")
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Source := preload("res://presentation/image_source.gd")
const A := "org.example.left"
const B := "org.example.right"
const C := "org.example.bridge"
const CHAPTER := "aqu_01_01"
const ANCHOR := CHAPTER + ":c00"
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var first := _replace(A, "replace", "A", CHAPTER + ":0002")
	var second := _replace(B, "replace", "B", CHAPTER + ":0003")
	var plain := Model.resolve([first, second], [], {}, {})
	var reverse := Model.resolve([second, first], [], {}, {})
	check(not plain.ok and plain.conflicts.size() == 1 and plain.conflicts == reverse.conflicts,
		"ordering never adjudicates competing destructive changes")
	var conflict: Dictionary = plain.conflicts[0]
	var plan := {conflict.id: {"fingerprint": conflict.fingerprint, "decision": first.id}}
	var decided := Model.resolve([second, first], [], plan, {})
	check(decided.ok and decided.operations == [first], "exact user resolution wins")
	var revision := str(decided.revision)
	var editing := first.duplicate(true)
	editing.options[0].text = "Different caption"
	var textual := Model.resolve([editing, second], [], plan, {})
	check(textual.ok and textual.revision == revision, "dialogue-only edits preserve resolution and semantic revision")
	editing.options[0].target = CHAPTER + ":0003"
	check(not Model.resolve([editing, second], [], plan, {}).ok, "semantic replacement requires revalidation")
	var omitted := Model.resolve([first, second], [], {},
		{second.id: Model.signature(second)})
	check(omitted.ok and omitted.operations == [first], "disable only one operation")
	var bridge := Model.normalize_resolution(C, "pair", [first.id, second.id], second.id, {A: {}, B: {}})
	check(not bridge.is_empty() and Model.resolve([first, second], [bridge], {}, {}).operations == [second],
		"compatibility patch is an explicit exact-set resolution")
	var invalid_bridge := Model.normalize_resolution(C, "unapproved", [first.id, second.id], first.id, {A: {}})
	check(invalid_bridge.is_empty(), "bridge cannot claim an undeclared dependency")
	var competing := Model.normalize_resolution(C, "another", [first.id, second.id], first.id, {A: {}, B: {}})
	check(not Model.resolve([first, second], [bridge, competing], {}, {}).ok, "conflicting bridge decisions stay unresolved")
	check(Model.resolve([first, second], [bridge, competing], plan, {}).operations == [first],
		"user choice explicitly resolves a conflict between patches' proposals")
	var explicit_patch := {conflict.id: {"fingerprint": conflict.fingerprint,
		"decision": "patch:" + bridge.id, "patch_decision": second.id}}
	var selection := Model.resolve([first, second], [bridge, competing], explicit_patch, {})
	check(selection.ok and selection.operations == [second] and selection.conflicts[0].preference == "patch:" + bridge.id,
		"an explicit compatibility-patch choice is distinct from an automatic resolution")
	var altered_patch := bridge.duplicate(true)
	altered_patch.decision = first.id
	var dissent := Model.normalize_resolution(C, "dissent", [first.id, second.id], second.id, {A: {}, B: {}})
	check(not Model.resolve([first, second], [altered_patch, dissent], explicit_patch, {}).ok,
		"a changed selected patch cannot silently reuse an earlier explicit decision")
	var review := Model.resolve([first, second], [altered_patch], explicit_patch, {})
	check(not review.ok and review.conflicts[0].stale and review.conflicts[0].decision.is_empty(),
		"a stale user decision cannot fall through to a sole automatic patch")
	var plus := {"kind":"append_choice","chapter":CHAPTER,"anchor":ANCHOR,
		"caption":"New", "resume_option":0, "nodes":[{"type":"return","id":1}]}
	var added_a := Model.normalize_operation(A, "addition", plus, {})
	var added_c := Model.normalize_operation(C, "addition", plus, {})
	var linked := Model.resolve([added_a, second, added_c], [], {}, {})
	var linked_row: Dictionary = linked.conflicts[0]
	var keep_compatible := Model.resolve([added_a, second, added_c], [],
		{linked_row.id: {"fingerprint": linked_row.fingerprint, "decision": added_a.id}}, {})
	check(keep_compatible.ok and keep_compatible.operations == [added_a, added_c],
		"selecting an addition preserves another addition compatible with it")
	var needs := Model.normalize_operation(C, "dependency", {"kind": "redirect", "chapter": CHAPTER,
		"anchor": CHAPTER + ":0005", "target": CHAPTER + ":0006", "requires": [first.id]}, {A: {}})
	check(not Model.resolve([first, second, needs], [bridge], {}, {}).ok,
		"cannot publish a selected resolution that strands another operation")
	var other := Model.normalize_operation(B, "separate", {"kind": "redirect", "chapter": CHAPTER,
		"anchor": CHAPTER + ":0002", "target": CHAPTER + ":0004"}, {})
	check(not other.is_empty(), "detached compatible operation")
	var order_one := Model.resolve([first, other], [], {}, {})
	var order_two := Model.resolve([other, first], [], {}, {})
	check(order_one.ok and order_two.ok and order_one.revision == order_two.revision, "independent operations have one identity")

	# Indirect conflict: each change compiles in its own chapter, but
	# removing the only transfer to the edited chapter strands its route.
	var remove := Model.normalize_operation(A, "cut", {"kind": "remove_choice", "chapter": CHAPTER,
		"anchor": ANCHOR, "target": CHAPTER + ":0002"}, {})
	var child := Model.normalize_operation(B, "elsewhere", {"kind": "insert_after", "chapter": "aqu_01_02",
		"anchor": "aqu_01_02:0000", "nodes": [{"type":"line","id":1,"text":"Detour","next":1},{"type":"return","id":2}]}, {})
	var intended := Model.resolve([remove, child], [], {}, {})
	check(intended.ok and Campaigns.install_composition(intended.operations, intended.revision, _stock, "")
		.contains("unreachable"), "cross-chapter routing detects indirectly stranded content")
	check(Campaigns.requirement(Campaigns.COMPOSITION_ENTRY).is_empty(), "invalid graph never publishes a save contract")
	var extra := Model.normalize_operation(B, "extra", {"kind":"insert_after","chapter":"append",
		"anchor":"append:0000", "nodes":[{"type":"return","id":1}]}, {})
	var separate := Model.resolve([remove, extra], [], {}, {})
	check(separate.ok and Campaigns.install_composition(separate.operations, separate.revision, _stock, "").is_empty(),
		"an independent EXTRA entry is not falsely marked unreachable after a main-route edit")
	Campaigns.clear_composition()
	var loop_a := Model.normalize_operation(A, "loop", {"kind":"replace_scene","chapter":CHAPTER,
		"nodes":[{"id":1,"type":"transfer","chapter":"aqu_01_02"}]}, {})
	var loop_b := Model.normalize_operation(B, "loop", {"kind":"replace_scene","chapter":"aqu_01_02",
		"nodes":[{"id":1,"type":"transfer","chapter":CHAPTER}]}, {})
	var composed_loop := Model.resolve([loop_a, loop_b], [], {}, {})
	check(composed_loop.ok and Campaigns.install_composition(composed_loop.operations, composed_loop.revision, _stock, "")
		.contains("loop"), "cross-chapter silent transfer cycles cannot publish")
	var author_op := Model.normalize_operation(A, "anon_graph", {"kind":"append_choice","chapter":CHAPTER,
		"anchor":ANCHOR,"caption":"Inserted","resume_option":0,"nodes":[{"id":1,"type":"return"}]}, {})
	var anon := Model.resolve([author_op], [], {}, {})
	var reader := func(lang: String, chapter: String):
		var graph := _stock(lang, chapter)
		for node: Dictionary in graph.get("nodes", []):
			if node.type in ["pass", "transfer", "title"]:
				node.erase("id")
		return graph
	check(Campaigns.install_composition(anon.operations, anon.revision, reader, "").is_empty(),
		"unnamed native terminal/transfer and their incoming choice edges have safe private signatures")
	var catalog := Campaigns.Locales.new()
	check(catalog.register(A, "qaa-demo", "Synthetic", {}, {A+"/anon_graph:option": "QA inserted"}),
		"option-localization catalog")
	Campaigns.locales = catalog
	var localized := Campaigns.composed_scene("qaa-demo", Campaigns.COMPOSITION_ENTRY, reader)
	check(localized.ok and localized.nodes[0].options.back().text == "QA inserted",
		"translate authored captions on a graph containing unnamed native nodes")
	var provenance_reader := func(lang: String, chapter: String):
		var graph := reader.call(lang, chapter) as Dictionary
		if graph.get("ok", false):
			graph.nodes[0].cues = [{"c":"wait","frames":2,"audit_origin":{"script":chapter,"position":8}}]
		return graph
	var clean_reader := func(lang: String, chapter: String):
		var graph := reader.call(lang, chapter) as Dictionary
		if graph.get("ok", false):
			graph.nodes[0].cues = [{"c":"wait","frames":2}]
		return graph
	check(Campaigns.install_composition(anon.operations, anon.revision, provenance_reader, "").is_empty(),
		"fingerprint a graph with optional tracing metadata")
	var traced := Campaigns.save_requirement(Campaigns.COMPOSITION_ENTRY)
	check(Campaigns.install_composition(anon.operations, anon.revision, clean_reader, "").is_empty()
		and Campaigns.save_requirement(Campaigns.COMPOSITION_ENTRY) == traced,
		"trace provenance does not invalidate an identical executable graph")
	Campaigns.locales = null
	Campaigns.clear_composition()
	_visuals()
	print("Composition policy: %d failures" % failures)
	quit(int(failures != 0))


func _stock(_language: String, name: String) -> Dictionary:
	if name == CHAPTER:
		return {"ok":true, "name":CHAPTER, "entry":0, "nodes": [
			_node(ANCHOR, "choice", {"options":[{"text":"A","next":1},{"text":"B","next":2}]}),
			_node(CHAPTER + ":0002", "title"),
			_node(CHAPTER + ":0003", "transfer", {"scene":"aqu_01_02"})]}
	if name == "append":
		return {"ok":true,"name":name,"entry":0,"nodes":[
			_node(name+":0000","line",{"next":1,"text":"Extra"}),
			_node(name+":0001","title")]}
	if name == "aqu_01_02":
		return {"ok":true,"name":name,"entry":0,"nodes":[
			_node(name+":0000","line",{"next":1,"text":"Route"}),
			_node(name+":0001","title")]}
	return {"ok":false,"error":"Unknown test chapter."}


func _node(id: String, kind: String, extra := {}) -> Dictionary:
	var node := {"id":id,"type":kind,"cues":[],"blocked":[]}
	node.merge(extra)
	return node


func _replace(owner: String, id: String, caption: String, first_target: String) -> Dictionary:
	return Model.normalize_operation(owner, id, {"kind":"replace_choice", "chapter":CHAPTER, "anchor":ANCHOR,
		"options":[{"text":caption,"target":first_target},{"text":"Other","target":CHAPTER+":0003"}]}, {})


func _visuals() -> void:
	var folder := "user://composition-policy-%d" % OS.get_process_id()
	var installed := folder.path_join("installed")
	var image_dir := installed.path_join("visual")
	DirAccess.make_dir_recursive_absolute(image_dir)
	var asset := "original:visual/marker.png"
	var raw := image_dir.path_join("marker.png")
	_png(raw, Color.RED)
	Source.layers = [installed]
	var packages := PCKPacker.new()
	var pck := folder.path_join("synthetic.pck")
	check(packages.pck_start(pck) == OK, "start visual fixture pack")
	for values: Array in [[A, Color.BLUE], [B, Color.GREEN]]:
		var path := folder.path_join(values[0] + ".res")
		var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
		image.fill(values[1])
		check(ResourceSaver.save(ImageTexture.create_from_image(image), path) == OK, "serialize authored texture")
		var resource: String = "res://mod_content/" + values[0] + "/marker"
		var remap := FileAccess.open(folder.path_join(values[0] + ".remap"), FileAccess.WRITE)
		remap.store_string('[remap]\npath="' + resource + '.res"\n')
		remap.close()
		check(packages.add_file(resource + ".res", path) == OK
			and packages.add_file(resource + ".png.remap", folder.path_join(values[0] + ".remap")) == OK, "add author image")
	check(packages.flush() == OK and ProjectSettings.load_resource_pack(pck, false), "mount authored images")
	var left := Api.new(A, installed)
	var right := Api.new(B, installed)
	check(left.register_visual_override(asset, "marker.png", -1)
		and right.register_visual_override(asset, "marker.png", 4), "both optional offers register")
	var runtime := Runtime.new(folder.path_join("mods"), installed)
	runtime._entries = {A: {"api":left}, B: {"api":right}}
	runtime._load_order = [A, B]
	runtime._apply_visual_overrides()
	var texture := left.load_texture(asset)
	check(texture != null and texture.get_image().get_pixel(0, 0) == Color.GREEN,
		"explicit visual priority picks the later higher priority image")
	check(runtime._visual_diagnostics[A][0].result == "shadowed" and runtime._visual_diagnostics[B][0].result == "applied"
		and Image.load_from_file(raw).get_pixel(0, 0) == Color.RED, "a losing visual mod remains active and original pixels intact")


func _png(path: String, color: Color) -> void:
	var image := Image.create_empty(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(color)
	check(image.save_png(path) == OK, "write synthetic image")


func check(value: bool, reason: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL: ", reason)
