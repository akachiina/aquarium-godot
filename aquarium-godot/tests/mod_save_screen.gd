extends SceneTree
## Uses installed system/config art for the actual story UI, but synthetic campaign text only.
const Campaigns := preload("res://mods/mod_campaigns.gd")
const Screen := preload("res://story/story_screen.tscn")
const Source := preload("res://presentation/image_source.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const OWNER := "org.example.save-screen"
const ENTRY := OWNER + "/sample/start"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("pass a local installation root with system and config assets")
		return
	var install := args[0]
	Source.layers = [install]
	for language: String in ["jp", "en"]:
		if not await _screen_flow(install, language):
			return
	print("Campaign first-choice screen, autosave and Quick Jump: JP/EN passed.")
	quit()

func _screen_flow(install: String, language: String) -> bool:
	var home := "user://mod-save-screen-%d-%s" % [int(Time.get_unix_time_from_system() * 1000000), language]
	var saves := Saves.new(home.path_join("saves"))
	if not Campaigns.register(OWNER, "sample", "Fixture", "start", {"start": [
		{"id":1,"type":"choice","options":[{"text":"A","next":1},{"text":"B","next":1}]},
		{"id":2,"type":"line","text":"Test line","next":2},{"id":3,"type":"title"}]}):
		return _fail("register synthetic campaign")
	var screen := Screen.instantiate()
	screen.first_scene = ENTRY
	screen.back_history = []
	if not screen.setup(Assets.new(install), Settings.new(home.path_join("settings.cfg")), language, saves, language):
		screen.free()
		return _fail("set up native story screen")
	root.add_child(screen)
	await process_frame
	var saved: Dictionary = saves.peek(Saves.AUTO_FIRST).get("snapshot", {})
	if saved.is_empty() or saved.beat != ENTRY + ":0001" or screen.card().text != "[A][B]":
		return _fail("first choice displayed and automatically saved without prior dialogue")
	_action("ui_down")
	_action("ui_accept")
	for frame in 150:
		await process_frame
		if screen.snapshot().beat == ENTRY + ":0002":
			break
	if screen.snapshot().beat != ENTRY + ":0002":
		return _fail("select a native choice with actual keyboard actions")
	if not screen.restore(saved) or screen.snapshot().beat != ENTRY + ":0001":
		return _fail("reopen the first choice on the real screen")
	_action("ui_down")
	_action("ui_accept")
	for frame in 150:
		await process_frame
		if screen.snapshot().beat == ENTRY + ":0002":
			break
	if not screen.jump_previous() or screen.snapshot().beat != ENTRY + ":0001":
		return _fail("jump back to the answered choice")
	screen.queue_free()
	await process_frame
	Campaigns.remove_owner(OWNER)
	return true

func _action(action: String) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		root.push_input(event, true)

func _fail(message: String) -> bool:
	printerr("FAIL: ", message)
	quit(1)
	return false
