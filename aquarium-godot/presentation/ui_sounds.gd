extends AudioStreamPlayer
## The original menus' sounds (systemse_*.ogg) on the SystemSound bus, so CONFIG's system volume rules them.
## One loader for every screen that plays them; a screen asks by name.

const Feedback := preload("res://presentation/feedback_events.gd")
const FidelityTrace := preload("res://diagnostics/fidelity_trace.gd")
const NAMES := {
	"cursor": "systemse_cursor.ogg", "select": "systemse_select.ogg", "cancel": "systemse_cancel.ogg",
	"fail": "systemse_fail.ogg", "menu": "systemse_menu.ogg", "save": "systemse_save.ogg",
}

var _streams := {}
## How many times each sound was asked for (tests read it: a short sound is over before a test looks).
var played := {}


func _init() -> void:
	bus = &"SystemSound" if AudioServer.get_bus_index(&"SystemSound") >= 0 else &"Master"


## The streams of every sound the install has, by name.
static func load_streams(root: String) -> Dictionary:
	var streams := {}
	for name: String in NAMES:
		var file := root.path_join("system/" + NAMES[name])
		if FileAccess.file_exists(file):
			streams[name] = AudioStreamOggVorbis.load_from_file(file)
	return streams


## Native SAVE/LOAD system voice; an accepted action replaces the current line.
static func play_save_load_voice(player: AudioStreamPlayer, root: String, enabled: bool, save: bool) -> void:
	if not enabled:
		player.stop()
		return
	play_menu_voice(player, root, "02071" if save else "02072")


static func play_menu_voice(player: AudioStreamPlayer, root: String, clip: String) -> void:
	player.stop()
	var path := root.path_join("system/%s.ogg" % clip)
	player.stream = AudioStreamOggVorbis.load_from_file(path) if FileAccess.file_exists(path) else null
	if player.stream != null:
		player.play()
		if FidelityTrace.enabled:
			FidelityTrace.record("audio_submitted", "system/%s.ogg" % clip, {"bus": str(player.bus)})


func setup(root: String) -> void:
	_streams = load_streams(root)


func cue(name: String) -> void:
	Feedback.ui_cue(name)
	played[name] = int(played.get(name, 0)) + 1
	if _streams.get(name) != null and is_inside_tree():
		stream = _streams[name]
		play()
		if FidelityTrace.enabled:
			FidelityTrace.record("audio_submitted", "system/" + NAMES[name], {"bus": str(bus)})
