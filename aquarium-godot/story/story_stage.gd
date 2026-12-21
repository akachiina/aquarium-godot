extends RefCounted
## The one model of what is on screen and when: it runs a beat's cues over time.
## A click ends only the waits the script allows it to; skipping and loading end everything. Every way
## reaches the same state.
##
## Layer motion follows the original's per-layer queue: a queued change waits for the one before it on the
## same property, and a "sync" holds the queue until the layer is still.

signal sound_requested(name: String, volume: int)
signal script_voice_requested(name: String, character: int, volume: int)
signal loop_requested(channel: int, name: String, target: int, initial: int, seconds: float)
signal fade_out_requested(channel: int, seconds: float) # a loop channel, or MUSIC_CHANNEL
signal music_volume_requested(percent: int, seconds: float)
signal music_fade_play_requested(track: int, from_percent: int, to_percent: int, seconds: float)
signal authored_feedback(action: String, detail: Dictionary)
signal restored # ephemeral renderer history must not cross a load or rollback

const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
var audit_presentation := false

const PerfCapture := preload("res://diagnostics/performance_capture.gd")
const ObjectGroups := preload("res://story/object_groups.gd")
const StandTable := preload("res://story/story_stand_table.gd")
const SCREEN := Vector2(1920, 1080)
const SCREEN_TARGET := -999 # tween and jitter target for the whole picture
const MUSIC_CHANNEL := -1000

# Persistent picture and sound state.
var portraits_hidden := false
var expression_portraits := {} # stand character -> last expression, including timed @h changes
var window := false
var background: Variant = null # {row, x, y, zoom, gray}
var layers := {} # id -> {kind, row|name+page, x, y, scale_x, scale_y, angle, alpha, pulse?}
var fade := 0.0 # black cover
var flash := 0.0 # white cover of Flash (0xE9): rises to its intensity and falls back, over the picture
var loops := {} # channel -> sample name
var loop_levels := {} # channel -> non-default script target in percent
var music := -1
var music_asset := "" # mounted mod music; stock bgm.dat tracks use the integer above
## The music's level in percent and the voices' (the engine variables BGM音量 and ボイス音量): the first goes back to
## 100 with each track, the second stays until the script sets it.
var music_volume := 100
var voice_volume := 100
var ended := false
var input_locked := false # DisableInput/EnableInput: the script holds the player's menus and skipping back
var screen_zoom := 1.0 # the whole picture, about the screen's centre
# BlurZoom's afterimage (残像): the weight of the new picture in 1/256 (256 is off) and how many pixels the
# accumulated one grows to each side per pass (FUN_006a5d30).
var blur_level := 256.0
var blur_zoom := 0.0
var _groups := ObjectGroups.new() # hearts, sparkles, rain (CScriptObjectGroup)
# CONFIG's screen effect speed (row 255), 0 to 32: fades, flashes and rule wipes last (32 - speed) / 16 of what
# the script says, so the default 16 changes nothing (every CFade, CCrossFade, CRuleFade... constructor does
# (0x20 - DAT_009b15cc) * frames >> 4, e.g. FUN_006cfbe0).
var effect_speed := 16
var stand_speed: int: # CONFIG's speed for standing sprite effects, 0 to 32
	get:
		return _stands.speed
	set(value):
		_stands.speed = clampi(value, 0, 32)
# Passing effects.
var transition: Variant = null # {from, frames, elapsed} to crossfade, or {rule, frames, elapsed, close} with black
var mosaic_level := 0 # 0..256, white and coarse at 256; never kept in a save

var _stands := StandTable.new()
var _awaited: Variant = null # the place whose sprite the timeline waits for, -1 for all
var _observe_expression := Callable() # only set on speculative stages
var _later: Array[Dictionary] = [] # {left, change}: expression changes waiting for their time
var _cues: Array = []
var _cursor := 0
var _blocked := 0.0 # frames the timeline still waits
var _sound_left: Array[float] = [] # frames the effects started so far still sound, for WaitSE
var _music_left := 0.0 # frames the music's fade-out still has, for WaitBGM
var _clickable := false # a click may end that wait
var _waiting := false # the timeline waits for the layers to be still
var _tweens: Array[Dictionary] = []
var _jitters: Array[Dictionary] = []
var _screen_shake_random := RandomNumberGenerator.new()
var _queues := {} # layer id -> cues not started yet
var _pulse_clocks := {} # layer id -> {pulse|sway|drift: frames since it began}
var _ages := {} # effect layer id -> frames its .spm sequence has been running
var _movie_ages := {} # movie layer id -> engine frames it has played (the model's clock, not the decoder's)
var _awaited_movie := -1 # the movie the timeline waits for
var _captured := {} # [layer, axis, symbol] -> what a standing sprite's position read as
var _awaited_object := -1 # the layer whose finite motion the timeline waits for
var _awaited_fade := -1 # the layer whose fade the timeline waits for
var _awaited_shake := -1 # the layer whose shake the timeline waits for
var _movie_click := false # a click may end that wait
## Planes other than the one the viewer looks at (0): each is a stage of its own, drawn over this one
## through the mask picture it holds. plane_offset shifts what its layers, background and stands show.
var plane_offset := Vector2.ZERO
var _planes := {} # plane number -> stage
var _committed := {}


func _init() -> void:
	_committed = picture()


## What is drawn: a plain copy, safe to keep while this stage moves on.
func picture() -> Dictionary:
	var shown := {"background": background.duplicate() if background != null else null,
		"layers": layers.duplicate(true), "stands": _stands.picture(), "fade": fade, "offsets": {}}
	if flash > 0.0:
		shown["flash"] = flash
	if screen_zoom != 1.0:
		shown["screen_zoom"] = screen_zoom
	if blur_level < 256.0:
		shown["blur"] = {"level": blur_level, "zoom": blur_zoom}
	if not _groups.groups.is_empty():
		shown["groups"] = _groups.picture()
	if plane_offset != Vector2.ZERO:
		shown["plane_offset"] = plane_offset
	if not _planes.is_empty():
		shown["planes"] = {}
		for number: int in _planes:
			shown.planes[number] = _planes[number].picture()
	if transition != null and transition.has("rule"):
		shown["wipe"] = {"rule": transition.rule, "progress": wipe_progress()}
		if transition.close:
			shown.fade = 0.0 # the rule image is still bringing the cover in
			shown.erase("flash")
	for id: int in _pulse_clocks:
		_animate(shown.layers[id], _pulse_clocks[id])
	for id: int in _ages:
		shown.layers[id]["age"] = _ages[id]
	for id: int in _movie_ages:
		shown.layers[id]["age"] = _movie_ages[id]
	for jitter: Dictionary in _jitters:
		if jitter.has("direction"):
			shown.offsets[jitter.target] = StandTable.shake_offset(jitter.direction, jitter.size, jitter.period,
				jitter.frames, jitter.elapsed)
			continue
		if jitter.has("offsets"):
			shown.offsets[jitter.target] = jitter.offsets[int(jitter.elapsed)]
			continue
		var phase := int(jitter.elapsed / jitter.period) % 4
		var side := 1.0 if phase == 0 else -1.0 if phase == 2 else 0.0
		# Screen shake uses an integer decay; layer shakes have their own clock and curve.
		var strength: int = jitter.strength
		var amplitude := strength - int(float(strength) * floorf(jitter.elapsed) / float(jitter.frames))
		shown.offsets[jitter.target] = Vector2.ONE * amplitude * side
	return shown


