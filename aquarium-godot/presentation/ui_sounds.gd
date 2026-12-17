extends AudioStreamPlayer
## The original menus' sounds (systemse_*.ogg) on the SystemSound bus, so CONFIG's system volume rules them.
## One loader for every screen that plays them; a screen asks by name.

const NAMES := {
	"cursor": "systemse_cursor.ogg", "select": "systemse_select.ogg", "cancel": "systemse_cancel.ogg",
	"fail": "systemse_fail.ogg", "menu": "systemse_menu.ogg",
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


func setup(root: String) -> void:
	_streams = load_streams(root)


func cue(name: String) -> void:
	played[name] = int(played.get(name, 0)) + 1
	if _streams.get(name) != null and is_inside_tree():
		stream = _streams[name]
		play()
