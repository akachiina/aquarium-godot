extends Node

const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
## Keeps the script's sound loops, one-shot effects and dialogue voice apart.

signal voice_started(player: AudioStreamPlayer)

const Limits := preload("res://presentation/resource_limits.gd")
const VoiceTempo := preload("res://presentation/voice_tempo.gd")
const Samples := preload("res://presentation/story_sample.gd")
const Settings := preload("res://config/settings.gd")

const Table := preload("res://config/button_table.gd")
const MUSIC_CHANNEL := -1000 # same value as the stage's
## A voice cut by an advance or by the next voice fades over FUN_0063fe90(0x14): 20 * 3 / 5 engine frames.
const VOICE_FADE_FRAMES := 12
## While a voice plays, music and effects go from 256 to 128 over 32 frames and back (CBgm FUN_006226d0,
## CSe FUN_00637ab0, counted in FUN_00622c20 / FUN_006381c0), each if its CONFIG option (316, 317) is on.
const DUCK_FRAMES := 32.0
const DUCK_LEVEL := 0.5
const DUCK_OPTIONS := {&"Music": "duck_music_for_voice", &"Effects": "duck_effects_for_voice"}
const SPEAKER_CARD := 530 # CONFIG's character cards 530-533 are char.dat's voice groups 0-3

var _settings: Settings
var _root := ""
var _voices: Dictionary[String, AudioStream] = {}
var _effects: Dictionary[String, AudioStream] = {} # a few effects are .wav files (13 of 8,100)
var _loop_streams: Dictionary[String, AudioStreamOggVorbis] = {}
var _loop_players: Dictionary[int, AudioStreamPlayer] = {}
var _loop_targets: Dictionary[int, int] = {}
var _fades: Dictionary[int, Tween] = {}
var _fading_out := {} # channel -> tween
var _music: AudioStreamPlayer
var _music_rows: Array = []
var _music_track := -1
var _music_asset := ""
var _music_base := 1.0 # the track's own level in bgm.dat
var _music_percent := 100 # BGM音量: the script's level, moved by BGMFade
var _music_tween: Tween
## SetVoiceVolume's level (ボイス音量), in percent, for the voices played from now on.
var voice_percent := 100
var _playing_voice_percent := 100 # held for this release even if the script changes voice_percent
var _voice_groups: Array[int] = [] # char.dat's third column, per character (-1: no voice)
var _duck_frames := {} # bus -> frames into the 32-frame duck
var _duck_effects := {} # bus -> its AudioEffectAmplify, while this story is in the tree


func setup(root: String, settings: Settings) -> void:
	_root = root
	_settings = settings
	var table := Table.new().load_table(root.path_join("config/bgm.dat"))
	if table.ok:
		_music_rows = table.rows
	else:
		push_warning("Missing music table: " + root.path_join("config/bgm.dat"))
	_music = AudioStreamPlayer.new()
	_music.name = "Music"
	_music.bus = &"Music"
	add_child(_music)
	var characters := Table.new().load_table(root.path_join("config/char.dat"))
	for row: Array in characters.rows if characters.ok else []:
		_voice_groups.append(int(row[2]) if row.size() > 2 else -1)


func _enter_tree() -> void:
	for bus: StringName in DUCK_OPTIONS:
		var index := AudioServer.get_bus_index(bus)
		if index >= 0:
			_duck_effects[bus] = AudioEffectAmplify.new()
			_duck_frames[bus] = 0.0
			AudioServer.add_bus_effect(index, _duck_effects[bus])


func _exit_tree() -> void:
	for bus: StringName in _duck_effects:
		var index := AudioServer.get_bus_index(bus)
		for slot in AudioServer.get_bus_effect_count(index):
			if AudioServer.get_bus_effect(index, slot) == _duck_effects[bus]:
				AudioServer.remove_bus_effect(index, slot)
				break
	_duck_effects.clear()