## A layer's motions without an end, each by its own clock.
func _animate(layer: Dictionary, clocks: Dictionary) -> void:
	if layer.has("shake"):
		var shake: Dictionary = layer.shake
		var offset := StandTable.shake_offset(int(shake.direction), int(shake.size), int(shake.frames), 0, clocks.shake)
		layer.x += offset.x
		layer.y += offset.y
	if layer.has("raster"):
		layer["wave"] = wave_at(layer.raster, clocks.raster)
	if layer.has("pulse"):
		var pulse: Dictionary = layer.pulse
		var tick := floori(float(clocks.pulse))
		var base_x := int(float(layer.scale_x) * 256.0)
		var base_y := int(float(layer.scale_y) * 256.0)
		var x := _swing_sample(int(pulse.from_x), int(pulse.x), int(pulse.frames), tick)
		var y := _swing_sample(int(pulse.from_y), int(pulse.y), int(pulse.frames), tick)
		layer.scale_x = (base_x * x / 256) / 256.0
		layer.scale_y = (base_y * y / 256) / 256.0
	if layer.has("sway"):
		var age := floori(float(clocks.sway))
		if age > 0:
			var sway: Dictionary = layer.sway
			layer.angle = _sway_units(sway, int(sway.phase) + age) * 360.0 / 65536.0
	if layer.has("drift"):
		_apply_drift(layer, clocks.drift)


func _apply_drift(layer: Dictionary, clock: float) -> void:
	var drift: Dictionary = layer.drift
	var ramp: float = drift.ramp
	var travelled: float = clock - ramp / 2.0 if clock >= ramp else clock * clock / (2.0 * ramp)
	layer.x += drift.x * travelled
	layer.y += drift.y * travelled


func _stop_drift(id: int) -> void:
	var layer: Dictionary = layers[id]
	if not layer.has("drift"):
		return
	# The original integrates velocity into the position (FUN_006a35f0); a new velocity
	# or an absolute move starts from the position reached so far.
	_apply_drift(layer, _pulse_clocks[id].drift)
	layer.erase("drift")
	_restart_clock(id, "drift")


## Starts the clock of one endless motion, or drops it with the motion; the others run on.
func _restart_clock(id: int, kind: String) -> void:
	var clocks: Dictionary = _pulse_clocks.get(id, {})
	if layers[id].has(kind):
		clocks[kind] = 0.0
	else:
		clocks.erase(kind)
	if clocks.is_empty():
		_pulse_clocks.erase(id)
	else:
		_pulse_clocks[id] = clocks


## A coordinate given relative to the camera, as it is now.
## A layer's coordinate: a number, the camera plus an offset, or a standing sprite's live offset plus
## one. The sprite's is read once per layer and kept, as the engine's script keeps the number it read.
func _in_world(value: Variant, axis: String, id := -1) -> float:
	if value is Dictionary and value.has("stand"):
		var key := [id, axis, value]
		if id >= 0 and _captured.has(key):
			return _captured[key]
		var target := _stands.target_offset(int(value.stand), axis)
		var at := target + float(value.offset)
		if not value.get("target", false):
			var shown: Dictionary = _stands.picture().get(int(value.stand), {})
			at = float(shown.get(axis, 0.0)) + value.offset
		if value.get("minus_target", false):
			at -= target
		if value.has("minus"):
			at -= background[value.minus] if background != null else 0.0
		if id >= 0:
			_captured[key] = at
		return at
	if value is Dictionary:
		return value.offset + (background[axis] if background != null else 0.0)
	return value


## Everything that must be identical however the timeline was finished.
func state() -> Dictionary:
	var kept := {"window": window, "background": background.duplicate() if background != null else null,
		"layers": layers.duplicate(true), "stands": _stands.state(), "fade": fade, "loops": loops.duplicate(), "music": music,
		"ended": ended}
	if not expression_portraits.is_empty():
		kept["expression_portraits"] = expression_portraits.duplicate()
	if portraits_hidden:
		kept["portraits_hidden"] = true
	if not music_asset.is_empty():
		kept["music_asset"] = music_asset
	if music_volume != 100:
		kept["music_volume"] = music_volume # left out at the default, so recorded states keep their shape
	if not loop_levels.is_empty():
		kept["loop_levels"] = loop_levels.duplicate()
	if voice_volume != 100:
		kept["voice_volume"] = voice_volume
	if input_locked:
		kept["input_locked"] = true # left out when off, so recorded states keep their shape
	if flash > 0.0:
		kept["flash"] = flash
	if screen_zoom != 1.0:
		kept["screen_zoom"] = screen_zoom
	if blur_level < 256.0:
		kept["blur"] = [blur_level, blur_zoom]
	if not _groups.groups.is_empty():
		kept["groups"] = _groups.state()
	if plane_offset != Vector2.ZERO:
		kept["plane_offset"] = [plane_offset.x, plane_offset.y]
	if not _planes.is_empty():
		kept["planes"] = {}
		for number: int in _planes:
			kept.planes[number] = _planes[number].state()
	return kept


