extends SceneTree
## Optional real-game test: reuse a stable early chapter beat in JP and EN.
const Registry := preload("res://mods/mod_campaigns.gd")
const Api := preload("res://mods/mod_api.gd")
const Library := preload("res://story/story_library.gd")
const Runner := preload("res://story/story_runner.gd")
const OWNER := "org.aquarium.branchprobe"
const SCENE := "aqu_01_01"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("Pass a local test installation directory.")
		return
	Library.game_root = args[0]
	for language: String in ["jp", "en"]:
		var vanilla := Runner.new(language)
		var original := vanilla.start(SCENE)
		if original.kind != "line":
			_fail("Load the first stock chapter: " + str(original.get("reason", "")))
			return
		var original_next := vanilla.advance()
		var beat: String = original.line.id
		var api := Api.new(OWNER, args[0])
		var id := "demo_" + language
		if not api.register_story_branch(id, "Synthetic branch", SCENE, beat, "Probe branch", "Original path", "Synthetic branch text"):
			_fail("Register optional branch")
			return
		var runner := Runner.new(language)
		var path := OWNER + "/" + id + "/" + SCENE
		if runner.start(path).get("line", {}).get("id") != beat or runner.advance().kind != "choice":
			_fail("Stock first beat is followed by the injected choice")
			return
		if runner.choose(0).get("line", {}).get("text") != "Synthetic branch text":
			_fail("New branch presents its synthetic line")
			return
		var saved := runner.snapshot(true)
		var loaded := Runner.new(language)
		if not loaded.restore(saved) or loaded.lines.back().text != "Synthetic branch text":
			_fail("Restored branch replays the new choice")
			return
		if runner.advance().get("line", {}).get("id") != original_next.get("line", {}).get("id"):
			_fail("New branch rejoins exactly at the untouched successor")
			return
		var restocked := Runner.new(language)
		restocked.start(SCENE)
		if restocked.advance().get("line", {}).get("id") != original_next.get("line", {}).get("id") \
				or restocked.snapshot(true).has("campaign"):
			_fail("Vanilla graph and snapshot are still unmodified")
			return
		Registry.remove_owner(OWNER)
		if loaded.restore(saved):
			_fail("Removing required branch must block restoration")
			return
		print("Mod story branch OK: ", language)
	if not _stock_locale(args[0]):
		return
	quit()

func _stock_locale(installation: String) -> bool:
	var source := Runner.new("jp").start(SCENE)
	var beat: String = source.line.id.get_slice(":", 1)
	var registry := Registry.Locales.new()
	var api := Api.new(OWNER, installation, {}, "", null, Callable(), registry)
	if not api.register_locale("qaa-stock", "Synthetic", {}, {SCENE + ":" + beat: "Synthetic translated line"}):
		_fail("Register a synthetic translation of the base story")
		return false
	Registry.locales = registry
	var player := Runner.new("qaa-stock")
	var translated := player.start(SCENE)
	if translated.get("line", {}).get("text") != "Synthetic translated line" or translated.line.voice != source.line.voice \
			or translated.cues != source.cues:
		_fail("Stock locale overlays only display text and preserves voice and cues")
		return false
	var saved := player.snapshot(true)
	Registry.locales = null
	var fallback := Runner.new(Runner.language_of(saved, "en"))
	if saved.has("campaign") or fallback.language != "jp" or not fallback.restore(saved) \
			or fallback.lines.back().text != source.line.text:
		_fail("Removing optional translation restores original Japanese, not a partial graph")
		return false
	print("Mod stock translation OK: source and voice preserved")
	return true

func _fail(message: String) -> void:
	printerr("FAIL: ", message)
	quit(1)
