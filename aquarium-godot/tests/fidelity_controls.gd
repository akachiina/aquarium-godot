extends SceneTree
## Same observer in base and candidate. Does not use the port trace to derive expectations.
## -- --jp | --en [--only=choice|story|bonus] [--report=/path/control.json]
## The profile must be disposable. Output identities are technical, never dialogue.
const Runner := preload("res://story/story_runner.gd")
const Stage := preload("res://story/story_stage.gd")
const Dialogue := preload("res://story/dialogue_view.gd")
const Backlog := preload("res://story/story_backlog.gd")
const Opening := preload("res://story/story_opening_choice.gd")
const Choice := preload("res://story/story_choice.gd")
const Driver := preload("res://tests/ui_driver.gd")
const Settings := preload("res://config/settings.gd")
const Extra := preload("res://extra/extra_screen.gd")
const SOUND := {"music": "02075", "cg": "02074"}
var locale := "en"
var rows: Array[Dictionary] = []
var answers: Array[String] = []
var ui: Driver
var report := ""
var only := ""
var started := 0

func _initialize() -> void:
	started = Time.get_ticks_msec()
	for arg in OS.get_cmdline_user_args():
		if arg == "--jp": locale = "jp"
		if arg.begins_with("--only="): only = arg.trim_prefix("--only=")
		if arg.begins_with("--report="): report = arg.trim_prefix("--report=")
	run.call_deferred()

func observe(id: String, context: String, outcome: String, observer: String, detail: Dictionary) -> void:
	rows.append({"id": id, "language": locale, "context": context, "outcome": outcome,
		"observer": observer, "detail": detail})
	print("control ", locale, " ", id, " ", outcome, " ", observer)

func run() -> void:
	root.size = Vector2i(1920, 1080)
	ui = Driver.new(self)
	if only in ["", "choice"]: await contact()
	if only in ["", "story"]: narrative()
	if only in ["", "bonus"]: await bonus()
	var count := 5 if only.is_empty() else (3 if only == "story" else 1)
	var result := {"schema": 1, "display": DisplayServer.get_name(), "audio": AudioServer.get_driver_name(),
		"duration_ms": Time.get_ticks_msec() - started, "rows": rows}
	if not report.is_empty():
		var output := FileAccess.open(report, FileAccess.WRITE)
		if output == null:
			printerr("Cannot write requested report.")
			quit(2)
			return
		output.store_line(JSON.stringify(result))
		output.close()
	if rows.size() != count or rows.any(func(row: Dictionary) -> bool: return row.outcome == "unverified"):
		quit(2)
	else:
		quit(int(rows.any(func(row: Dictionary) -> bool: return row.outcome == "divergent")))

func contact() -> void:
	var menu := Opening.new()
	root.add_child(menu)
	menu.selected.connect(func(language: String) -> void: answers.append(language))
	await ui.seconds(0.5)
	var rect: Rect2 = Choice.layout(["A", "B"], menu.WIDTH)[0]
	var pos := menu._choice.size * rect.get_center() / Choice.SCREEN
	var e := InputEventScreenTouch.new()
	e.position = pos
	e.pressed = true
	root.push_input(e, true)
	var on_down := answers.size()
	await ui.seconds(0.35)
	var held := answers.is_empty() and menu._choice.lit() == 0
	e.pressed = false
	root.push_input(e, true)
	await ui.frames(2)
	var ok := on_down == 0 and held and answers == ["jp"]
	observe("03", "opening_language", "match" if ok else "divergent", "viewport_touch",
		{"decisions_on_down": on_down, "highlight_while_held": held, "decisions_after_up": answers.size(),
		"scope":"contact state; no pixel pulse or physical touchscreen measurement"})
	menu.queue_free()
	await process_frame