func restore(saved: Dictionary) -> void:
	window = saved.window
	portraits_hidden = saved.get("portraits_hidden", false)
	expression_portraits = saved.get("expression_portraits", {}).duplicate()
	background = saved.background.duplicate() if saved.background != null else null
	layers = saved.layers.duplicate(true)
	_stands.restore(saved.get("stands", {}))
	fade = saved.fade
	flash = saved.get("flash", 0.0)
	loops = saved.loops.duplicate()
	loop_levels = saved.get("loop_levels", {}).duplicate()
	music = saved.music
	music_asset = saved.get("music_asset", "")
	music_volume = saved.get("music_volume", 100)
	voice_volume = saved.get("voice_volume", 100)
	ended = saved.ended
	input_locked = saved.get("input_locked", false)
	screen_zoom = saved.get("screen_zoom", 1.0)
	var blurred: Array = saved.get("blur", [256.0, 0.0])
	blur_level = blurred[0]
	blur_zoom = blurred[1]
	_groups.restore(saved.get("groups", {}))
	var offset: Array = saved.get("plane_offset", [0.0, 0.0])
	plane_offset = Vector2(offset[0], offset[1])
	_planes.clear()
	for number: Variant in saved.get("planes", {}):
		_plane_stage(int(number)).restore(saved.planes[number])
	_clear_passing()
	_cues = []
	_cursor = 0
	_pulse_clocks.clear()
	_ages.clear()
	_movie_ages.clear()
	for id: int in layers:
		if layers[id].kind == "movie":
			_movie_ages[id] = float(layers[id].frames) # a restored movie rests on its last picture
		if layers[id].kind == "spm":
			_ages[id] = 0.0
		if layers[id].has("pulse") and not layers[id].pulse.has("fixed_point"):
			# Legacy ScaleSwingObject overwrote the base with its minimum.
			var old: Dictionary = layers[id].pulse
			if is_equal_approx(float(layers[id].scale_x), float(old.from_x)):
				layers[id].scale_x = 1.0
			if is_equal_approx(float(layers[id].scale_y), float(old.from_y)):
				layers[id].scale_y = 1.0
			layers[id]["pulse"] = _fixed_pulse(int(old.frames), float(old.from_x) * 100.0,
				float(old.from_y) * 100.0, float(old.x) * 100.0, float(old.y) * 100.0)
		if layers[id].has("sway") and not layers[id].sway.has("phase"):
			# Older renderer states kept a cosine offset, not the native integer phase.
			var sway: Dictionary = layers[id].sway
			sway["phase"] = _sway_start(sway, float(layers[id].angle))
		for kind: String in ["pulse", "sway", "drift", "shake", "raster"]:
			_restart_clock(id, kind)
	_committed = picture()
	restored.emit()


## state() as it will be once all running motion has arrived.
func settled_state() -> Dictionary:
	var copy: RefCounted = get_script().new()
	copy.restore(state())
	copy._tweens.assign(_tweens.duplicate(true))
	copy._queues = _queues.duplicate(true)
	copy.complete()
	return copy.state()


## Starts a beat's cues. Motion still running from earlier beats carries on.
func play(cues: Array) -> void:
	_run_remaining(true)
	_cues = cues
	_cursor = 0
	_dispatch(true)


## True while cues still hold the text back.
func busy() -> bool:
	return _blocked > 0.0 or _waiting or _awaited != null or _awaited_movie >= 0 or _awaited_object >= 0 \
		or _awaited_fade >= 0 or _awaited_shake >= 0 or _cursor < _cues.size()


## True while anything is on its way somewhere. Pulses, which never end, are reported by pulsing().
func animating() -> bool:
	return busy() or not _tweens.is_empty() or not _jitters.is_empty() or not _queues.is_empty() \
		or transition != null or _stands.changing() or not _later.is_empty() or _movie_playing()


func pulsing() -> bool:
	return not _pulse_clocks.is_empty() or not _ages.is_empty() or not _groups.groups.is_empty() or _stands.endless()


func advance(frames: float) -> void:
	var left := frames
	while left > 0.0:
		var step := _next_event(left)
		_move(step)
		left -= step
		_pump()
		if _blocked > 0.0:
			_blocked -= step
			if _blocked <= 0.001:
				_blocked = 0.0
				_committed = picture()
				_dispatch(true)
		elif _waiting and not _layers_moving() and not _stands.moving(-1) and not _planes_moving():
			_waiting = false
			_dispatch(true)
		elif _awaited != null and not _stands.moving(_awaited):
			_awaited = null
			_dispatch(true)
		elif _awaited_movie >= 0 and _movie_done(_awaited_movie):
			_awaited_movie = -1
			_dispatch(true)
		elif _awaited_object >= 0 and not _object_moving(_awaited_object):
			_awaited_object = -1
			_dispatch(true)
		elif _awaited_fade >= 0 and not _fading(_awaited_fade):
			_awaited_fade = -1
			_dispatch(true)
		elif _awaited_shake >= 0 and not _property_moving(_awaited_shake, "jitter"):
			_awaited_shake = -1
			_dispatch(true)
	if not busy():
		_committed = picture()


## RasterXObject uses integer counters. FUN_0061aa00 adds the current speed to the
## phase before advancing the counters; each speed unit is 64 of 65536 parts of a turn.
static func wave_at(raster: Dictionary, age: float) -> Dictionary:
	var ramp := maxi(int(raster.frames), 1)
	var ticks := maxi(floori(age), 0)
	var rising := mini(ticks, ramp)
	var speed := int(raster.speed)
	var phase := (ticks - rising) * speed
	for tick in rising:
		phase += speed * tick / ramp
	return {"amplitude": int(raster.amplitude) * rising / ramp, "frequency": raster.frequency,
		"clock": (64 * phase) & 0xFFFF}


## Native swing kernel (0x6a2e80), shared by angle and scale, uses a Q10 sine table.
static func _swing_sample(from: int, to: int, period: int, tick: int) -> int:
	var phase := posmod(tick, period) * 65536 / period
	var sample := int(1024.0 * sin(TAU * phase / 65536.0))
	var span := to - from
	return to - (span + ((span * sample + 512) >> 10)) / 2


static func _sway_units(sway: Dictionary, tick: int) -> int:
	return _swing_sample(int(float(sway.from_deg) * 65536.0 / 360.0),
		int(float(sway.to_deg) * 65536.0 / 360.0), int(sway.frames), tick)


static func _fixed_pulse(period: int, from_x: float, from_y: float, x: float, y: float) -> Dictionary:
	return {"frames": period, "from_x": int(from_x * 256.0 / 100.0),
		"from_y": int(from_y * 256.0 / 100.0), "x": int(x * 256.0 / 100.0),
		"y": int(y * 256.0 / 100.0), "fixed_point": true}


