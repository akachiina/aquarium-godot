extends Node
## The original menus' cursor, selection and cancel sounds (systemse_*.ogg, copied to installation/original_art
## so they play before the game is installed), on the bus the game's menus use, SystemSound, or Master before
## the game's bus layout exists.

const Art := preload("res://installation/ui/installer_art.gd")
const NAMES := ["cursor", "select", "cancel"]

## How many times each sound was asked for (tests read it; a short sound is over before a test looks).
var played := {"cursor": 0, "select": 0, "cancel": 0}
var _players := {}


func _ready() -> void:
	for sound: String in NAMES:
		var player := AudioStreamPlayer.new()
		player.bus = &"SystemSound" if AudioServer.get_bus_index(&"SystemSound") >= 0 else &"Master"
		player.stream = Art.sound(sound)
		add_child(player)
		_players[sound] = player


func play(sound: String) -> void:
	played[sound] += 1
	var player: AudioStreamPlayer = _players.get(sound)
	if player != null and player.stream != null:
		player.play()


func cursor() -> void:
	play("cursor")


func select() -> void:
	play("select")


func cancel() -> void:
	play("cancel")


func _exit_tree() -> void:
	for player: AudioStreamPlayer in _players.values():
		player.stop()
