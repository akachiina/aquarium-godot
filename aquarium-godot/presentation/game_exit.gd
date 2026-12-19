extends ColorRect
## The optional farewell in System.bin bank 1, shared by all in-game exits.
const Assets := preload("res://presentation/game_assets.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const Motion := preload("res://presentation/bar_motion.gd")
const SIZE := Vector2(1920, 1080)
const MESSAGE_TICKS := 60
const Stage := preload("res://story/story_stage.gd")
const Commands := preload("res://installation/story_commands.gd")
const WAIT_TICKS := 120

var _image := TextureRect.new()
var _voice := AudioStreamPlayer.new()
var _clock := 0.0
var _hold_skipped := false
var _black_ticks := 0


## FadeAll converts duration before passing it to the graphics and sound counters.
static func audio_seconds(speed: int) -> float:
	return Commands.frames(Stage.transition_frames(Commands.frames(200), speed)) / 60.0


func start(root_path: String, speak: bool, speed: int) -> void:
	_black_ticks = Stage.transition_frames(Commands.frames(Commands.frames(200)), speed)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	color = Color(0, 0, 0, 0)
	z_index = 4095
	mouse_filter = MOUSE_FILTER_STOP
	_image.name = "ExitMessage"
	_image.texture = Assets.ui_image("system/exitmessage")
	_image.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_image)
	_voice.name = "ExitVoice"
	_voice.bus = &"SystemVoice"
	add_child(_voice)
	if speak:
		# SystemVoicePlay(15,-1): row 35 of SystemVoiceFileName.dat.
		var path := root_path.path_join("voice/100301d.ogg")
		if FileAccess.file_exists(path):
			_voice.stream = AudioStreamOggVorbis.load_from_file(path)
			if _voice.stream != null:
				_voice.play()
	_present(0)


func _process(delta: float) -> void:
	_clock += delta * 60.0
	var tick := floori(_clock)
	_present(tick)
	if (_hold_skipped or tick >= maxi(_black_ticks, MESSAGE_TICKS) + WAIT_TICKS) and not _voice.playing:
		get_tree().quit()


func _present(tick: int) -> void:
	color.a = floorf(256.0 * mini(tick, _black_ticks) / _black_ticks) / 256.0 if _black_ticks > 0 else 1.0
	if _image.texture == null:
		return
	var travel := _image.texture.get_width() + 6
	var k := mini(tick, MESSAGE_TICKS)
	# MoveObject starts off-screen; the high duration bits request deceleration.
	_image.position = Vector2(SIZE.x - floorf(travel * Motion.travel(k, MESSAGE_TICKS)),
		SIZE.y - _image.texture.get_height() - 6)


func _input(event: InputEvent) -> void:
	# Only the bare Wait(200, 0) accepts advance. An earlier button never queues a skip.
	if _clock >= maxi(_black_ticks, MESSAGE_TICKS) and not event.is_echo() and InputEvents.is_advance(event) \
			and (not event is InputEventScreenTouch or event.pressed):
		_hold_skipped = true
	get_viewport().set_input_as_handled()