## The earliest native phase whose integer angle is closest to the current one.
static func _sway_start(sway: Dictionary, angle: float) -> int:
	var target := int(angle * 65536.0 / 360.0)
	var best := 0
	var distance := absi(_sway_units(sway, 0) - target)
	for tick in range(1, int(sway.frames)):
		if distance == 0:
			break
		var difference := absi(_sway_units(sway, tick) - target)
		if difference < distance:
			distance = difference
			best = tick
	return best


## How much of the picture a running rule transition lets through, 0 to 1.
func wipe_progress() -> float:
	var done := clampf(transition.elapsed / float(transition.frames), 0.0, 1.0)
	return 1.0 - done if transition.get("close", false) else done


## PlayMovie takes primary/secondary presses even when the surrounding script disabled
## narrative input. An ordinary movie object waiting for completion is not such a modal.
func full_movie_takes_input() -> bool:
	return _awaited_movie >= 0 and _movie_click and layers[_awaited_movie].get("full", false)


## The player's click while the text is held back. Transitions and motions are waited for to the end.
func click() -> void:
	if _awaited_movie >= 0 and _movie_click:
		_movie_ages[_awaited_movie] = float(layers[_awaited_movie].frames)
		_awaited_movie = -1
		_committed = picture()
		_dispatch(true)
		return
	if _blocked > 0.0 and _clickable:
		_blocked = 0.0
		_committed = picture()
		_dispatch(true)


## Runs the timeline until the text is free, without a player: motion in the background goes on.
func finish_blocking() -> void:
	while busy():
		advance(_next_event(maxf(_blocked, 1.0)))


## Skip: apply every remaining cue and land all motion on its target.
func complete() -> void:
	_run_remaining(false)
	_finish_movies()
	_settle_layers()
	_stands.land(-1)
	_groups.finish_fades()
	for tween: Dictionary in _tweens:
		_apply(tween, tween.to)
	for plane: Variant in _planes.values():
		plane.complete()
	_clear_passing()
	_committed = picture()


func _run_remaining(audible: bool) -> void:
	_stop_waiting() # the wait the timeline is in ends first: what follows reads a stage where it is over
	while _cursor < _cues.size():
		_run(_cues[_cursor], audible)
		_cursor += 1
		_stop_waiting()
	_stop_waiting()
	_blocked = 0.0
	_express_all()


## The original suppresses the dialogue face when the speaker's own stand is present
## (CFace, FUN_00668880). The backlog has no such suppression.
func window_portrait(line: Dictionary) -> String:
	if not window or portraits_hidden or str(line.get("portrait", "")).is_empty():
		return ""
	var speaker := int(line.get("portrait_character", -1))
	if _stands.has_character(speaker):
		return ""
	return str(expression_portraits.get(str(speaker), line.portrait))


func observe_expressions(observer: Callable) -> void:
	_observe_expression = observer
	for plane: Variant in _planes.values():
		plane.observe_expressions(observer)


func _express(change: Dictionary, composed := false) -> void:
	if change.has("portrait"):
		expression_portraits[str(change.character)] = change.portrait
	_stands.express(change, composed)
	if _observe_expression.is_valid():
		_observe_expression.call(_stands.picture(), str(change.get("portrait", "")))


## Whatever was still waiting for its time happens now.
func _express_all() -> void:
	for waiting: Dictionary in _later:
		_express(waiting.change)
	_later.clear()


## Skipping lands whatever was being waited for.
func _stop_waiting() -> void:
	if _waiting or _blocked > 0.0: # a timed wait is time too: what moved during it has arrived
		_settle_layers()
		_stands.land(-1)
		_waiting = false
	if _awaited != null:
		_stands.land(_awaited)
		_awaited = null
	if _awaited_movie >= 0:
		_movie_ages[_awaited_movie] = float(layers[_awaited_movie].frames)
		_awaited_movie = -1
	if _awaited_object >= 0 or _awaited_fade >= 0:
		_settle_layers()
		_awaited_object = -1
		_awaited_fade = -1
	if _awaited_shake >= 0:
		_jitters = _jitters.filter(func(jitter: Dictionary) -> bool: return jitter.target != _awaited_shake)
		_awaited_shake = -1


## Skipping and restoring leave every movie on its last picture; none is decoded on the way.
func _finish_movies() -> void:
	for id: int in _movie_ages:
		_movie_ages[id] = float(layers[id].frames)
	_awaited_movie = -1


func _movie_done(id: int) -> bool:
	return not layers.has(id) or layers[id].kind != "movie" or _movie_ages.get(id, 0.0) >= layers[id].frames


func _movie_playing() -> bool:
	return _movie_ages.keys().any(func(id: int) -> bool: return not _movie_done(id))


func _clear_passing() -> void:
	_tweens.clear()
	_jitters.clear()
	_queues.clear()
	_later.clear()
	transition = null
	mosaic_level = 0
	_sound_left.clear()
	_music_left = 0.0
	_blocked = 0.0
	_waiting = false
	_awaited = null
	_awaited_movie = -1
	_awaited_object = -1
	_awaited_fade = -1
	_awaited_shake = -1


func _dispatch(audible: bool) -> void:
	while _blocked <= 0.0 and not _waiting and _awaited == null and _awaited_movie < 0 and _awaited_object < 0 \
			and _awaited_fade < 0 and _awaited_shake < 0 and _cursor < _cues.size():
		var cue: Dictionary = _cues[_cursor]
		_cursor += 1
		_run(cue, audible, true)
	if not busy():
		_committed = picture()


static func transition_frames(frames: int, speed: int) -> int:
	return (32 - speed) * frames / 16