func _process(delta: float) -> void:
	for bus: StringName in _duck_effects:
		var on: bool = $Voice.playing and _settings != null and bool(_settings.value(DUCK_OPTIONS[bus], false))
		_duck_frames[bus] = clampf(_duck_frames[bus] + (delta if on else -delta) * 60.0, 0.0, DUCK_FRAMES)
		_duck_effects[bus].volume_db = linear_to_db(duck_level(_duck_frames[bus]))


## The level the duck leaves after `frames` of it: the engine's 256 to 128, taken as linear gain.
static func duck_level(frames: float) -> float:
	return 1.0 - (1.0 - DUCK_LEVEL) * clampf(frames / DUCK_FRAMES, 0.0, 1.0)


## Loads ahead the voices and sounds a scene's nodes use.
func prepare(nodes: Array) -> void:
	for node: Dictionary in nodes:
		var voice: String = node.get("voice", "")
		if not voice.is_empty():
			var clip: AudioStream = _voices.get(voice)
			if clip == null and not _voices.has(voice):
				if voice.begins_with("original:voice/"):
					clip = Samples.load_original_voice(_root, voice)
				elif voice.begins_with("res://mod_content/"):
					clip = _script_sample(voice, true)
				else:
					clip = _load_stream("voice/%s.ogg" % voice.to_lower())
			_keep(_voices, voice, clip, Limits.VOICES)
		for cue: Dictionary in node.cues + node.get("after", []):
			if cue.c == "sound":
				_keep(_effects, cue.name, _effects.get(cue.name) if _effects.has(cue.name)
					else _script_sample(cue.name), Limits.EFFECTS)
			elif cue.c == "voice":
				_keep(_voices, cue.name, _voices.get(cue.name) if _voices.has(cue.name)
					else _script_sample(cue.name, true), Limits.VOICES)
			elif cue.c == "loop" and not _loop_streams.has(cue.name):
				var stream := _load_stream("se/%s.ogg" % cue.name)
				if stream is AudioStreamOggVorbis:
					stream.loop = true
				_loop_streams[cue.name] = stream if stream is AudioStreamOggVorbis else null


## Puts a stream at the recent end and lets go of the oldest beyond `limit`. A stream being played
## stays with its player. Loops are few and are all kept.
func _keep(streams: Dictionary, name: String, stream: AudioStream, limit: int) -> void:
	streams.erase(name)
	streams[name] = stream
	while streams.size() > limit:
		streams.erase(streams.keys()[0])


## Makes the playing loops equal to the stage's: one player per script channel.
func set_loops(loops: Dictionary, levels := {}, settled := false) -> void:
	for key: int in _loop_players:
		if not loops.has(key) and (settled or not _fading_out.has(key)) and _loop_players[key].playing:
			_cancel_fades(key)
			_loop_players[key].stop()
	for key: int in loops:
		var player := _loop_player(key)
		var stream: AudioStreamOggVorbis = _loop_streams.get(loops[key])
		var target := int(levels.get(key, 100))
		if stream == player.stream and player.playing and not _fading_out.has(key):
			if settled or _loop_targets.get(key) != target:
				_cancel_fades(key)
				_loop_targets[key] = target
				player.volume_linear = target / 100.0
			continue
		if stream != null:
			play_loop(key, loops[key], target, target, 0.0)


## A live SEFadePlay starts a loop using the script's two levels. A restored scene has the target alone.
func play_loop(key: int, sound: String, target: int, initial: int, seconds: float) -> void:
	var player := _loop_player(key)
	_cancel_fades(key)
	player.stop()
	player.stream = _loop_streams.get(sound)
	_loop_targets[key] = target
	if player.stream == null:
		return
	var fading := seconds > 0.0 and initial != target
	player.volume_linear = float(initial if fading else target) / 100.0
	player.play()
	if FidelityTrace.enabled:
		FidelityTrace.record("audio_submitted", sound, {"bus": str(player.bus), "loop": true, "gain": player.volume_linear})
	if fading:
		_fades[key] = create_tween()
		_ramp_gain(_fades[key], player, initial, target, seconds, true)


