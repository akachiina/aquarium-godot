extends SceneTree
## No installation or proprietary assets required. Exercise the actual host
## wiring, including a campaign removed after the hub displayed its saves.
const App := preload("res://app/main.tscn")
const Menu := preload("res://mods/ui/mod_menu.tscn")
const Runtime := preload("res://mods/mod_runtime.gd")
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Runner := preload("res://story/story_runner.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const OWNER := "example.hub"
const ID := OWNER + "/voyage"
var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var path := "user://hub-test-%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(path)
	var app := App.instantiate()
	app._mods = Runtime.new(path.path_join("mods"), path)
	app._saves = Saves.new(path.path_join("saves"))
	app._settings = Settings.new(path.path_join("settings.cfg"))
	var chapters := {"first":[{"id":1,"type":"line","text":"Synthetic","next":1},{"id":2,"type":"title"}]}
	check(Campaigns.register(OWNER, "voyage", "Voyage", "first", chapters), "registered test campaign")
	var runner := Runner.new("en")
	check(runner.start(ID + "/first").kind == "line", "native runner starts")
	var saved := runner.snapshot(true)
	check(app._saves.write(3, saved), "saved to disk")
	Campaigns.remove_owner(OWNER)
	var menu := Menu.instantiate()
	menu.initial_tab = 3
	app._refresh_mod_menu(menu)
	root.add_child(menu)
	var found := false
	var picker := menu._story_rows.get_node_or_null("CampaignPicker") as OptionButton
	if picker:
		for i in picker.item_count:
			if picker.get_item_metadata(i) == ID:
				found = true
				picker.select(i)
				picker.item_selected.emit(i)
				break
	check(found, "host keeps missing campaign discoverable")
	var protected := false
	for button in menu._story_rows.find_children("*", "BaseButton", true, false):
		if str(button.text).begins_with("Load 3 · "): protected = button.disabled
	check(protected, "disabled campaign save remains visible and blocked")
	app._load_campaign_slot(menu, ID, 3)
	check(menu.find_children("*", "AcceptDialog", false, false).any(func(p): return p.visible),
		"late load of missing campaign is refused with a message")
	check(app._saves.stored(3).snapshot == saved, "refusal preserves the stored snapshot")
	menu.free()
	# The host is not placed in the tree: do not start the user's installer or
	# boot enabled packages as a side effect of this fixture.
	app._preparation.free()
	app.free()
	print("STORY host and archived progress: ", "FAIL" if failed else "PASS")
	quit(int(failed))

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		printerr(message)