func _run(cue: Dictionary, audible: bool, live := false) -> void:
	if audit_presentation and FidelityTrace.enabled:
		FidelityTrace.cue("presentation_dispatched", cue)
	if PerfCapture.current != null and not cue.has("plane"):
		PerfCapture.current.cue_run(cue.c)
	if cue.has("plane"):
		_run_on_plane(cue, audible)
		return
	var length := int(cue.get("frames", 0))
	if str(cue.c) in ["crossfade", "wipe", "flash", "fade", "mosaic_reveal"]:
		length = transition_frames(length, effect_speed)
	var blocks := bool(cue.get("wait", false))
	var id := int(cue.get("id", 0))
	match str(cue.c):
		"portraits":
			portraits_hidden = cue.hidden
		"window":
			window = cue.open
		"wait":
			_committed = picture()
			blocks = true
		"crossfade":
			# Before creating a crossfade, FUN_005a1140 ends the active screen filter counter.
			# B4(0, 0) does this too: aqu_03_04 uses it to swap the picture at solid white.
			if transition == null:
				for tween: Dictionary in _tweens:
					if tween.path == ["flash", "filter"]:
						_apply(tween, tween.to)
						_tweens.erase(tween)
						break
			if length > 0:
				transition = {"from": _committed, "frames": length, "elapsed": 0.0}
				if cue.has("mask"): # RuleCrossFade: the new picture comes in through RuleNN.fil
					transition.merge({"mask": cue.mask, "invert": cue.get("invert", false),
						"flip_x": cue.get("flip_x", false), "flip_y": cue.get("flip_y", false)})
			# The picture being faded in carries no black cover.
			_drop_tweens(["fade"])
			fade = 0.0
		"mosaic_reveal":
			# CMosaicFade colors and reduces the uncovered picture in its own pass.
			_drop_tweens(["fade"])
			_drop_tweens(["flash"])
			fade = 0.0
			flash = 0.0
			mosaic_level = 256 if length > 0 else 0
			_tween(["mosaic_level"], 256.0, 0.0, length)
		"wipe":
			var close := bool(cue.get("close", false))
			if length > 0:
				transition = {"rule": cue.rule, "frames": length, "elapsed": 0.0, "close": close,
					"invert": cue.get("invert", false), "white": cue.get("white", false),
					"flip_x": cue.get("flip_x", false), "flip_y": cue.get("flip_y", false)}
			_drop_tweens(["fade", "flash"])
			var white := bool(cue.get("white", false))
			fade = 1.0 if close and not white else 0.0
			flash = 1.0 if close and white else 0.0
		"screen_zoom":
			_tween(["screen_zoom"], screen_zoom, cue.zoom / 100.0, length)
		"group":
			_groups.create(id, cue.name, cue.from, cue.to)
		"group_set":
			var values: Array = cue.values.duplicate()
			if cue.field in ["clip", "area"]: # x1, y1, x2, y2; a macro may give them from a sprite's place
				for index in values.size():
					values[index] = roundi(_in_world(values[index], "x" if index % 2 == 0 else "y"))
			_groups.configure(id, cue.field, values)
		"group_fade":
			_groups.fade(id, cue.alpha / 100.0, length)
		"group_remove":
			_groups.remove(id)
		"blur":
			_tween(["blur_level"], blur_level, float(cue.level), length)
			_tween(["blur_zoom"], blur_zoom, float(cue.zoom), length)
		"flash":
			_tween(["flash"], flash, cue.to / 100.0, length)
		"filter_flash":
			# Keep the Flash filter distinguishable from the CFade cover while it is moving.
			# Both still draw and save through the same white cover.
			_drop_tweens(["flash"])
			_tween(["flash", "filter"], flash, cue.to / 100.0, length)
		"visual_flash":
			# FUN_0065db70 scales a background's own color counter, not the screen transition clock.
			if background == null:
				return
			_tween(["background", "white_level"], float(background.get("white_level", 0)),
				float(int(cue.to * 256.0 / 100.0)), length)
		"fade":
			if cue.to == 0 and fade == 0.0 and flash == 0.0:
				if cue.get("white", false):
					flash = 1.0 # a flash-in starts from white
				else:
					fade = 1.0 # A fade-in starts from black.
			_tween(["fade"], fade, cue.to / 100.0, length)
			if cue.to == 0 and flash > 0.0:
				_tween(["flash"], flash, 0.0, length) # a white cover (FlashOut) comes off the same way
		"background":
			_drop_tweens(["background"])
			_drop_tweens(["screen_zoom"]) # seen on the original: the new picture comes at 100 %
			screen_zoom = 1.0
			background = {"row": cue.row, "x": cue.x, "y": cue.y, "zoom": cue.zoom, "gray": cue.gray}
			if cue.get("warm", false):
				background["warm"] = true
		"zoom":
			if background != null:
				background.zoom = cue.zoom
		"pan":
			if background != null:
				for axis in ["x", "y"]:
					var target: Variant = cue[axis]
					if target is Dictionary:
						target = background[axis] + target.offset
					_tween(["background", axis], background[axis], target, length, cue.get("ease", 0))
		"shake":
			_screen_shake(cue.strength, length, cue.period)
			if live and length > 0 and int(cue.strength) != 0 and authored_feedback.has_connections():
				authored_feedback.emit("screen_shake", {"frames": length, "strength": absi(int(cue.strength))})
		"layer":
			_forget_layer(id)
			layers[id] = _new_layer("cg", cue.x, cue.y)
			layers[id]["row"] = cue.row
			if cue.get("warm", false):
				layers[id]["warm"] = true
		"icon":
			_forget_layer(id)
			layers[id] = _new_layer("spm", _in_world(cue.x, "x", id), _in_world(cue.y, "y", id))
			layers[id]["name"] = cue.name
			layers[id]["page"] = cue.page
			if cue.get("screen", false):
				layers[id]["screen"] = true # drawn in screen coordinates, not the camera's world
			if cue.has("cell"):
				layers[id]["cell"] = cue.cell # a fixed entry of the sequence, not its animation
			layers[id]["alpha"] = 1.0 if cue.get("visible_on_create", false) else 0.0
			_ages[id] = 0.0
		"movie":
			blocks = false # The movie owns its wait; a second duration timer would survive a manual skip.
			_forget_layer(id)
			layers[id] = _new_layer("movie", cue.x, cue.y)
			for field: String in ["name", "media", "frames", "w", "h", "scale"]:
				layers[id][field] = cue[field]
			for field: String in ["full", "volume", "color", "poster"]: # optional movie presentation fields
				if cue.has(field):
					layers[id][field] = cue[field]
			_movie_ages[id] = 0.0 if audible else float(cue.frames)
			if cue.get("wait", false) and audible:
				_awaited_movie = id # PlayMovie holds the script until the video is over
				_movie_click = true # the native movie state (0x636d60) accepts an input edge, independent of Skip mode
		"movie_wait":
			if layers.has(id) and not _movie_done(id):
				_awaited_movie = id
				_movie_click = cue.click
		"input":
			input_locked = cue.locked
		"plane_drop":
			_planes.erase(int(cue.number))
		"plane_move":
			_tween(["plane_offset", "x"], plane_offset.x, cue.x, length)
			_tween(["plane_offset", "y"], plane_offset.y, cue.y, length)
		"object":
			_forget_layer(id)
			layers[id] = _new_layer("object", cue.x, cue.y)
			layers[id]["name"] = cue.name
			layers[id]["mask"] = cue.mask # a picture whose alpha shows the plane through it, drawn by nobody
			if cue.get("packed_texture", false):
				layers[id]["packed_texture"] = true
				layers[id]["behind_sprites"] = cue.behind_sprites
		"wait_object":
			if _object_moving(id):
				_awaited_object = id
		"wait_fade":
			if layers.has(id) and _fading(id):
				_awaited_fade = id
		"wait_shake":
			if layers.has(id) and _property_moving(id, "jitter"):
				_awaited_shake = id
		"remove":
			for key: int in layers.keys():
				if id == -1 or key == id:
					_forget_layer(key)
					layers.erase(key)
		"move", "scale", "rotate", "alpha", "jitter", "sway", "drift", "raster":
			if layers.has(id):
				if cue.queue and (_queues.has(id) or _property_moving(id, cue.c)):
					_queues.get_or_add(id, []).append(cue)
				else:
					_start(cue)
		"mirror": # flipped at once, about the layer's own origin
			if layers.has(id):
				layers[id]["mirror_x"] = cue.x
				layers[id]["mirror_y"] = cue.y
		"sync":
			if _queues.has(id) or _layer_moving(id):
				_queues.get_or_add(id, []).append(cue)
		"pulse":
			if layers.has(id):
				if length > 0:
					layers[id]["pulse"] = _fixed_pulse(length, float(cue.from_x), float(cue.from_y),
						float(cue.x), float(cue.y))
				else:
					layers[id].erase("pulse")
				_restart_clock(id, "pulse")
			blocks = false
		"wait_motion":
			_waiting = _layers_moving() or _stands.moving(-1)
		"stand", "stand_erase", "stand_move", "stand_scale", "stand_sway", "stand_shake":
			var placed := cue
			if cue.c == "stand_move":
				for axis in ["x", "y"]:
					if cue[axis] is Dictionary and cue[axis].has("stand"):
						if is_same(placed, cue):
							placed = cue.duplicate()
						placed[axis] = _in_world(cue[axis], axis)
			_stands.run(placed, _composing(), Vector2(background.x, background.y) if background != null else Vector2.ZERO)
			if blocks and _stands.moving(cue.place):
				_awaited = cue.place
			blocks = false
		"expression":
			if cue.at > 0:
				_later.append({"left": cue.at * 0.6, "change": cue}) # centiseconds to frames
			else:
				_express(cue, _composing())
		"stand_wait":
			if cue.finish:
				_stands.land(cue.place)
			elif _stands.moving(cue.place):
				_awaited = cue.place
		"sound":
			if length > 0:
				_sound_left.append(float(length)) # the importer measured the file; WaitSE waits for it
			if audible:
				sound_requested.emit(cue.name, int(cue.get("volume", 100)))
				if live and int(cue.get("volume", 100)) > 0 and authored_feedback.has_connections():
					authored_feedback.emit("sound_effect", {"id": str(cue.name)})
		"voice":
			if audible:
				script_voice_requested.emit(cue.name, int(cue.character), voice_volume)
		"wait_screen":
			# WaitVisual (FUN_0065df90): wait mode 0x100 until what the screen is doing is done.
			length = ceili(_screen_left())
			blocks = true
		"wait_sound":
			# WaitSE (FUN_00656f30): wait mode 0x400 until the effects started so far have ended.
			length = ceili(_sound_left.reduce(func(most: float, left: float) -> float: return maxf(most, left), 0.0))
			blocks = true
		"cancel_auto":
			pass # the screen reads it from the step, like cancel_skip
		"cancel_skip":
			pass # the screen reads it from the step: skipping is not the stage's business
		"progress", "read_check", "autosave", "cancel_jump", "menu":
			pass # the screen hands them to the global progress from the step; nothing is drawn
		"music_volume":
			# BGMFade (FUN_00640e50) stores the level in the engine variable BGM音量 and has the music object move to
			# it over the time given.
			music_volume = int(cue.volume)
			if audible:
				music_volume_requested.emit(music_volume, length / 60.0)
		"voice_volume":
			voice_volume = int(cue.volume) # SetVoiceVolume (FUN_0065e8e0): the level of the voices played from now on
		"wait_music":
			# WaitBGM(-1) (FUN_006411b0, wait mode 0x1000): until the music has stopped. Every scripted use follows
			# a BGMFadeOut, so what is left of that fade is the wait.
			length = ceili(_music_left)
			blocks = true
		"loop":
			# SEFadePlay with the script's default flags leaves an active channel alone.
			var key: int = cue.key
			if not loops.has(key):
				var target := int(cue.get("volume", 100))
				loops[key] = cue.name
				if target != 100:
					loop_levels[key] = target
				if audible:
					loop_requested.emit(key, cue.name, target, int(cue.get("from", target)), length / 60.0)
		"loop_stop":
			for key: int in loops.keys():
				if cue.key < 0 or key == cue.key:
					if live and length > 0:
						fade_out_requested.emit(key, length / 60.0)
					loops.erase(key)
					loop_levels.erase(key)
		"music":
			var fade_play := cue.has("from")
			# An explicit play level does not replace the same track at a nonzero level.
			if (not fade_play and not cue.has("volume")) or music != int(cue.track) or music_asset != cue.get("music_asset", "") or music_volume == 0:
				music = cue.track
				music_asset = cue.get("music_asset", "")
				music_volume = int(cue.get("volume", 100))
				_music_left = 0.0
				if audible and fade_play:
					music_fade_play_requested.emit(music, int(cue.from), music_volume, length / 60.0)
		"music_stop":
			var has_music := music >= 0 or not music_asset.is_empty()
			if live and length > 0 and has_music:
				fade_out_requested.emit(MUSIC_CHANNEL, length / 60.0)
			_music_left = float(length) if has_music else 0.0
			music_asset = ""
			music = -1
		"end":
			ended = true
		_:
			push_error("Unknown story cue: " + str(cue.c))
	if blocks and length > 0:
		_blocked = length
		_clickable = cue.c == "wait" and cue.get("click", false)


