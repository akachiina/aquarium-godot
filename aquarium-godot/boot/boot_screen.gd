extends Control

signal finished

@onready var _publisher: TextureRect = %Publisher

var _texture: Texture2D
var _voice: AudioStreamOggVorbis
var _timeline: Tween
var _leaving := false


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
	if _leaving:
		return
	if event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel") \
			or (event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]):
		get_viewport().set_input_as_handled()
		_leave()


func _leave() -> void:
	_leaving = true
	if _timeline.is_running():
		_timeline.kill()
	var fade := create_tween()
	fade.tween_property(_publisher, "modulate:a", 0.0, 1.0)
	fade.finished.connect(func() -> void: finished.emit())
