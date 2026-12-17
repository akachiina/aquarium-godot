extends Node
## Keeps the script's sound loops, one-shot effects and dialogue voice apart.

const Limits := preload("res://presentation/resource_limits.gd")
const Settings := preload("res://config/settings.gd")

# PLACEHOLDER: level and fade-in kept from the earlier port. The volume and fade arguments of the
# loop command are not decoded yet; remove this once they are (plan stage E2).
const LOOP_LEVELS := {"fire02#": {"volume": 0.6, "fade": 1.0}}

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
var _voices: Dictionary[String, AudioStreamOggVorbis] = {}
var _effects: Dictionary[String, AudioStream] = {} # a few effects are .wav files (13 of 8,100)
var _loop_streams: Dictionary[String, AudioStreamOggVorbis] = {}
var _loop_players: Dictionary[int, AudioStreamPlayer] = {}
var _fades: Dictionary[int, Tween] = {}
var _fading_out := {} # channel -> tween
var _music: AudioStreamPlayer
var _music_rows: Array = []
var _music_track := -1
var _music_base := 1.0 # the track's own level in bgm.dat
var _music_percent := 100 # BGM音量: the script's level, moved by BGMFade
var _music_tween: Tween
## SetVoiceVolume's level (ボイス音量), in percent, for the voices played from now on.
var voice_percent := 100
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
			_keep(_voices, voice, _voices.get(voice) if _voices.has(voice)
				else _load_stream("voice/%s.ogg" % voice.to_lower()), Limits.VOICES)
		for cue: Dictionary in node.cues + node.get("after", []):
			if cue.c == "sound":
				_keep(_effects, cue.name, _effects.get(cue.name) if _effects.has(cue.name)
					else _load_stream("se/%s.ogg" % cue.name), Limits.EFFECTS)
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
func set_loops(loops: Dictionary) -> void:
	for key: int in _loop_players:
		if not loops.has(key) and not _fading_out.has(key):
			_loop_players[key].stop()
	for key: int in loops:
		var player := _loop_player(key)
		var stream: AudioStreamOggVorbis = _loop_streams.get(loops[key])
		if stream == player.stream and player.playing and not _fading_out.has(key):
			continue
		_cancel_fades(key)
		player.stop()
		player.stream = stream
		if stream == null:
			continue
		var level: Dictionary = LOOP_LEVELS.get(loops[key], {})
		player.volume_linear = 0.0 if level.has("fade") else float(level.get("volume", 1.0))
		player.play()
		if level.has("fade"):
			_fades[key] = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_fades[key].tween_property(player, "volume_linear", level.volume, level.fade)


## Plays a track of bgm.dat, looping from its loop point; -1 stops the music.
func set_music(track: int) -> void:
	if track == _music_track and (track < 0 or _music.playing):
		return
	_music_track = track
	if track < 0:
		if not _fading_out.has(MUSIC_CHANNEL):
			_music.stop()
		return
	_cancel_fades(MUSIC_CHANNEL)
	_kill_music_tween()
	_music_percent = 100
	_music.stop()
	if track >= _music_rows.size():
		push_warning("Unknown music track %d" % track)
		return
	var row: Array = _music_rows[track]
	var stream := _load_stream("bgm/%s.ogg" % row[0])
	if stream == null:
		return
	stream.loop = true
	# The table's third column reads as the loop point in samples; not verified by ear.
	stream.loop_offset = float(row[2]) / stream.packet_sequence.sampling_rate
	_music.stream = stream
	_music_base = float(row[3]) / 100.0
	_music.volume_linear = _music_base
	_music.play()


## The level the stage says the music has (a restored state): applied at once unless a fade is on its way to it.
func set_music_volume(percent: int) -> void:
	if percent == _music_percent:
		return
	_kill_music_tween()
	_music_percent = percent
	_music.volume_linear = _music_base * percent / 100.0


## BGMFade: the music moves to `percent` over `seconds`.
func fade_music_volume(percent: int, seconds: float) -> void:
	_kill_music_tween()
	_music_percent = percent
	var target := _music_base * percent / 100.0
	if seconds <= 0.0 or not _music.playing:
		_music.volume_linear = target
		return
	_music_tween = create_tween()
	_music_tween.tween_property(_music, "volume_linear", target, seconds)


func _kill_music_tween() -> void:
	if _music_tween != null and _music_tween.is_valid():
		_music_tween.kill()
	_music_tween = null


func fade_out(channel: int, seconds: float) -> void:
	var player: AudioStreamPlayer = _music if channel == MUSIC_CHANNEL else _loop_players.get(channel)
	if player == null or not player.playing:
		return
	_cancel_fades(channel)
	var tween := create_tween()
	_fading_out[channel] = tween
	tween.tween_property(player, "volume_linear", 0.0, seconds)
	tween.tween_callback(func() -> void:
		player.stop()
		_fading_out.erase(channel))


func _cancel_fades(channel: int) -> void:
	for tweens: Dictionary in [_fades, _fading_out]:
		if tweens.has(channel) and tweens[channel].is_valid():
			tweens[channel].kill()
		tweens.erase(channel)


## Plays a line's voice; the one still playing fades out (FUN_0065e2c0). `character` is the line's
## char.dat row: a character whose voice CONFIG turned off says nothing, the others at their own volume.
func play_voice(voice: String, character := -1) -> void:
	fade_voice()
	var stream: AudioStreamOggVorbis = _voices.get(voice)
	var group := _voice_groups[character] if character >= 0 and character < _voice_groups.size() else -1
	if stream == null or not voice_enabled(group):
		return
	$Voice.stream = stream
	$Voice.pitch_scale = 1.0 + clampf(float(_settings.value("voice_speed")), 0.0, 100.0) * 0.02
	var own := 100.0 if group < 0 else float(_settings.value("speaker_volume_%d" % (SPEAKER_CARD + group), 100))
	$Voice.volume_linear = voice_percent / 100.0 * clampf(own, 0.0, 100.0) / 100.0
	$Voice.play()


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
	fresh.bus = old.bus
	old.name = "VoiceLeaving"
	fresh.name = "Voice"
	add_child(fresh)
	var tween := old.create_tween()
	tween.tween_property(old, "volume_linear", 0.0, VOICE_FADE_FRAMES / 60.0)
	tween.tween_callback(old.queue_free)


func stop_voice() -> void:
	$Voice.stop()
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


func seek_voice(milliseconds: int) -> void:
	if $Voice.playing:
		$Voice.seek(milliseconds / 1000.0)


## One-shot sounds overlap, each on its own player.
func play_effect(sound: String) -> void:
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
	player.play()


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
