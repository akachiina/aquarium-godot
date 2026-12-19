extends Control

signal finished

@onready var _publisher: TextureRect = %Publisher

var _texture: Texture2D
var _voice: AudioStreamOggVorbis
var _timeline: Tween
var _leaving := false
var _finished := false
## title.bin bank 1 is a different transition from the publisher timeout.
var skipped := false


func setup(assets: RefCounted, voices_enabled: bool = true) -> void:
	_texture = assets.texture("boot.publisher")
	if voices_enabled:
		_voice = AudioStreamOggVorbis.load_from_file(assets.path("boot.voice"))


func _ready() -> void:
	_publisher.texture = _texture
	_publisher.modulate.a = 0.0
	var player: AudioStreamPlayer = %PublisherVoice
	player.bus = &"SystemVoice"
	player.stream = _voice
	_timeline = create_tween()
	_timeline.tween_property(_publisher, "modulate:a", 1.0, 0.5)
	if _voice != null:
		_timeline.tween_callback(player.play)
	_timeline.tween_interval(3.0)
	_timeline.tween_callback(_leave)


func _input(event: InputEvent) -> void:
	if _finished:
		return
	var pointer: bool = (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventMouseButton and event.pressed \
		and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT])
	if pointer:
		get_viewport().set_input_as_handled()
		_skip()
	elif not _leaving and (event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel")):
		# Retain the port's keyboard/controller dismissal without taking the native mouse branch.
		get_viewport().set_input_as_handled()
		_leave()


func voice_handoff() -> Dictionary:
	var player: AudioStreamPlayer = %PublisherVoice
	return {"stream": player.stream, "position": player.get_playback_position()} if player.playing else {}


func _skip() -> void:
	if _finished:
		return
	skipped = true
	_leaving = true
	if _timeline != null and _timeline.is_running():
		_timeline.kill()
	# Bank 1 discards the publisher layers, then starts its independent title flash.
	_finish()


func _leave() -> void:
	if _leaving or _finished:
		return
	_leaving = true
	if _timeline != null and _timeline.is_running():
		_timeline.kill()
	_timeline = create_tween()
	_timeline.tween_property(_publisher, "modulate:a", 0.0, 1.0)
	_timeline.finished.connect(_finish)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	finished.emit()
