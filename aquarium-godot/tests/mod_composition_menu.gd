extends SceneTree
const Menu := preload("res://mods/ui/mod_menu.tscn")
var choices: Array = []
var operations: Array = []
var launches := 0
var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var menu := Menu.instantiate()
	menu.initial_tab = 3
	menu.translate_mod_ui = func(key: String, fallback: String) -> String:
		return "QA composition" if key == "aquarium.mod_menu.play_composition" else fallback
	menu.resolution_requested.connect(func(id, fp, decision): choices.append([id, fp, decision]))
	menu.operation_requested.connect(func(id, on): operations.append([id, on]))
	menu.composition_requested.connect(func(): launches += 1)
	var row := {"id": "choice/1", "fingerprint": "rev1", "reason": "Two replacements", "source": "",
		"decision": "", "candidates": [{"id":"one:r", "title":"Option one", "owner":"one"}],
		"compatibility": [{"id":"bridge/choose", "decision":"one:r"}]}
	var ops := [{"id":"one:r", "title":"Option one", "owner":"one", "enabled":true}]
	menu.configure_story({"active":true, "ok":false, "error":"Two replacements"}, [row], ops)
	root.add_child(menu)
	await process_frame
	var buttons: Array = menu._story_rows.find_children("*", "BaseButton", true, false)
	for btn in buttons:
		if btn.text == "QA composition":
			check(btn.disabled, "blocked launch")
		elif not btn.disabled:
			btn.pressed.emit()
	check(choices == [["choice/1","rev1","one:r"],["choice/1","rev1","vanilla"],["choice/1","rev1","patch:bridge/choose"]], "explicit conflict and vanilla decisions carry witness")
	check(operations == [["one:r",false]], "disable only the selected operation")
	row.source = "user"
	row.decision = "one:r"
	menu.configure_story({"active":true, "ok":true, "entry":"scene"}, [row], ops)
	for btn in menu._story_rows.find_children("*", "BaseButton", true, false):
		if btn.text == "QA composition" and not btn.disabled: btn.pressed.emit()
		if btn.text == "Clear my choice": btn.pressed.emit()
	check(launches == 1 and choices.back() == ["choice/1","rev1",""], "resolved launch and explicit clear")
	var launched_entries := []
	var loaded_slots := []
	menu.campaign_requested.connect(func(entry): launched_entries.append(entry))
	menu.campaign_slot_requested.connect(func(id, slot): loaded_slots.append([id, slot]))
	var native := {"id": menu.NATIVE_CAMPAIGN, "title": "Native"}
	var base := {"id":"a/c", "title":"Voyage", "entry":"a/c/intro", "expanded_id":"composed/c",
		"expanded_entry":"composed/c/intro", "active":true, "ok":true}
	var saves := [{"id":"composed/c","slot":121,"label":"AUTO 1","date":"","reason":""},
		{"id":"a/c","slot":3,"label":"3","date":"","reason":"Requires a different revision"},
		{"id":menu.NATIVE_CAMPAIGN,"slot":7,"label":"7","date":"","reason":""}]
	menu.configure_story({"active":false}, [], [], [native,base], saves)
	var picker: OptionButton = menu._story_rows.get_node("CampaignPicker")
	picker.select(1)
	picker.item_selected.emit(1)
	check(menu.get_viewport().gui_get_focus_owner() == menu._story_rows.get_node("CampaignPicker"), "campaign selection retains keyboard focus")
	for btn in menu._story_rows.find_children("*", "BaseButton", true, false):
		if btn.text == "Load 7": check(false, "unrelated save shown")
		if btn.text in ["Load 3", "Continue base campaign"]: check(btn.disabled, "unavailable slot is disabled")
		if btn.text in ["Start base campaign","Start expanded campaign","Continue expanded campaign","Load AUTO 1 (expanded campaign)"]:
			btn.pressed.emit()
	check(launched_entries == ["a/c/intro","composed/c/intro"] and loaded_slots == [["composed/c",121],["composed/c",121]],
		"base and expanded campaign starts and scoped continue/load")
	base.ok = false
	menu.configure_story({"active":false}, [], [], [native,base], saves)
	for btn in menu._story_rows.find_children("*", "BaseButton", true, false):
		if btn.text == "Start base campaign": check(not btn.disabled, "conflict does not block base")
		if btn.text == "Start expanded campaign": check(btn.disabled, "conflicted expansion cannot launch")
	menu.free()
	print("Mod composition menu: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr(label)
		failed = true