## True while the screen is being put together out of sight: behind a full cover, or ahead of a
## transition in the same beat. The engine then places and removes sprites at once.
func _composing() -> bool:
	var covering: bool = transition != null and transition.get("close", false)
	if fade >= 1.0 and not covering:
		return true
	for index in range(_cursor, _cues.size()):
		var next: String = _cues[index].c
		if next == "crossfade" or (next == "wipe" and not _cues[index].get("close", false)):
			return true
		if next == "wait":
			break
	return false


## Starts a layer change now, whether it came straight from the script or out of the queue.
func _start(cue: Dictionary) -> void:
	var id := int(cue.id)
	var length := int(cue.frames)
	match str(cue.c):
		"move":
			_stop_drift(id) # MoveObject clears the speed before starting its absolute tween.
			_layer_tween(id, "x", _in_world(cue.x, "x", id), length)
			_layer_tween(id, "y", _in_world(cue.y, "y", id), length)
		"scale":
			_layer_tween(id, "scale_x", cue.x / 100.0, length)
			_layer_tween(id, "scale_y", cue.y / 100.0, length)
		"rotate":
			_layer_tween(id, "angle", float(cue.angle), length)
		"alpha":
			_layer_tween(id, "alpha", cue.to / 100.0, length)
		"jitter": # without a total it goes on with the layer, like a sway
			layers[id].erase("shake")
			if cue.total <= 0:
				layers[id]["shake"] = {"direction": cue.direction, "size": cue.size, "frames": length}
			else:
				_jitters.append({"target": id, "direction": cue.direction, "size": cue.size, "period": length,
					"frames": cue.total, "elapsed": 0.0})
			_restart_clock(id, "shake")
		# Motions without an end, applied on top of the layer in picture() like the pulse.
		"sway":
			layers[id].erase("sway")
			if length > 0 and (cue.from_deg != 0 or cue.to_deg != 0):
				var sway := {"frames": length, "from_deg": cue.from_deg, "to_deg": cue.to_deg}
				sway["phase"] = _sway_start(sway, float(layers[id].angle))
				layers[id]["sway"] = sway
			_restart_clock(id, "sway")
		"raster":
			layers[id]["raster"] = {"amplitude": cue.amplitude, "frequency": cue.frequency, "speed": cue.speed, "frames": length}
			_restart_clock(id, "raster")
		"drift":
			_stop_drift(id)
			if cue.x != 0 or cue.y != 0: # hundredths of a pixel per frame
				layers[id]["drift"] = {"x": cue.x / 100.0, "y": cue.y / 100.0, "ramp": length}
			_restart_clock(id, "drift")