## Plays a stock track or an imported loop. A negative track without an asset stops music.
## BGMFadePlay supplies an initial level; ordinary state sync doesn't restart the current player.
func set_music(track: int, start := -1, target := 100, seconds := 0.0, asset := "") -> bool:
	var stopped := track < 0 and asset.is_empty()
	if track == _music_track and asset == _music_asset and (stopped or (_music.playing and start < 0)):
		return false
	_music_track = track
	_music_asset = asset
	if stopped:
		_kill_music_tween()
		if not _fading_out.has(MUSIC_CHANNEL):
			_music.stop()
		return false
	_cancel_fades(MUSIC_CHANNEL)
	_kill_music_tween()
	_music_percent = target
	_music.stop()
	var stream: AudioStream
	var source := asset
	if not asset.is_empty():
		stream = ResourceLoader.load(asset, "AudioStream") as AudioStream
		if stream == null:
			return false
		_music_base = 1.0
	else:
		if track >= _music_rows.size():
			push_warning("Unknown music track %d" % track)
			return false
		var row: Array = _music_rows[track]
		stream = _load_stream("bgm/%s.ogg" % row[0])
		if stream == null:
			return false
		stream.loop = true
		# The table's third column reads as the loop point in samples; not verified by ear.
		stream.loop_offset = float(row[2]) / stream.packet_sequence.sampling_rate
		_music_base = float(row[3]) / 100.0
		source = "bgm/%s.ogg" % row[0]
	_music.stream = stream
	var fade_in := start >= 0 and start != target and seconds > 0.0
	_music.volume_linear = _music_base * float(start if fade_in else target) / 100.0
	_music.play()
	if FidelityTrace.enabled:
		FidelityTrace.record("audio_submitted", source,
			{"bus": str(_music.bus), "gain": _music.volume_linear, "loop": true})
	if fade_in:
		_music_tween = create_tween()
		_ramp_gain(_music_tween, _music, start, target, seconds, true, _music_base) # FadePlay always uses mode 1.
	return _music.playing


func playing_music_track() -> int:
	return _music_track if _music != null and _music.playing else -1


## The level the stage says the music has (a restored state): applied at once unless a fade is on its way to it.
func set_music_volume(percent: int) -> void:
	if percent == _music_percent:
		return
	_kill_music_tween()
	_music_percent = percent
	if not _fading_out.has(MUSIC_CHANNEL):
		_music.volume_linear = _music_base * percent / 100.0


## BGMFade: the music moves to `percent` over `seconds`.
func fade_music_volume(percent: int, seconds: float) -> void:
	_kill_music_tween()
	_music_percent = percent
	if _fading_out.has(MUSIC_CHANNEL):
		return # BGMFadeOut already detached the outgoing track from further script level changes.
	var target := _music_base * percent / 100.0
	if seconds <= 0.0 or not _music.playing:
		_music.volume_linear = target
		return
	var start := _music_level()
	_music_tween = create_tween()
	_ramp_gain(_music_tween, _music, start, percent, seconds, percent >= start, _music_base)


func _kill_music_tween() -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = null


func fade_out(channel: int, seconds: float) -> void:
	var player: AudioStreamPlayer = _music if channel == MUSIC_CHANNEL else _loop_players.get(channel)
	if player == null or not player.playing:
		return
	_cancel_fades(channel)
	if channel == MUSIC_CHANNEL:
		_kill_music_tween()
		_music_asset = ""
		_music_track = -1 # A new BGM can start even if it has the same name as the one fading out.
		if seconds <= 0.0:
			player.stop()
			return
	var tween := create_tween()
	_fading_out[channel] = tween
	var base := _music_base if channel == MUSIC_CHANNEL else 1.0
	var initial := roundi(player.volume_linear * 100.0 / base) if base > 0.0 else 0
	_ramp_gain(tween, player, initial, 0, seconds, false, base)
	tween.tween_callback(func() -> void:
		player.stop()
		_fading_out.erase(channel))


