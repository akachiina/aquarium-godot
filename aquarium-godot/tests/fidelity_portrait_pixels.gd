extends SceneTree
## Local graphical counterpart to fidelity_controls. Samples the FINAL viewport, matching
## actual installed face pixels, not merely a nonempty rectangle or texture handle.
## The boat observer uses three counterfactual redraws in a disposable frozen composition.
const Runner := preload("res://story/story_runner.gd")
const Screen := preload("res://story/story_screen.tscn")
const Assets := preload("res://presentation/game_assets.gd")
const Settings := preload("res://config/settings.gd")
const Saves := preload("res://story/story_saves.gd")
const Stage := preload("res://story/story_stage.gd")
const StageView := preload("res://story/story_stage_view.gd")
const Visuals := preload("res://story/story_visuals.gd")
var lang := "en"
var rows: Array = []
var path := ""

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--jp": lang = "jp"
		if arg.begins_with("--report="): path = arg.trim_prefix("--report=")
	run.call_deferred()

func run() -> void:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists("user://game/script/mar_01_01.bin"):
		printerr("UNVERIFIED: a graphical display and a disposable installed profile are required.")
		quit(2)
		return
	root.size = Vector2i(1920,1080)
	await choice_plate()
	var story = Screen.instantiate()
	story.first_scene = "mar_01_01"
	story.begin_on_ready = false
	var settings := Settings.new("user://audit-pixel-settings.cfg")
	if not story.setup(Assets.new("user://game"), settings, lang, Saves.new("user://audit-pixel-saves"),lang):
		printerr("UNVERIFIED: could not prepare installed story.")
		story.free()
		quit(2)
		return
	root.add_child(story)
	await process_frame
	var runner := Runner.new(lang)
	var step := runner.start("mar_01_01")
	for i in 320:
		if step.kind == "choice":
			step = runner.choose(0)
			continue
		if step.kind != "line": break
		var line: Dictionary = step.line
		if line.voice in ["01911","20385","20420"]:
			if not story.restore(runner.snapshot(true)): break
			var deadline := Time.get_ticks_msec()+12000
			while (not story.settled() or story.presenting()) and Time.get_ticks_msec()<deadline:
				await process_frame
			if not story.settled() or story.presenting(): break
			if line.voice == "01911":
				await face(story, "04", line.id, "bf_aqua_0101gk2.png", Vector2i(-70,738))
			elif line.voice == "20385":
				story._open_backlog()
				await create_timer(0.6).timeout
				var history: Control = story.get_node("Backlog")
				if not history.visible or history._entries.is_empty(): break
				var entry: Dictionary = history._entries.back()
				var origin := Vector2i(366-98, roundi(float(entry.top) - history._offset + float(entry.height)/2.0)-98)
				await face(story, "02", line.id, "f_marine_0101tj3.png",origin)
				history.hide()
			else:
				story.hide()
				await boat(line)
				break
		step = runner.advance()
	story.queue_free()
	await process_frame
	if not path.is_empty():
		var file := FileAccess.open(path,FileAccess.WRITE)
		if file == null:
			quit(2)
			return
		file.store_line(JSON.stringify({"schema":1,"language":lang,"display":DisplayServer.get_name(),"rows":rows}))
		file.close()
	print("Graphical controls: ",JSON.stringify(rows))
	quit(2 if rows.size()!=6 or rows.any(func(r: Dictionary)->bool:return r.outcome=="unverified") else int(rows.any(func(r: Dictionary)->bool:return r.outcome=="divergent")))

func sample(view: Viewport) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	return view.get_texture().get_image()

