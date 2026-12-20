extends SceneTree
## Isolated native-runner regression for compiling structural operations.
const Graph := preload("res://mods/mod_graph_patch.gd")
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
var failures := 0
var active := {}

func _initialize() -> void:
	test(Campaigns.register("org.example.graph", "composed", "Fixture", "dock", {"dock":[{"id":0,"type":"title"}]}), "native save requirement registered")
	var graph := {"ok":true, "name":"dock", "entry":0, "nodes":[
		{"id":"dock:c00", "type":"choice", "blocked":[], "cues":[], "options":[{"text":"Left","next":1},{"text":"Right","next":2}]},
		_line("dock:0001"), _line("dock:0002"), {"id":"dock:0003","type":"title","cues":[],"blocked":[]}]}
	var a := _op("a","append_choice","dock:c00",{"caption":"A","resume_option":0,"nodes":_body("A")})
	var b := _op("b","append_choice","dock:c00",{"caption":"B","resume_option":1,"nodes":_body("B")})
	var pre := _op("a","insert_before","dock:c00",{"nodes":_body("Prelude")})
	var post := _op("b","insert_after","dock:0001",{"nodes":_body("After B")})
	var post2 := _op("c","insert_after","dock:0001",{"nodes":_body("After C")})
	var ops := [a,b,pre,post,post2]
	active = _apply(graph, ops)
	test(active.ok and graph.nodes.size() == 4 and graph.entry == 0 and graph.nodes[0].options.size() == 2, "nonmutating composition")
	if active.ok:
		for language in ["jp","en"]:
			var runner := Runner.new(language, _load_scene)
			test(runner.start(active.name).line.text == "Prelude","entry insertion")
			test(runner.advance().choice.options.map(func(o): return o.text) == ["Left","Right","A","B"],"append keeps vanilla ordinals")
			test(runner.choose(2).line.id == "a/append_choice:0017","stable operation-local ID")
			var mark := runner.snapshot(true)
			var restored := Runner.new(language, _load_scene)
			test(restored.restore(mark),"restores by native replay")
			test(restored.advance().line.id == "dock:0001","resume original option")
			test(restored.advance().line.text == "After B" and restored.advance().line.text == "After C","successive ordered insertions")
		test(active == _apply(graph,ops), "repeatable result")
	var redirect := _op("a","redirect","dock:c00",{"option":1,"target":"dock:0001"})
	test(_apply(graph,[redirect]).nodes[0].options[1].next == 1,"redirect a single option")
	var replace := _op("a","replace_choice","dock:c00",{"options":[{"text":"No","target":"dock:0002"},{"text":"Yes","target":"dock:0001"}]})
	test(_apply(graph,[replace]).nodes[0].options[0].next == 2,"stable-target replacement")
	var remove := _op("a","remove_choice","dock:c00",{"target":"dock:0002"})
	test(_apply(graph,[remove]).nodes[0].type == "pass","remove choice without reindexing")
	var cond := _op("a","condition","dock:0001",{"choice":"dock:c00","option":0,"yes":"dock:0002","no":"dock:0003"})
	test(_apply(graph,[cond]).ok and not _apply(graph,[cond,remove]).ok,"invalidated referenced choice rejected")
	cond.option = 1
	test(not _apply(graph,[cond]).ok,"a selected option cannot be tested on a disjoint route")
	cond.erase("choice")
	cond.erase("option")
	cond.merge({"key":"score","value":4})
	test(_apply(graph,[cond]).nodes.back().key == "a/score", "state namespaced to owning mod")
	var state_insert := _op("a","insert_before","dock:0001",{"nodes":[{"type":"set_state","id":7,"key":"score","value":4,"next":1},{"type":"return","id":8}]})
	active = _apply(graph,[state_insert,cond])
	if active.ok:
		var runner := Runner.new("en", _load_scene)
		runner.start(active.name)
		test(runner.choose(0).line.id == "dock:0001" and runner.advance().line.id == "dock:0002" and runner.snapshot(true).flags == {"a/score":4}, "state condition executes on native runner")
	else:
		test(false,"state condition composes")
	var updated := _op("b","condition","a/condition:gate",
		{"key":"other_state","value":false,"yes":"dock:0002","no":"dock:0003"})
	var rewired := _op("c","redirect","a/condition:gate",{"edge":"no","target":"dock:0002"})
	var amended := _apply(graph,[state_insert,cond,updated,rewired])
	test(amended.ok and amended.nodes.back().id == "a/condition:gate"
		and amended.nodes.back().key == "b/other_state" and amended.nodes.back().no == 2,
		"later operations can replace a named condition or redirect one branch without changing the beat ID")
	var stacked := _op("b","insert_before","a/append_choice:0017",{"nodes":_body("integration")})
	test(_apply(graph,[a,stacked]).ok,"cross-mod beat reference")
	test(not _apply(graph,[stacked,a]).ok,"unavailable beat rejected")
	redirect.target = "dock:c00"
	test(not _apply(graph,[redirect]).ok,"cycle rejected")
	redirect.target = "dock:0001"
	test(not _apply(graph,[post,_op("z","redirect","dock:0001",{"target":"dock:0003"})]).ok,"indirectly disconnected operation rejected")
	var replace_scene := _op("c","replace_scene","",{"nodes":[{"id":1,"type":"line","text":"New","next":1},{"id":2,"type":"title"}]})
	test(_apply(graph,[replace_scene]).nodes[0].id == "c/replace_scene:0001","replace chapter by external graph")
	print("Mod graph compiler: %d failures" % failures)
	quit(int(failures != 0))

func _op(owner: String, kind: String, anchor: String, fields: Dictionary) -> Dictionary:
	var op := {"id":owner + "/" + kind, "owner":owner, "kind":kind, "chapter":"dock", "anchor":anchor}
	op.merge(fields)
	return op

func _apply(graph: Dictionary, operations: Array) -> Dictionary:
	return Graph.apply_scene(graph,operations,"org.example.graph/composed",_compile)

func _compile(owner: String, chapter: String, nodes: Array, inline: bool) -> Array:
	return Campaigns._compile(nodes,owner,chapter,{chapter:nodes},{"root":""},inline)

func _body(caption: String) -> Array:
	return [{"id":17,"type":"line","text":caption,"next":1},{"id":41,"type":"return"}]

func _line(id: String) -> Dictionary:
	return {"id":id,"type":"line","text":id,"next":3,"cues":[],"blocked":[],"after":[]}

func _load_scene(_language: String, _name: String) -> Dictionary:
	return active

func test(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL: ",label)
		failures += 1
