extends SceneTree
## Music level (BGMFade), WaitBGM, the voice level and ShowMenu/HideMenu: what the importer makes of them and what the stage does.

const Commands := preload("res://installation/story_commands.gd")
const Stage := preload("res://story/story_stage.gd")

var _failures := 0


func _initialize() -> void:
	_check_importer()
	_check_stage()
	if _failures == 0:
		print("Story audio cue checks passed")
	quit(1 if _failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _check_importer() -> void:
	var fade: Variant = Commands.cue(0x20E, [100, 60])
	check(fade is Dictionary and fade.c == "music_volume" and fade.volume == 60 and fade.frames == 60, "BGMFade(100, 60) fades to 60 over 60 frames")
	var wait: Variant = Commands.cue(0x215, [-1, 0])
	check(wait is Dictionary and wait.c == "wait_music", "WaitBGM(-1) waits for the music")
	var voice: Variant = Commands.cue(0x228, [70])
	check(voice is Dictionary and voice.c == "voice_volume" and voice.volume == 70, "SetVoiceVolume(70)")
	check(Commands.cue(0x16, []).on and not Commands.cue(0x17, []).on, "ShowMenu and HideMenu")


func _check_stage() -> void:
	var stage := Stage.new()
	stage.play([{"c": "music", "track": 3}, {"c": "music_volume", "frames": 0, "volume": 60}, {"c": "voice_volume", "volume": 40}])
	check(stage.music_volume == 60 and stage.voice_volume == 40, "The levels are kept")
	var state: Dictionary = stage.state()
	check(state.music_volume == 60 and state.voice_volume == 40, "The levels are part of the state")
	stage.play([{"c": "music", "track": 4}])
	check(stage.music_volume == 100 and stage.voice_volume == 40, "A new track returns the music to 100; the voice level stays")
	var plain := Stage.new()
	check(not plain.state().has("music_volume"), "The default level is left out of the state")
	var waiting := Stage.new()
	waiting.play([{"c": "music", "track": 1}, {"c": "music_stop", "frames": 120}, {"c": "wait_music"}, {"c": "window", "open": true}])
	check(waiting.busy(), "WaitBGM holds the timeline while the music fades out")
	waiting.advance(119.0)
	check(waiting.busy() and not waiting.window, "…until the fade ends")
	waiting.advance(2.0)
	check(not waiting.busy() and waiting.window, "…and the timeline goes on after it")
	var none := Stage.new()
	none.play([{"c": "wait_music"}, {"c": "window", "open": true}])
	check(not none.busy() and none.window, "WaitBGM with no music does not wait")
