extends SceneTree
## Exercise the menu with SDK-generated synthetic messages; never translate
## an operation identifier, fingerprint or the preserved-vanilla decision.
const Catalog := preload("res://mods/mod_locale.gd")
const Menu := preload("res://mods/ui/mod_menu.tscn")
const Ui := preload("res://presentation/ui_locale.gd")
var decisions := []
var operations := []
var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Pass witnesses.json from tools/mod_sdk/pseudo_locale.py")
		quit(2)
		return
	var ledger: Variant = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var catalog := Catalog.new()
	if not (ledger is Dictionary and catalog.register("org.example.pseudo-ui", "qaa-probe", "Probe", ledger.messages, {})):
		quit(2)
		return
	for localized in [true, false]:
		Ui.select(catalog, "qaa-probe" if localized else "")
		var menu := Menu.instantiate()
		menu.translate_mod_ui = Ui.template
		menu.initial_tab = 3
		var operation := {"id":"one:r", "title":"Choice", "owner":"one", "enabled":true}
		var row := {"id":"choice/1", "fingerprint":"rev", "reason":"Incompatible story operations at the same point.",
			"source":"", "decision":"", "candidates":[{"id":"one:r", "title":"Choice", "owner":"one"}]}
		menu.configure_story({"active":true, "ok":false, "error":"Resolve the story conflicts before playing this composition."}, [row], [operation])
		menu.resolution_requested.connect(func(id, fp, decision): decisions.append([id, fp, decision]))
		menu.operation_requested.connect(func(id, on): operations.append([id, on]))
		root.add_child(menu)
		var captions := []
		for control in menu.find_children("*", "Control", true, false):
			if "text" in control: captions.append(control.text)
			if control is BaseButton and control.text == ("QA disable Choice · one" if localized else "Disable Choice · one"):
				control.pressed.emit()
			if control is BaseButton and control.text == ("QA original" if localized else "Keep the original at this point"):
				control.pressed.emit()
		for expected: String in (["QA resolve","QA conflict","QA composition"] if localized else ["Resolve the story conflicts before playing this composition.","Incompatible story operations at the same point.","Play modified story"]):
			if not captions.has(expected):
				printerr("Missing caption: ", expected)
				failed = true
		row.source = "user"
		row.decision = "vanilla"
		menu.configure_story({"active":true, "ok":true, "entry":"s"}, [row], [operation])
		for button in menu.find_children("*", "BaseButton", true, false):
			if button.text == ("QA clear" if localized else "Clear my choice"): button.pressed.emit()
		menu.free()
	if decisions != [["choice/1","rev","vanilla"], ["choice/1","rev",""], ["choice/1","rev","vanilla"], ["choice/1","rev",""]] or operations != [["one:r",false],["one:r",false]]:
		printerr("Decision did not round-trip for both locales")
		failed = true
	Ui.select(null, "")
	print("Composition synthetic locale and vanilla fallback: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