func _pump() -> void:
	for id: int in _queues.keys():
		var queue: Array = _queues[id]
		while not queue.is_empty():
			var cue: Dictionary = queue[0]
			if cue.c == "sync":
				if _property_moving(id, cue.of) if cue.has("of") else _layer_moving(id):
					break
				queue.pop_front()
			elif _property_moving(id, cue.c):
				break
			else:
				queue.pop_front()
				_start(cue)
		if queue.is_empty():
			_queues.erase(id)


## Runs every layer's motion to its end at once.
func _settle_layers() -> void:
	while true:
		for tween: Dictionary in _tweens.duplicate():
			if tween.path[0] == "layers":
				_apply(tween, tween.to)
				_tweens.erase(tween)
		_jitters.assign(_jitters.filter(func(jitter: Dictionary) -> bool: return jitter.target == SCREEN_TARGET))
		if _queues.is_empty():
			return
		_pump()


func _property_moving(id: int, change: String) -> bool:
	if change == "jitter":
		return _jitters.any(func(jitter: Dictionary) -> bool: return jitter.target == id)
	if change == "sway" or change == "drift" or change == "raster":
		return false # they never arrive, so nothing waits for them
	var property: String = {"move": "x", "scale": "scale_x", "rotate": "angle", "alpha": "alpha"}[change]
	return _tweens.any(func(tween: Dictionary) -> bool: return tween.path == ["layers", id, property])


## Whether a fade of the layer is running or still queued behind another change.
func _fading(id: int) -> bool:
	return _property_moving(id, "alpha") or _queues.get(id, []).any(func(cue: Dictionary) -> bool: return cue.c == "alpha")


func _layer_moving(id: int) -> bool:
	return _tweens.any(func(tween: Dictionary) -> bool: return tween.path[0] == "layers" and tween.path[1] == id) \
		or _property_moving(id, "jitter")


## A script wait checks only the named object. Persistent SPM loops are not a finite motion.
func _object_moving(id: int) -> bool:
	return layers.has(id) and (_layer_moving(id) or _queues.has(id))


## A cue for a plane other than the viewer's runs on that plane's own stage; this one only waits.
func _run_on_plane(cue: Dictionary, audible: bool) -> void:
	var inner := cue.duplicate()
	inner.erase("plane")
	var blocks := bool(inner.get("wait", false))
	if inner.has("wait"):
		inner["wait"] = false
	var plane: Variant = _plane_stage(int(cue.plane))
	plane._run(inner, audible)
	if str(cue.c) == "stand_wait" and not cue.get("finish", false):
		blocks = plane._awaited != null or plane._waiting
		plane._awaited = null
		plane._waiting = false
	if blocks:
		_waiting = true
	if str(cue.c) in ["remove", "stand_erase", "background"] and plane._is_empty():
		_planes.erase(int(cue.plane))


## What every plane other than the viewer's shows, for the stage view (it draws them through their masks).
func plane_pictures() -> Dictionary:
	var shown := {}
	for number: int in _planes:
		shown[number] = _planes[number].picture()
	return shown


func _plane_stage(number: int) -> Variant:
	if not _planes.has(number):
		_planes[number] = get_script().new()
		_planes[number]._observe_expression = _observe_expression
	return _planes[number]


func _planes_moving() -> bool:
	return _planes.values().any(func(plane: Variant) -> bool: return plane._layers_moving() or plane._stands.moving(-1))


## Nothing of the plane shows: the stage may be forgotten.
func _is_empty() -> bool:
	return background == null and layers.is_empty() and _stands.state().is_empty() and _tweens.is_empty() \
		and _planes.is_empty()


func _layers_moving() -> bool:
	return not _queues.is_empty() or layers.keys().any(_layer_moving)


## Frames until something starts or ends, capped at `limit`.
func _next_event(limit: float) -> float:
	var step := limit
	if _blocked > 0.0:
		step = minf(step, _blocked)
	for motion: Dictionary in _tweens + _jitters:
		step = minf(step, motion.frames - motion.elapsed)
	for waiting: Dictionary in _later:
		step = minf(step, waiting.left)
	if _awaited_movie >= 0 and layers.has(_awaited_movie):
		step = minf(step, maxf(layers[_awaited_movie].frames - _movie_ages[_awaited_movie], 0.001))
	for plane: Variant in _planes.values():
		step = minf(step, plane._next_event(limit))
	return maxf(_stands.next_event(step), minf(limit, 0.001))