func choice_plate() -> void:
	var menu := preload("res://story/story_opening_choice.gd").new()
	var notice := preload("res://presentation/system_notice.gd").new()
	if not menu.setup(Assets.new("user://game"),true,50,0,notice):
		menu.free()
		notice.free()
		return
	root.add_child(menu)
	await create_timer(0.65).timeout
	var choice = menu._choice
	var box: Rect2 = choice.layout(choice._texts,menu.WIDTH)[0]
	var event := InputEventMouseMotion.new()
	event.position=Vector2.ZERO
	event.global_position=event.position
	root.push_input(event,true)
	var inactive := await sample(root)
	# Pick an actual base-colour texel on the inner plate, away from lettering,
	# instead of mistaking a background or cursor change for an animation.
	var point := Vector2i(-1,-1)
	if inactive!=null and inactive.get_size()==Vector2i(1920,1080):
		for x in range(roundi(box.end.x)-58,roundi(box.end.x)-35):
			for y in range(roundi(box.end.y)-16,roundi(box.end.y)-8):
				var color := inactive.get_pixel(x,y)
				if absi(color.g8-147)<=3 and absi(color.r8-246)<=3 and absi(color.b8-179)<=3:
					point=Vector2i(x,y)
					break
			if point.x>=0: break
	var green: Array[int]=[]
	if point.x>=0:
		event.position=box.get_center()
		event.global_position=event.position
		root.push_input(event,true)
		for i in 20:
			await create_timer(0.042).timeout
			var frame := await sample(root)
			if frame!=null: green.append(frame.get_pixelv(point).g8)
		event.position=Vector2.ZERO
		event.global_position=event.position
		root.push_input(event,true)
	var away := await sample(root)
	var off := away.get_pixelv(point).g8 if point.x>=0 and away!=null else -1
	var enough := green.size()>=12 and off>=0
	var ok: bool = enough and green.max()>=207 and green.min()<=161 and absi(off-147)<=5
	rows.append({"id":"03","context":"opening_language","observer":"identified_plate_texel", "green":green,
		"after_exit":off,"outcome":"unverified" if not enough else ("match" if ok else "divergent"),
		"scope":"visual mouse pulse; touch commit is checked by fidelity_controls"})
	menu.queue_free()
	await process_frame
	notice.free()

func face(story: Control, id: String, context: String, filename: String, origin: Vector2i) -> void:
	var frame := await sample(root)
	var pic := Image.load_from_file("user://game/face/"+filename)
	var n := 0
	var good := 0
	var colors := {}
	if frame != null and frame.get_size() == Vector2i(1920,1080) and pic != null and story.size.is_equal_approx(Vector2(1920,1080)):
		# Use opaque interior texels; exclude near-white/black and sample across both axes.
		for y in range(3,pic.get_height()-3,5):
			for x in range(3,pic.get_width()-3,5):
				var p := origin + Vector2i(x,y)
				if not Rect2i(Vector2i.ZERO,frame.get_size()).has_point(p): continue
				var color := pic.get_pixel(x,y)
				if color.a < 0.995 or color.v < 0.15 or color.s < 0.12: continue
				colors[color.to_rgba32()] = true
				n += 1
				var drawn := frame.get_pixelv(p)
				if maxf(absf(drawn.r-color.r),maxf(absf(drawn.g-color.g),absf(drawn.b-color.b))) <= 0.08:
					good += 1
	var enough := n >= 64 and colors.size() >= 12
	rows.append({"id":id,"context":context,"observer":"opaque_texel_template","asset":"face/"+filename,
		"checked":n,"matches":good,"colors":colors.size(),"outcome":"unverified" if not enough else
			("match" if float(good)/n >= 0.85 else "divergent")})

func boat(line: Dictionary) -> void:
	var stage := Stage.new()
	stage.restore(line.stage)
	var visuals := Visuals.new()
	if not visuals.setup("user://game",[stage.picture()]): return
	# Standalone frozen production stage: changes in the runner, UI clock or decoder must
	# not pass as evidence of the removed layer. A->B->A must restore identical pixels.
	var vp := SubViewport.new()
	vp.size = Vector2i(960,540)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var view := StageView.new()
	view.setup(stage,visuals)
	vp.add_child(view)
	view.refresh(vp.size)
	var before := await sample(vp)
	if before == null:
		vp.queue_free()
		return
	var names := ["marine_3_2.spm","aqua_1.spm","fubuki_1.spm"]
	for i in names.size():
		var id := 20 + i
		var layer: Dictionary = stage.layers.get(id,{})
		if layer.is_empty() or layer.get("name") != names[i]:
			rows.append({"id":"01","asset":names[i],"outcome":"divergent","reason":"layer missing or wrong"})
			continue
		var alpha: float = layer.alpha
		layer.alpha=0
		view.refresh(vp.size)
		var absent := await sample(vp)
		layer.alpha=alpha
		view.refresh(vp.size)
		var again := await sample(vp)
		var stable := again != null and absent != null and before.get_data()==again.get_data()
		var changed := 0
		if stable:
			for y in range(0,vp.size.y,2):
				for x in range(0,vp.size.x,2):
					if absent.get_pixel(x,y) != again.get_pixel(x,y): changed+=1
		rows.append({"id":"01","context":line.id,"asset":names[i],"layer":id,"observer":"frozen_stage_A_B_A",
			"stable":stable,"changed_samples":changed,"outcome":"unverified" if not stable else ("match" if changed>=4 else "divergent")})
	vp.queue_free()
	await process_frame
