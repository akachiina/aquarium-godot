extends Node
## Play a character sample faster without raising its pitch. A per-player send avoids
## filtering other voices (e.g. a CONFIG preview over an active story or a fading line).

var destination: StringName
var bus_name: StringName


static func apply(player: AudioStreamPlayer, setting: float) -> void:
	clear(player)
	var speed := 1.0 + clampf(setting, 0.0, 100.0) * 0.02
	player.pitch_scale = speed
	if speed == 1.0:
		return
	var send := new()
	send.name = "VoiceTempo"
	send.destination = player.bus
	send.bus_name = StringName("VoiceTempo-%d" % player.get_instance_id())
	var index := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(index, send.bus_name)
	AudioServer.set_bus_send(index, send.destination)
	var effect := AudioEffectPitchShift.new()
	effect.pitch_scale = 1.0 / speed
	AudioServer.add_bus_effect(index, effect)
	player.add_child(send)
	player.bus = send.bus_name
	player.finished.connect(send.free, CONNECT_ONE_SHOT)


static func clear(player: AudioStreamPlayer) -> void:
	var send := player.get_node_or_null("VoiceTempo")
	if send != null:
		send.free()


func _exit_tree() -> void:
	var player := get_parent() as AudioStreamPlayer
	if player.bus == bus_name:
		player.bus = destination
	var index := AudioServer.get_bus_index(bus_name)
	if index >= 0:
		AudioServer.remove_bus(index)
