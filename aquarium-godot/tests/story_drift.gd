extends SceneTree
## MoveSpeedObject / MoveVectorObject change a layer's velocity, not the position
## already reached. The original adds each tick's velocity to the position (0x6a35f0).

const Stage := preload("res://story/story_stage.gd")
const Commands := preload("res://installation/story_commands.gd")

var _failed := false


func _initialize() -> void:
	_stop_after_a_queued_fade()
	_change_direction()
	if not _failed:
		print("Story drift continuity checks passed")
	quit(1 if _failed else 0)


func _stop_after_a_queued_fade() -> void:
	var stage := Stage.new()
	# Reduced from the ordered velocity/rotation/fade/stop of the sigh in
	# aqu_01_03:0008. Keep the sequence independent of original game files.
	stage.play([_icon(), Commands.cue(0x185, [500, 0, 70, 135, 1, 0]),
		Commands.cue(0x198, [500, 20, 0, 100, 1, 0]),
		Commands.cue(0x189, [500, 80, 0, 1, 0]), Commands.cue(0x1B6, [500, 1]),
		Commands.cue(0x198, [500, 100, 0, 0, 1, 0]), Commands.cue(0x1C0, [500, 1]),
		Commands.cue(0x184, [500, 0, 0, 0, 1, 0])])
	stage.advance(107)
	var before := _position(stage)
	_check(before.distance_to(Vector2(100, 200)) > 70 and stage.picture().layers[500].alpha > 0,
		"The queued stop is not in effect while the layer is still fading")
	stage.advance(1)
	var stopped := _position(stage)
	_check(stopped.is_equal_approx(before + Vector2(-0.49, 0.49)),
		"Stopping at the end of the fade preserves the travelled distance: %s -> %s" % [before, stopped])
	stage.advance(100)
	_check(_position(stage).is_equal_approx(stopped) and not stage.state().layers[500].has("drift"),
		"A stopped layer no longer drifts")
	var restored := Stage.new()
	restored.restore(stage.state())
	_check(_position(restored).is_equal_approx(stopped), "Restoring a stopped layer keeps its position")


func _change_direction() -> void:
	var stage := Stage.new()
	stage.play([_icon(), Commands.cue(0x184, [500, 100, 0, 60, 1, 0])])
	stage.advance(70)
	var before := _position(stage)
	_check(before.is_equal_approx(Vector2(100, 224)), "Initial position includes the existing speed ramp")
	stage.play([Commands.cue(0x185, [500, 0, 70, 135, 1, 0])])
	_check(_position(stage).is_equal_approx(before), "Changing velocity does not teleport a visible layer")
	stage.advance(10)
	_check(_position(stage).is_equal_approx(before + Vector2(-4.9, 4.9)),
		"The replacement velocity is applied from the position that was reached")
	var reached := _position(stage)
	var destination := Vector2(180, 240)
	stage.play([Commands.cue(0x182, [500, 20, 180, 240, 1, 0])])
	_check(_position(stage).is_equal_approx(reached), "An absolute move starts where the layer is now")
	stage.advance(6)
	_check(_position(stage).is_equal_approx(reached.lerp(destination, 0.5)),
		"The old velocity does not get added to the absolute move")
	stage.advance(60)
	_check(_position(stage).is_equal_approx(destination), "An absolute move reaches and keeps its exact destination")
	stage.play([_icon()])
	_check(_position(stage).is_equal_approx(Vector2(100, 200)), "Replacing the layer starts at the new icon's origin")


func _icon() -> Dictionary:
	return {"c": "icon", "id": 500, "name": "icon.spm", "page": 0, "x": 100, "y": 200}


func _position(stage: Stage) -> Vector2:
	var layer: Dictionary = stage.picture().layers[500]
	return Vector2(layer.x, layer.y)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error(message)
