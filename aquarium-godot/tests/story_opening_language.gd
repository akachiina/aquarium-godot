extends SceneTree
## Exercises both menu entries with an installed game, in a disposable user:// profile.

const Main := preload("res://app/main.tscn")
const Library := preload("res://story/story_library.gd")
const Saves := preload("res://story/story_saves.gd")
const Settings := preload("res://config/settings.gd")
const Choice := preload("res://story/story_choice.gd")
const Stage := preload("res://story/story_stage.gd")
const Story := preload("res://story/story_screen.gd")
const TITLE := "res://title/title_screen.tscn"
const STORY := "res://story/story_screen.tscn"

var _failures := 0


func _entrance_regression() -> void:
	var choice := Choice.new()
	choice.ask(["日本語", "English"], [], 300.0, 16)
	_check(choice.entrance_alpha(0) == 0.0 and choice.entrance_alpha(1) == 0.0,
		"No text or boxes rendered at the start of the entrance")
	choice._process(8.0 / 60.0)
	_check(choice.entrance_alpha(0) == 7.0 / 16.0 and choice.entrance_alpha(1) == 6.0 / 16.0,
		"At tick 8 the options have distinct 1/2 tick delays over a 16-tick ramp")
	choice._process(10.0 / 60.0)
	_check(not choice.is_entering() and choice.entrance_alpha(1) == 1.0, "Both boxes settle after 18 ticks")
	choice.ask(["ordinary choice"], [])
	_check(not choice.is_entering() and choice.entrance_alpha(0) == 1.0, "Unrelated choices keep their existing entrance")
	choice.ask(["日本語", "English"], [], 300.0, 32)
	choice._process(1.0 / 60.0)
	_check(choice.is_entering() and choice.entrance_alpha(1) == 0.0, "Fastest setting still waits one tick")
	choice._process(1.0 / 60.0)
	_check(not choice.is_entering(), "Fastest setting takes one delay tick plus one reveal tick")
	choice.free()