func narrative() -> void:
	var runner := Runner.new(locale)
	var stage := Stage.new()
	var step := runner.start("mar_01_01")
	var found := {}
	for i in 320:
		if step.kind == "choice":
			step = runner.choose(0)
			continue
		if step.kind != "line": break
		var line: Dictionary = step.line
		if line.voice in ["01911", "20385", "20420"]:
			stage.restore(line.stage)
			if line.voice == "01911":
				var face := str(stage.call("window_portrait", line)) if stage.has_method("window_portrait") else ""
				var ok := face == "f_aqua_0101gk2.png"
				observe("04", line.id, "match" if ok else "divergent", "dialogue_face_selection",
					{"expected":"bf_aqua_0101gk2.png", "selected": "b"+face if not face.is_empty() else "", "pixels":"not_observed"})
				found["04"] = true
			elif line.voice == "20385":
				var history := Backlog.new()
				var painter := Dialogue.new()
				history._dialogue = painter
				history._layout(runner.lines)
				var row: Dictionary = history._entries.back()
				var face := str(row.get("portrait", ""))
				var visible := str(stage.call("window_portrait", line)) if stage.has_method("window_portrait") else ""
				var ok: bool = face == "f_marine_0101tj3.png" and row.height >= 243 and visible.is_empty()
				observe("02", line.id, "match" if ok else "divergent", "historical_row_layout",
					{"expected":"f_marine_0101tj3.png", "selected":face, "height":row.height, "duplicate_dialogue_face":visible,
					"pixels":"not_observed"})
				history.free()
				found["02"] = true
			else:
				var expected := ["marine_3_2.spm", "aqua_1.spm", "fubuki_1.spm"]
				var layers := {}
				var ok := true
				for idx in expected.size():
					var layer: Dictionary = stage.picture().layers.get(20 + idx, {})
					var name := str(layer.get("name",""))
					var alpha := float(layer.get("alpha", -1))
					ok = ok and name == expected[idx] and is_equal_approx(alpha,1)
					layers[str(20+idx)] = {"expected":expected[idx], "selected":name, "alpha":alpha}
				observe("01", line.id, "match" if ok else "divergent", "stage_composition",
					{"layers":layers, "pixels":"not_observed"})
				found["01"] = true
				break
		step = runner.advance()
	for id: String in ["01","02","04"]:
		if not found.has(id):
			observe(id, "mar_01_01", "unverified", "checkpoint_not_reached", {})

func touch(pos: Vector2) -> void:
	for down in [true,false]:
		var event := InputEventScreenTouch.new()
		event.position = root.get_final_transform() * pos
		event.index = 0
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await process_frame

func exclusive_source(node: Node, allowed: Node) -> bool:
	if node is AudioStreamPlayer and node != allowed and node.playing and node.bus == &"SystemVoice":
		return false
	for child in node.get_children():
		if not exclusive_source(child, allowed): return false
	return true

func drain(capture: AudioEffectCapture) -> PackedVector2Array:
	var count := capture.get_frames_available()
	return capture.get_buffer(count) if count > 0 else PackedVector2Array()

func onset(samples: PackedVector2Array) -> int:
	for i in samples.size():
		if absf(samples[i].x) + absf(samples[i].y) > 0.015:
			return i
	return -1

func correlation(live: PackedVector2Array, reference: PackedVector2Array) -> float:
	# Compare both channels on 128 ms after onset. Delay before the clip may vary by a mixer block.
	var a := onset(live)
	var b := onset(reference)
	if a < 0 or b < 0: return -1
	var count := mini(roundi(AudioServer.get_mix_rate()*0.128),mini(live.size()-a,reference.size()-b)-32)
	if count < 1024: return -1
	var best := -1.0
	for shift in range(-16,17):
		var pos := b+shift
		if pos<0: continue
		var xy := 0.0
		var xx := 0.0
		var yy := 0.0
		for i in range(0,count,4):
			var x := live[a+i]
			var y := reference[pos+i]
			xy += x.dot(y)
			xx += x.length_squared()
			yy += y.length_squared()
		if xx*yy>0.000001: best = maxf(best,xy/sqrt(xx*yy))
	return best

