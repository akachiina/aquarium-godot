extends SceneTree
## A demanded, multi-texture turn has to finish even with a zero-byte speculative cache.
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Saves := preload("res://story/story_saves.gd")
const Runner := preload("res://story/story_runner.gd")
const Visuals := preload("res://story/story_visuals.gd")
const STORY := preload("res://story/story_screen.tscn")

var failed := false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	if not FileAccess.file_exists("user://game/config/button.dat"):
		printerr("Installed original game data required.")
		quit(2)
		return
	for language: String in ["jp", "en"]:
		await _locale(language)
	quit(int(failed))

func _locale(language: String) -> void:
	var root_path := "user://urgent-%s-%d" % [language, OS.get_process_id()]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(root_path))
	var settings := Settings.new(root_path.path_join("settings.cfg"))
	var story = STORY.instantiate()
	story.first_scene = "aqu_01_03"
	if not story.setup(Assets.new("user://game"), settings, language, Saves.new(root_path)):
		failed = true; story.free(); return
	root.add_child(story)
	# Produce the two actual authored stages reported by the player.
	var runner := Runner.new(language)
	var step := runner.start("aqu_01_03")
	var pictures := []
	var ids := ["aqu_01_03:0142", "aqu_01_03:0148"]
	for i in 240:
		if step.kind != "line":
			break
		if step.line.id in ids:
			pictures.append(runner.picture())
		step = runner.advance()
	if pictures.size() != 2:
		printerr("The reported beats did not resolve in ", language)
		failed = true; story.queue_free(); await process_frame; return
	story.set_process(false)
	Visuals.release()
	var cache := Visuals.cache()
	cache.set_budget(0)
	var aborted := [false]
	story._when_ready(pictures, func(): aborted[0] = true)
	var shown := [0]
	# A later request supersedes the earlier callback; duplicate pictures remain one dependency.
	story._when_ready(pictures + [pictures[0]], func(): shown[0] += 1)
	story.set_process(false)
	var begin := Time.get_ticks_usec()
	var frames := 0
	while story.waiting and frames < 150 and Time.get_ticks_usec() - begin < 9_000_000:
		if frames == 1:
			cache.keep_only([]) # alternate speculative queue owner or scene interruption
		story._process(1.0 / 60)
		await process_frame
		frames += 1
	var ok: bool = not story.waiting and shown[0] == 1 and not aborted[0] and cache.misses == 0
	print("required_preparation locale=%s ready=%s frames=%d wall_ms=%.2f sync_misses=%d" %
		[language, ok, frames, (Time.get_ticks_usec() - begin) / 1000.0, cache.misses])
	failed = failed or not ok
	story.queue_free()
	await process_frame
	Visuals.release()