func _initialize() -> void:
	_entrance_regression()
	_check(Stage.transition_frames(12, 0) == 24 and Stage.transition_frames(12, 16) == 12
		and Stage.transition_frames(12, 32) == 0, "B4 follows the three effect speeds")
	var black := Image.load_from_file("user://game/visual/visual_black.png")
	if black != null:
		var reference := Image.create_empty(1920, 1080, false, black.get_format())
		reference.fill(Color.BLACK)
		_check(black.get_data() == reference.get_data(), "Installed row 797 art is uniformly opaque black")
	var append := Library.scene("jp", Library.EXTRA_SCENE)
	if append.ok:
		var changed: Array = append.nodes[append.entry].cues.duplicate(true)
		var opening_fade := Story.extra_opening_crossfade(changed)
		_check(opening_fade >= 0, "Directly recognize the original append's first B4")
		if opening_fade >= 0:
			changed[opening_fade]["mask"] = 1
			_check(Story.extra_opening_crossfade(changed) == -1, "Never consume an altered crossfade as a black prelude")
	await process_frame
	var settings := Settings.new()
	settings.set_values({"ui_language": "jp", "autosave_at_events": 0, "menu_animation_speed": 50})
	var app := Main.instantiate()
	app._saves = Saves.new("user://test-opening-language")
	app._progress.apply({"kind": "system", "index": 13}) # the licensed extra episode is available after the ending
	root.add_child(app)
	if not _check(await _until(func() -> bool:
		if app._screen != null and app._screen.name == "BootScreen":
			app._screen._leave()
		return _title_ready(app)), "Main reaches the cleared title"):
		await _finish(app)
		return
	var saved := {}
	var opening_save := {}
	for action: String in ["Start", "Extra"]:
		for language: String in ["en", "jp"]:
			var title: Control = app._screen
			var button := title.get_node_or_null("Buttons/" + action) as BaseButton
			if not _check(button != null and not button.disabled, "%s is available" % action):
				break
			var disabled := action == "Extra" and language == "jp"
			app._settings.set_value("option_205", 206 if disabled else 205)
			app._settings.set_value("option_256", 0 if action == "Extra" and language == "en" else 50)
			var previous_auto: Dictionary = app._saves.stored(Saves.AUTO_FIRST)
			button.pressed.emit()
			await _until(func() -> bool:
				return app._screen.scene_file_path != TITLE or app._screen.get_node("%Curtain").modulate.a >= 1.0)
			var black_at := Time.get_ticks_msec()
			_check(app._screen.scene_file_path == TITLE and app._saves.stored(Saves.AUTO_FIRST) == previous_auto,
				"After the fade, the authored black hold precedes both the menu and its autosave")
			var skip_hold := action == "Start" and language == "en"
			if skip_hold:
				_action("ui_accept")
			var prelude_ms := 0
			if action == "Extra":
				await _until(func() -> bool: return app._screen.scene_file_path != TITLE)
				var now := Time.get_ticks_msec()
				var expected_ticks := 24 if language == "en" else 12
				_check(app._screen.name == "OpeningLanguage" and app._screen._prelude_ticks == expected_ticks
					and not app._screen.has_node("OpeningLanguageChoice"),
					"EXTRA starts with the authored %d ticks of black before either option" % expected_ticks)
				_check(app._saves.stored(Saves.AUTO_FIRST) == previous_auto, "EXTRA doesn't autosave until after B4")
				var not_before: int = app._screen._prelude_until_usec
				_action("ui_accept")
				_check(not app._screen.has_node("OpeningLanguageChoice"), "Advance cannot cancel the B4 wait")
				if DisplayServer.get_name() != "headless":
					await RenderingServer.frame_post_draw
					if not app._screen.has_node("OpeningLanguageChoice"):
						var image := root.get_texture().get_image()
						for x: int in [380, 600, 700, 900]:
							var at := Vector2i(x * image.get_width() / 1280, image.get_height() / 2)
							_check(image.get_pixelv(at) == Color.BLACK, "Real X11 prelude pixels are black")
				await _until(func() -> bool: return app._screen.has_node("OpeningLanguageChoice"))
				_check(Time.get_ticks_usec() >= not_before, "No box was created before the B4 deadline")
				prelude_ms = Time.get_ticks_msec() - now
			if not _check(await _until(func() -> bool:
				return app._screen.has_node("OpeningLanguageChoice") or app._screen.scene_file_path == STORY),
				"A visible selector precedes %s %s" % [action, language]):
				break
			if not _check(app._screen.has_node("OpeningLanguageChoice"), "Story must not start before a choice"):
				app._title()
				break
			var black_ms := Time.get_ticks_msec() - black_at
			_check(black_ms < 400 if skip_hold else black_ms >= 900,
				"Black hold is skippable, or lasts 60 ticks unskipped: %dms" % black_ms)
			print("%s %s black hold: %dms%s" % [action, language, black_ms, " (skipped)" if skip_hold else ""])
			if action == "Extra":
				print("Extra %s B4 sampled black wait: %dms" % [language, prelude_ms])
			var opening: Control = app._screen
			var menu := opening.get_node("OpeningLanguageChoice") as Choice
			_check(menu.visible and menu._texts == ["日本語", "English"], "Uses the original choice labels and art")
			_check(menu._minimum_width == 300, "Both choices use the recorded 300px width")
			if menu.is_entering():
				_action("ui_accept")
				_check(app._screen == opening and menu.lit() == -1, "Input cannot accept during the option entrance")
			_check(await _until(func() -> bool: return not menu.is_entering()) and menu.lit() == 0,
				"The keyboard defaults to Japanese only once both choices have appeared")
			var first := Library.EXTRA_SCENE if action == "Extra" else Library.FIRST_SCENE
			var auto: Dictionary = app._saves.peek(Saves.AUTO_FIRST)
			if disabled:
				_check(auto == previous_auto, "The CONFIG choice autosave switch is respected")
			else:
				_check(auto.get("snapshot") == {"opening_scene": first},
					"The opening checkpoint is saved before any input without marking a language as chosen")
				_check(app._saving_marker != null and app._saving_marker.visible,
					"The saving sprite begins before the text notice")
				_check(await _until(func() -> bool: return str(opening.get("_notice")) == "オートセーブしました"),
					"The original autosave notice arrives after the saving sprite's minimum")
				var notice := str(opening.get("_notice"))
				_check(notice == "オートセーブしました" and opening.notice_bounds() ==
					Rect2i(0, 1047, 31 * notice.length() + 12, 33),
					"The autosave plate uses the UI language and the native text cells")
				var hold: Dictionary = opening._notice_frame(8)
				var pulse: Dictionary = opening._notice_frame(40)
				_check(hold.rect == Rect2(opening.notice_bounds()) and hold.fill == Color8(0, 0, 32)
					and hold.frame == Color8(0, 0, 64) and pulse.fill == Color8(63, 63, 95),
					"The original fill, border and additive pulse use the script ticks")
				opening_save = auto.get("snapshot", {})
			if DisplayServer.get_name() != "headless" and not OS.get_environment("AQUARIUM_SELECTOR_FRAME").is_empty() \
					and action == "Start" and language == "en":
				Input.warp_mouse(Vector2(1120, 400))
				await create_timer(2.25).timeout
				_action("ui_up")
				await RenderingServer.frame_post_draw
				_check(root.get_texture().get_image().save_png(OS.get_environment("AQUARIUM_SELECTOR_FRAME")) == OK,
					"Capture the chooser itself to the private display test path")
			_action("ui_cancel")
			_click(menu, Vector2(100, 100))
			_check(is_instance_valid(menu) and app._screen == opening, "Cancel and a click outside cannot resolve the selector")
			if language == "en":
				_action("ui_down")
				_action("ui_accept")
			else:
				_click(menu, Choice.layout(menu._texts, menu._minimum_width)[0].get_center())
			if not _check(await _until(func() -> bool: return app._screen.scene_file_path == STORY),
					"The selected option starts the installed story"):
				break
			var story: Control = app._screen
			_check(await _until(func() -> bool: return not story.current_text().is_empty()), "First localized beat renders")
			_check(await _until(func() -> bool: return not story._stage._cues.is_empty()), "Presentation emits real installed cues")
			_check(_first_fade(story) == (0 if language == "jp" else 12),
				"%s %s resumes without replaying a B4 consumed before the menu" % [action, language])
			var snapshot: Dictionary = story.snapshot()
			_check(snapshot.language == language and snapshot.scene == first and snapshot.choices.is_empty(),
				"%s %s is not serialized as an ordinary plot choice" % [action, language])
			_check(not story._runner.lines.is_empty()
				and story.current_text() == _first_text(first, language), "Uses the actual %s %s script" % [first, language])
			_check(app._settings.value("ui_language") == "jp" and story.save_menu_assets().language == "jp",
				"Choosing English or Japanese does not write CONFIG's UI language")
			if action == "Start" and language == "en":
				saved = snapshot
				_check(app._saves.write(1, saved, story.card()) and story._save_cards.comment_text(1)
					== _first_text(first, "en").replace("\n", " ").strip_edges(),
					"An English save's preview stays English in a Japanese LOAD menu")
				for ui_code: String in ["jp", "en", "jp"]:
					story.config_requested.emit()
					app._settings.set_value("ui_language", ui_code)
					await process_frame
					await process_frame
					app._close_config()
					var reopened: Dictionary = story.snapshot()
					_check(app._screen == story and reopened.beat == snapshot.beat
						and reopened.language == "en" and story.save_menu_assets().language == ui_code,
						"Closing CONFIG updates only the UI (%s), not the active English script" % ui_code)
			elif action == "Start" and language == "jp" and not saved.is_empty():
				_check(story.restore(saved) and story.snapshot().language == "en" and story.snapshot().beat == saved.beat,
					"An in-story load restores the saved script's language and beat")
			app._title()
			if not _check(await _until(func() -> bool: return _title_ready(app)), "Returning to the title resets the selector"):
				break
	if not saved.is_empty() and _title_ready(app):
		app._start_story(saved)
		_check(app._screen.scene_file_path == STORY and app._screen.snapshot().language == "en",
			"Loading from title goes straight to the saved language without prompting")
	if not opening_save.is_empty():
		app._settings.set_value("option_207", 208) # loading must not rotate a different autosave in this check
		app._settings.set_value("option_205", 205)
		var disk := Saves.new("user://test-opening-language")
		_check(disk.peek(Saves.AUTO_FIRST).get("snapshot") == opening_save,
			"A fresh save catalogue resolves the opening checkpoint without a fake beat")
		app._title()
		_check(await _until(func() -> bool: return _title_ready(app)), "Return to title before opening LOAD")
		app._continue_story()
		_check(app._save_menu != null, "Original LOAD menu is available")
		if app._save_menu != null:
			var before: Dictionary = app._saves.stored(Saves.AUTO_FIRST)
			app._load_overlay_slot(opening_save)
			_check(await _until(func() -> bool:
				return app._screen.has_node("OpeningLanguageChoice") and not app.has_node("LoadTransition")),
				"CONTINUE loads the unselected language menu and its native LOAD transition")
			_check(app._saves.stored(Saves.AUTO_FIRST) == before, "Loading an opening checkpoint does not rotate it again")
			if app._screen.has_node("OpeningLanguageChoice"):
				_action("ui_accept")
				_check(await _until(func() -> bool: return app._screen.scene_file_path == STORY)
					and app._screen.first_scene == opening_save.opening_scene,
					"The resumed language menu still starts the recorded episode")
				if app._screen.scene_file_path == STORY:
					var resumed: Control = app._screen
					_check(await _until(func() -> bool: return not resumed._stage._cues.is_empty())
						and resumed.snapshot().language == "jp" and _first_fade(resumed) == 0,
						"The Japanese checkpoint stays past B4 after selecting its script")
				app._restore_story(opening_save)
				_check(app._screen.has_node("OpeningLanguageChoice") and app._screen._prelude_ticks == 0,
					"Loading inside the story returns straight to the choice without replaying the completed B4")
	await _finish(app)