## Freeze the story, not its outgoing audio. FadeAll releases BGM, SE and character voice.
func fade_for_exit(seconds: float) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	fade_out(MUSIC_CHANNEL, seconds)
	for channel: int in _loop_players:
		fade_out(channel, seconds)
	for player: Node in get_children():
		if player is AudioStreamPlayer and (player == $Effect or player == $Voice or player.is_in_group(&"story_effect")) and player.playing:
			if seconds <= 0.0:
				player.stop()
			else:
				var tween := player.create_tween()
				_ramp_gain(tween, player, 100, 0, seconds, false, player.volume_linear)
				tween.tween_callback(player.stop)


func _music_level() -> int:
	return roundi(_music.volume_linear * 100.0 / _music_base) if _music_base > 0.0 else 0


func _ramp_gain(tween: Tween, player: AudioStreamPlayer, start: int, target: int, seconds: float,
		growing_steps: bool, base := 1.0) -> void:
	var frames := maxi(roundi(seconds * 60.0), 1)
	tween.tween_method(_gain_tick.bind(player, start, target, frames, growing_steps, base), 0.0, float(frames), seconds)


## CBgm, CSe and CVoice use steps 1, 2, ..., n (mode 1) or n, n-1, ..., 1 (mode 2).
## The engine truncates the signed change before adding it to the starting percentage.
func _gain_tick(elapsed: float, player: AudioStreamPlayer, start: int, target: int, frames: int,
		growing_steps: bool, base: float) -> void:
	var step := mini(floori(elapsed + 0.00001), frames)
	var sum := step * (step + 1) if growing_steps else step * (2 * frames - step + 1)
	var percent := start + int(float((target - start) * sum) / (frames * (frames + 1)))
	player.volume_linear = base * percent / 100.0


func _cancel_fades(channel: int) -> void:
	for tweens: Dictionary in [_fades, _fading_out]:
		if tweens.has(channel) and tweens[channel].is_valid():
			tweens[channel].kill()
		tweens.erase(channel)


func _voice_group(character: int) -> int:
	return _voice_groups[character] if character >= 0 and character < _voice_groups.size() else -1


## Only a playable, enabled voice can replace the current voice or make a line wait for it.
func can_play_voice(voice: String, character: int) -> bool:
	return _voices.get(voice) != null and voice_enabled(_voice_group(character))


## Plays a line's voice; the one still playing fades out (FUN_0065e2c0). `character` is the line's
## char.dat row: a character whose voice CONFIG turned off says nothing, the others at their own volume.
func play_voice(voice: String, character := -1, level := -1) -> bool:
	if not can_play_voice(voice, character):
		return false
	var group := _voice_group(character)
	fade_voice()
	$Voice.stream = _voices[voice]
	VoiceTempo.apply($Voice, float(_settings.value("voice_speed")))
	var own := 100.0 if group < 0 else float(_settings.value("speaker_volume_%d" % (SPEAKER_CARD + group), 100))
	_playing_voice_percent = voice_percent if level < 0 else level
	$Voice.volume_linear = _playing_voice_percent / 100.0 * clampf(own, 0.0, 100.0) / 100.0
	$Voice.play()
	if FidelityTrace.enabled:
		var source := voice if voice.begins_with("res://mod_content/") or voice.begins_with("original:") \
			else "voice/%s.ogg" % voice.to_lower()
		FidelityTrace.record("audio_submitted", source, {"bus": str($Voice.bus), "gain": $Voice.volume_linear})
	voice_started.emit($Voice)
	return true


## CONFIG's voice switch of a char.dat voice group (rows 324 on, 325 off).
func voice_enabled(group: int) -> bool:
	return group < 0 or int(_settings.value("character_voice_enabled_%d" % (SPEAKER_CARD + group), 324)) == 324