func sound_probe(app: Node, capture: AudioEffectCapture, clip: String) -> Dictionary:
	var expected := AudioStreamOggVorbis.load_from_file("user://game/system/%s.ogg" % clip)
	var player: AudioStreamPlayer = app.get("_menu_voice")
	var actual: AudioStreamOggVorbis = player.stream as AudioStreamOggVorbis if player != null else null
	var identity := actual != null and expected != null and actual.packet_sequence.packet_data == expected.packet_sequence.packet_data
	var exclusive := exclusive_source(root, player)
	await ui.seconds(0.52)
	exclusive = exclusive and exclusive_source(root, player)
	var samples := drain(capture)
	var peak := 0.0
	for sample in samples:
		peak = maxf(peak,maxf(absf(sample.x),absf(sample.y)))
	if player != null: player.stop()
	await ui.seconds(0.15)
	capture.clear_buffer()
	# Independently select the original PAC clip. Positive control proves that this mixer
	# can produce an observable signal even when the game failed to submit its own.
	var reference := AudioStreamPlayer.new()
	reference.bus = &"SystemVoice"
	reference.stream = expected
	root.add_child(reference)
	reference.play()
	await ui.seconds(0.52)
	var calibration := drain(capture)
	reference.stop()
	reference.queue_free()
	return {"clip":clip,"packets_match":identity,"system_voice_bus":player != null and player.bus == &"SystemVoice",
		"exclusive_player":exclusive,"peak":peak,"frames":samples.size(), "reference_onset":onset(calibration),
		"correlation":correlation(samples,calibration),"discarded":capture.get_discarded_frames()}

func bonus() -> void:
	if not FileAccess.file_exists("user://game/system/slideshowbar.spm"):
		observe("06", "bonus:tabs", "unverified", "missing_installed_game", {})
		return
	Settings.new().set_values({"ui_language":locale,"system_voice_enabled":545})
	var app = preload("res://app/main.tscn").instantiate()
	root.add_child(app)
	await ui.frames(3)
	app._extra()
	var extra = app._screen
	if not extra is Extra:
		observe("06","bonus:tabs","unverified","bonus_unavailable",{})
		app.queue_free()
		await process_frame
		return
	await ui.seconds(1)
	var bus := AudioServer.get_bus_index(&"SystemVoice")
	if bus < 0:
		observe("06","bonus:tabs","unverified","audio_bus_unavailable",{})
		app.queue_free()
		await process_frame
		return
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 2
	var effect := AudioServer.get_bus_effect_count(bus)
	AudioServer.add_bus_effect(bus,capture)
	var details := {}
	var ok := true
	var valid := true
	for tab: String in ["music","cg"]:
		if app.get("_menu_voice") != null: app.get("_menu_voice").stop()
		await ui.seconds(0.15)
		capture.clear_buffer()
		await touch(Vector2(1700 if tab == "music" else 1450,60))
		var got := await sound_probe(app,capture,SOUND[tab])
		got["tab_reached"] = extra.tab() == (1 if tab == "music" else 0)
		details[tab] = got
		valid = valid and got.tab_reached and got.exclusive_player and got.reference_onset >= 0 and got.discarded == 0
		ok = ok and got.packets_match and got.system_voice_bus and got.peak > 0.002 and got.correlation > 0.94
	# Calibration has stopped. The same active tab, and a change while voices
	# are disabled, must produce no NEW SystemVoice (not merely keep the same resource).
	for negative: String in ["same_cg","mute"]:
		await ui.seconds(0.18)
		capture.clear_buffer()
		if negative == "mute":
			app._settings.set_value("system_voice_enabled",546)
		await touch(Vector2(1450 if negative == "same_cg" else 1700,60))
		await ui.seconds(0.42)
		var quiet := drain(capture)
		var tab_ok: bool = extra.tab() == (0 if negative == "same_cg" else 1)
		details[negative] = {"tab_reached":tab_ok, "frames":quiet.size(),"onset":onset(quiet)}
		valid = valid and tab_ok and quiet.size()>0
		ok = ok and onset(quiet)<0
	AudioServer.remove_bus_effect(bus,effect)
	observe("06","bonus:tabs","unverified" if not valid else ("match" if ok else "divergent"),
		"stream_packets_and_exclusive_bus_pcm",details)
	app.queue_free()
	await process_frame