func _first_fade(story: Control) -> int:
	for cue: Dictionary in story._stage._cues:
		if cue.c == "crossfade":
			return int(cue.frames)
	return -1


func _first_text(scene: String, language: String) -> String:
	var runner := preload("res://story/story_runner.gd").new(language)
	var step: Dictionary = runner.start(scene)
	return str(step.line.text) if step.kind == "line" else ""


func _title_ready(app: Control) -> bool:
	return app._screen != null and app._screen.scene_file_path == TITLE and not app._screen.get_node("Buttons/Start").disabled


func _action(name: StringName) -> void:
	var event := InputEventAction.new()
	event.action = name
	event.pressed = true
	root.push_input(event, true)


func _click(menu: Control, point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = menu.get_global_transform_with_canvas() * (point * menu.size / Choice.SCREEN)
	root.push_input(event, true)


func _until(condition: Callable) -> bool:
	var until := Time.get_ticks_msec() + 12000
	while not condition.call() and Time.get_ticks_msec() < until:
		await process_frame
	return condition.call()


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failures += 1
		push_error(message)
	return condition


func _finish(app: Control) -> void:
	app.free()
	# Let the mixer retire stopped one-shots after destroying the tested screens.
	await create_timer(0.25).timeout
	print("Story opening language: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)