## The voice leaves over VOICE_FADE_FRAMES; a new voice can start at once beside it.
func fade_voice() -> void:
	var old: AudioStreamPlayer = $Voice
	if not old.playing:
		old.stop()
		return
	var fresh := AudioStreamPlayer.new()
	fresh.bus = &"CharacterVoice" # the old voice may still have its own tempo effect
	old.name = "VoiceLeaving"
	fresh.name = "Voice"
	add_child(fresh)
	var tween := old.create_tween()
	# The CVoice counter falls in integer script percentages (FUN_0063fe90, mode 2).
	var base := old.volume_linear * 100.0 / _playing_voice_percent if _playing_voice_percent > 0 else 0.0
	_ramp_gain(tween, old, _playing_voice_percent, 0, VOICE_FADE_FRAMES / 60.0, false, base)
	tween.tween_callback(old.queue_free)


func stop_voice() -> void:
	$Voice.stop()
	VoiceTempo.clear($Voice)
	for player: Node in get_children():
		if player is AudioStreamPlayer and player.name.begins_with("VoiceLeaving"):
			player.queue_free()


## An advance: the voice fades unless CONFIG keeps it going (row 321; FUN_005b3ee0 at LAB_005b45db).
func end_line_voice() -> void:
	if not bool(_settings.value("keep_voice", false)):
		fade_voice()


func voice_playing() -> bool:
	return $Voice.playing


## Where the voice is in its own time, in milliseconds; -1 when none plays.
func voice_position_ms() -> int:
	return roundi($Voice.get_playback_position() * 1000.0) if $Voice.playing else -1


## Progress within the active voice only; an outgoing voice on its own fade is not counted.
func voice_fraction() -> float:
	var voice: AudioStreamPlayer = $Voice
	if not voice.playing or voice.stream == null:
		return -1.0
	var duration := voice.stream.get_length()
	return clampf(voice.get_playback_position() / duration, 0.0, 1.0) if duration > 0.0 else -1.0


func seek_voice(milliseconds: int) -> void:
	if $Voice.playing:
		$Voice.seek(milliseconds / 1000.0)


func has_prepared_effect(id: String) -> bool:
	return _effects.get(id) != null


## One-shot sounds overlap, each on its own player.
func play_effect(sound: String, volume := 100) -> void:
	var stream: AudioStream = _effects.get(sound)
	if stream == null:
		return
	var player: AudioStreamPlayer = $Effect
	if player.playing:
		player = AudioStreamPlayer.new()
		player.bus = $Effect.bus
		player.add_to_group(&"story_effect")
		player.finished.connect(player.queue_free)
		add_child(player)
	player.stream = stream
	player.volume_linear = volume / 100.0
	player.play()
	if FidelityTrace.enabled:
		FidelityTrace.record("audio_submitted", sound, {"bus": str(player.bus), "gain": player.volume_linear})


func stop_effects() -> void:
	$Effect.stop()
	for player: Node in get_children():
		if player.is_in_group(&"story_effect"):
			player.queue_free()


func _loop_player(key: int) -> AudioStreamPlayer:
	if not _loop_players.has(key):
		var player := AudioStreamPlayer.new()
		player.name = "Loop%d" % key
		player.bus = &"Effects"
		add_child(player)
		_loop_players[key] = player
	return _loop_players[key]


func _script_sample(name: String, voice := false) -> AudioStream:
	if name.begins_with("res://mod_content/"):
		return ResourceLoader.load(name, "AudioStream") as AudioStream
	var stream := Samples.load_sample(_root, name, voice)
	if stream == null:
		push_warning("Missing story sample: " + name)
	return stream


func _load_stream(relative: String) -> AudioStream:
	var path := _root.path_join(relative)
	if not FileAccess.file_exists(path) and FileAccess.file_exists(_root.path_join(relative.to_lower())):
		path = _root.path_join(relative.to_lower()) # bgm.dat names BGM_OP, the installed file is bgm_op.ogg
	if FileAccess.file_exists(path):
		return AudioStreamOggVorbis.load_from_file(path)
	var wave := path.get_basename() + ".wav"
	if FileAccess.file_exists(wave):
		return AudioStreamWAV.load_from_file(wave)
	push_warning("Missing story audio: " + path)
	return null
