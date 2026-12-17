extends SceneTree
## Planes other than the viewer's: their own stage, a shifting offset, a mask object, and what the
## importer makes of SetPlane / SetObject / MovePlane / DelPlane. No window, no files.

const Stage := preload("res://story/story_stage.gd")
const Commands := preload("res://installation/story_commands.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _initialize() -> void:
	# Importer: the commands of the plane patterns (Method_93).
	var mask: Variant = Commands.cue(0x174, [1000, "PlanePattern2_02b.png", 0, 0, 8192 | 8 | 16 | 2048, 0, 100, 100, 100])
	_check(mask == {"c": "object", "id": 1000, "name": "planepattern2_02b.png", "x": 0, "y": 0, "mask": true}, "0x174 mask: %s" % [mask])
	var outline: Variant = Commands.cue(0x174, [1000, "PlanePattern2_02a.png", 0, 0, 1 | 8 | 16 | 2048, 0, 100, 100, 100])
	_check(outline is Dictionary and not outline.mask, "0x174 without the mask flag is a plain object")
	_check(Commands.cue(0x174, [1000, "x.png", 0, 0, 7, 0, 100, 100, 100]) == null, "another flag combination is not guessed")
	_check(Commands.cue(0x207, [0, 425, -30, 0]) == {"c": "plane_move", "frames": 0, "x": 425, "y": -30, "wait": false}, "0x207")
	_check(Commands.cue(0x204, [1]) == {"c": "plane_drop", "number": 1} and Commands.cue(0x204, [0]) == {}, "0x204")

	# Stage: the plane keeps its own pictures and offset, the viewer's plane is untouched.
	var shown := {"c": "background", "row": 770, "x": 0, "y": 0, "zoom": 100, "gray": false}
	var s := Stage.new()
	s.play([{"c": "object", "id": 1000, "name": "a.png", "x": 0, "y": 0, "mask": false},
		dict_with(mask, {"plane": 1}), dict_with(shown, {"plane": 1}),
		{"c": "plane_move", "frames": 0, "x": 425, "y": -30, "wait": false, "plane": 1}])
	var picture := s.picture()
	_check(picture.layers.has(1000) and picture.background == null, "plane 0 keeps its own layer and no background")
	_check(picture.planes.has(1) and picture.planes[1].background.row == 770, "plane 1 has the background")
	_check(picture.planes[1].layers[1000].mask and picture.planes[1].plane_offset == Vector2(425, -30), "mask and offset")

	# A fade of the mask runs on the plane's clock; a state round trip keeps the plane.
	s.play([{"c": "alpha", "id": 1000, "frames": 40, "to": 0, "queue": false, "wait": false, "plane": 1}])
	s.advance(20.0)
	_check(absf(s.picture().planes[1].layers[1000].alpha - 0.5) < 0.05, "the plane's fade runs by the stage's clock")
	var saved := s.state()
	var again := Stage.new()
	again.restore(saved)
	_check(again.picture().planes.has(1) and again.picture().planes[1].plane_offset == Vector2(425, -30), "restore keeps the plane")

	# Skipping settles it; DelPlane forgets it.
	s.complete()
	_check(is_zero_approx(s.picture().planes[1].layers[1000].alpha), "skipped: the fade is over")
	s.play([{"c": "plane_drop", "number": 1}])
	_check(not s.picture().has("planes"), "dropped plane is gone")

	print("story_planes: ", "OK" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed > 0 else 0)


static func dict_with(base: Variant, extra: Dictionary) -> Dictionary:
	var merged: Dictionary = base.duplicate()
	merged.merge(extra, true)
	return merged