func _new_layer(kind: String, x: float, y: float) -> Dictionary:
	return {"kind": kind, "x": x, "y": y, "scale_x": 1.0, "scale_y": 1.0, "angle": 0.0, "alpha": 1.0}


func _forget_layer(id: int) -> void:
	for key: Array in _captured.keys():
		if key[0] == id:
			_captured.erase(key)
	_drop_tweens(["layers", id])
	_jitters.assign(_jitters.filter(func(jitter: Dictionary) -> bool: return jitter.target != id))
	_queues.erase(id)
	_pulse_clocks.erase(id)
	_ages.erase(id)
	_movie_ages.erase(id)
	if _awaited_movie == id:
		_awaited_movie = -1
	if _awaited_object == id:
		_awaited_object = -1
	if _awaited_fade == id:
		_awaited_fade = -1
	if _awaited_shake == id:
		_awaited_shake = -1


func _layer_tween(id: int, property: String, to: float, length: int) -> void:
	if layers.has(id):
		_tween(["layers", id, property], layers[id][property], to, length)


func _tween(path: Array, from: float, to: float, length: int, ease := 0) -> void:
	var tween := {"path": path, "from": from, "to": to, "frames": length, "elapsed": 0.0, "ease": ease}
	_drop_tweens(path)
	if length <= 0:
		_apply(tween, to)
	else:
		_tweens.append(tween)


func _drop_tweens(prefix: Array) -> void:
	_tweens.assign(_tweens.filter(func(tween: Dictionary) -> bool:
		return tween.path.slice(0, prefix.size()) != prefix))


func _screen_shake(strength: int, length: int, period: int) -> void:
	if length > 0:
		var jitter := {"target": SCREEN_TARGET, "strength": strength, "frames": length, "elapsed": 0.0,
			"period": maxi(period, 1)}
		# Every story call uses random direction (flag 1) and one update per direction.
		if period == 1:
			jitter["offsets"] = _screen_shake_offsets(strength, length)
		_jitters.append(jitter)


## FUN_0061bdf0 with the story's one-tick period. The first sample is the opposite endpoint;
## following samples use the previous endpoint before drawing the next angle. Both axes use the
## original's 8-bit fixed-point direction and integer decay. Drawing never takes another random value.
func _screen_shake_offsets(strength: int, length: int) -> PackedVector2Array:
	var offsets := PackedVector2Array()
	offsets.resize(length)
	var next := Vector2i.ZERO
	for tick in length:
		var turn := _screen_shake_random.randi_range(0, 0xFFFF)
		if tick % 2 == 0:
			turn = (turn + 0x8000) & 0xFFFF
		var angle := float(turn) * TAU / 65536.0
		var previous := next
		next = Vector2i((int(cos(angle) * 1024.0) + 2) >> 2, (int(sin(angle) * 1024.0) + 2) >> 2)
		var direction := next if tick == 0 else previous
		var amplitude := strength - int(float(strength) * (tick + 1) / length)
		offsets[tick] = Vector2(int(float(-direction.x * amplitude) / 256.0),
			int(float(-direction.y * amplitude) / 256.0))
	return offsets


## Motion is linear unless a curve is given (the pan's, as the standing sprites have it).
## Frames until the running screen effects have ended.
func _screen_left() -> float:
	var left := 0.0
	if transition != null:
		left = float(transition.frames) - float(transition.elapsed)
	for tween: Dictionary in _tweens:
		if tween.path[0] in ["fade", "flash", "mosaic_level", "screen_zoom", "blur_level", "blur_zoom"]:
			left = maxf(left, tween.frames - tween.elapsed)
	return maxf(left, 0.0)


func _move(frames: float) -> void:
	_music_left = maxf(_music_left - frames, 0.0)
	for index in range(_sound_left.size() - 1, -1, -1):
		_sound_left[index] -= frames
		if _sound_left[index] <= 0.0:
			_sound_left.remove_at(index)
	for tween: Dictionary in _tweens.duplicate():
		tween.elapsed = minf(tween.elapsed + frames, tween.frames)
		_apply(tween, lerpf(tween.from, tween.to, StandTable.progress(tween.elapsed, tween.frames, tween.ease)))
		if tween.elapsed >= tween.frames - 0.001:
			_apply(tween, tween.to)
			_tweens.erase(tween)
	for jitter: Dictionary in _jitters.duplicate():
		jitter.elapsed += frames
		if jitter.elapsed >= jitter.frames - 0.001:
			_jitters.erase(jitter)
	for clocks: Dictionary in _pulse_clocks.values():
		for kind: String in clocks:
			clocks[kind] += frames
	for id: int in _ages:
		_ages[id] += frames
	for id: int in _movie_ages:
		_movie_ages[id] = minf(_movie_ages[id] + frames, float(layers[id].frames))
	_stands.advance(frames)
	_groups.advance(frames)
	for plane: Variant in _planes.values():
		plane.advance(frames)
	for waiting: Dictionary in _later.duplicate():
		waiting.left -= frames
		if waiting.left <= 0.001:
			_later.erase(waiting)
			_express(waiting.change)
	if transition != null:
		transition.elapsed += frames
		if transition.elapsed >= transition.frames:
			transition = null


func _apply(tween: Dictionary, value: float) -> void:
	var path: Array = tween.path
	match str(path[0]):
		"fade":
			fade = value
		"flash":
			flash = value
		"mosaic_level":
			# FUN_006cf110 draws from a whole-tick counter, not an interpolated fraction.
			mosaic_level = 0 if value <= 0.0 else 256 - floori(256.0 * floorf(tween.elapsed) / tween.frames)
		"screen_zoom":
			screen_zoom = value
		"blur_level":
			blur_level = value
		"blur_zoom":
			blur_zoom = value
		"plane_offset":
			plane_offset[path[1]] = value
		"background":
			if background != null:
				if path[1] == "white_level":
					var level := int(tween.to)
					if tween.frames > 0 and tween.elapsed < tween.frames:
						level = int(tween.from) + int((tween.to - tween.from) * floorf(tween.elapsed) / tween.frames)
					if level > 0:
						background.white_level = level
					else:
						background.erase("white_level")
				else:
					background[path[1]] = value
		"layers":
			if layers.has(path[1]):
				layers[path[1]][path[2]] = value
