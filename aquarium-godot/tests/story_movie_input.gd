extends SceneTree
## Feed a press into the running story's viewport, with the original OP/chapter/Marine cues.
const Screen := preload("res://story/story_screen.tscn")
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Saves := preload("res://story/story_saves.gd")
const Library := preload("res://story/story_library.gd")
var failures := 0

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	for lang: String in ["jp","en"]:
		var story = Screen.instantiate()
		story.begin_on_ready = false
		story.first_scene = "aqu_01_04"
		if not story.setup(Assets.new("user://game"), Settings.new(), lang, Saves.new("user://movie-input")):
			printerr("Missing installation or story UI.")
			quit(1)
			return
		root.add_child(story)
		story.set_process(false)
		await process_frame
		story._menu_hidden = true
		var op: Array = Library.read(lang,"aqu_01_04").nodes.back().cues
		var chapter: Array = Library.read(lang,"aqu_01_05").nodes[0].cues
		var marine: Array = Library.read(lang,"mar_01_01").nodes[9].cues
		for test: Array in [[op,"op.mp4",false,true], [chapter,"chapter_01.mp4",true,true],
				[marine,"wait%s.nmv" % ("_en" if lang=="en" else ""),true,false]]:
			var at: int = test[0].find_custom(func(c: Dictionary)->bool: return c.c=="movie" and c.name==test[1])
			for kind: String in ["touch","left","right"]:
				story._stage.complete()
				story._stage.play([{"c":"input","locked":test[2]},test[0][at],test[0][at+1]])
				var press: InputEvent
				if kind=="touch":
					var touch := InputEventScreenTouch.new()
					touch.position = Vector2(480,270)
					touch.pressed = true
					press = touch
				else:
					var mouse := InputEventMouseButton.new()
					mouse.position = Vector2(480,270)
					mouse.button_index = MOUSE_BUTTON_LEFT if kind=="left" else MOUSE_BUTTON_RIGHT
					mouse.pressed = true
					press = mouse
				root.push_input(press, true)
				if story._stage.busy()==test[3]:
					failures+=1
					printerr("FAIL: %s %s %s expected skip %s" % [lang,test[1],kind,test[3]])
				press.set("pressed",false)
				root.push_input(press,true)
		root.remove_child(story)
		story.free()
	print("story_movie_input: ", "OK" if failures==0 else "%d FAILED"%failures)
	quit(1 if failures else 0)
