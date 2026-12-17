extends SceneTree
## Movie objects in the stage model: clock, wait, click, skip, restore, input lock. No window, no files.

const Stage := preload("res://story/story_stage.gd")
const Commands := preload("res://installation/story_commands.gd")
const MovieInfo := preload("res://installation/movie_info.gd")

var _failed := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed += 1
		print("FAIL: ", what)


func _movie(id: int, frames: int) -> Dictionary:
	return {"c": "movie", "id": id, "name": "t", "media": "nmv", "x": 0, "y": 0, "frames": frames, "w": 960, "h": 540, "scale": 200}


func _initialize() -> void:
	# Clock, wait and the last picture held.
	var s := Stage.new()
	s.play([{"c": "input", "locked": true}, _movie(10, 80), {"c": "movie_wait", "id": 10, "click": true},
		{"c": "input", "locked": false}])
	_check(s.input_locked and s.busy(), "locked and waiting")
	s.advance(40.0)
	_check(is_equal_approx(s.picture().layers[10].age, 40.0) and s.busy(), "half way")
	s.advance(40.0)
	_check(not s.busy() and not s.input_locked, "wait released at the end, input unlocked")
	s.advance(500.0)
	_check(is_equal_approx(s.picture().layers[10].age, 80.0) and s.picture().layers.has(10), "last picture held")
	_check(not s.animating(), "finished movie is not animating")

	# A click ends the wait.
	s = Stage.new()
	s.play([_movie(10, 80), {"c": "movie_wait", "id": 10, "click": true}])
	s.advance(10.0)
	s.click()
	_check(not s.busy() and is_equal_approx(s.picture().layers[10].age, 80.0), "click ends the movie")
	s = Stage.new()
	s.play([_movie(10, 80), {"c": "movie_wait", "id": 10, "click": false}])
	s.click()
	_check(s.busy(), "click ignored when the cue says so")

	# Cover then reveal: B (id 9) is born under A (id 10), A is removed, ids stay distinct.
	s = Stage.new()
	s.play([_movie(10, 20), {"c": "movie_wait", "id": 10, "click": true}, _movie(9, 20), {"c": "remove", "id": 10},
		{"c": "movie_wait", "id": 9, "click": true}, {"c": "remove", "id": 9}])
	s.advance(20.0)
	_check(s.picture().layers.has(9) and not s.picture().layers.has(10), "A gone, B there")
	s.advance(20.0)
	_check(not s.busy() and s.layers.is_empty(), "B removed at the end")

	# Removing the awaited movie releases the wait.
	s = Stage.new()
	s.play([_movie(10, 80), {"c": "movie_wait", "id": 10, "click": true}])
	s.play([{"c": "remove", "id": 10}])
	_check(not s.busy(), "removal releases")

	# Skip lands on the last picture, without playing.
	s = Stage.new()
	s.play([{"c": "input", "locked": true}, _movie(10, 80), {"c": "movie_wait", "id": 10, "click": true},
		{"c": "input", "locked": false}, _movie(9, 30)])
	s.complete()
	_check(not s.busy() and not s.input_locked, "skip finishes everything")
	_check(is_equal_approx(s.picture().layers[10].age, 80.0) and is_equal_approx(s.picture().layers[9].age, 30.0), "skip: last pictures")

	# A movie that is not awaited does not hold the text, and survives later beats.
	s = Stage.new()
	s.play([_movie(10, 600)])
	_check(not s.busy() and s.animating(), "unawaited movie: text free, still animating")
	s.play([{"c": "wait", "frames": 1}])
	s.advance(2.0)
	_check(s.picture().layers[10].age < 600.0, "next beat does not cut it short")

	# Save and restore: state keeps the lock and the movie, which rests on its last picture.
	s = Stage.new()
	s.play([{"c": "input", "locked": true}, _movie(10, 80)])
	var saved := s.state()
	var t := Stage.new()
	t.restore(saved)
	_check(t.input_locked and is_equal_approx(t.picture().layers[10].age, 80.0) and not t.busy(), "restore")
	_check(not Stage.new().state().layers.has(10) and Stage.new().input_locked == false, "fresh stage is clean")
	var old := saved.duplicate(true)
	old.erase("input_locked")
	t.restore(old)
	_check(not t.input_locked, "a save without the field restores unlocked")

	# Removing everything while a movie is awaited releases the wait; a settled state keeps no wait.
	s = Stage.new()
	s.play([_movie(10, 80), {"c": "movie_wait", "id": 10, "click": false}])
	s.play([{"c": "remove", "id": -1}])
	_check(not s.busy() and s.layers.is_empty(), "remove -1 releases the wait and empties the layers")
	s = Stage.new()
	s.play([{"c": "input", "locked": true}, _movie(10, 80), {"c": "movie_wait", "id": 10, "click": false}])
	var settled := s.settled_state()
	_check(settled.layers.has(10) and not settled.has("waiting") and settled.get("input_locked", false), "settled state: movie rests, lock kept")
	s.complete()
	_check(not s.busy() and is_equal_approx(s.picture().layers[10].age, 80.0), "complete() lands an awaited movie without playing it")

	# A movie replaced by one with the same id starts again from its first frame.
	s = Stage.new()
	s.play([_movie(10, 80)])
	s.advance(50.0)
	s.play([_movie(10, 40)])
	_check(is_equal_approx(s.picture().layers[10].age, 0.0) and s.picture().layers[10].frames == 40, "same id restarts")

	# WaitFadeObject with 0: the timeline holds until the layer's fade is done (0x1C0).
	s = Stage.new()
	s.play([{"c": "icon", "id": 12, "name": "x.spm", "page": 0, "x": 0, "y": 0},
		{"c": "alpha", "id": 12, "frames": 30, "to": 100, "queue": false, "wait": false}, {"c": "wait_fade", "id": 12},
		{"c": "input", "locked": true}])
	_check(s.busy() and not s.input_locked, "wait_fade holds the timeline")
	s.advance(15.0)
	_check(s.busy(), "still fading")
	s.advance(15.0)
	_check(not s.busy() and s.input_locked, "released when the fade is done")
	s = Stage.new()
	s.play([{"c": "icon", "id": 12, "name": "x.spm", "page": 0, "x": 0, "y": 0},
		{"c": "alpha", "id": 12, "frames": 30, "to": 100, "queue": false, "wait": false}, {"c": "wait_fade", "id": 12}])
	s.complete()
	_check(not s.busy() and is_equal_approx(s.picture().layers[12].alpha, 1.0), "skip lands the fade and releases")
	s = Stage.new()
	s.play([{"c": "wait_fade", "id": 99}])
	_check(not s.busy(), "no layer, nothing to wait for")
	_check(Commands.cue(0x1C0, [12, 0]) == {"c": "wait_fade", "id": 12}, "0x1C0 with 0 is a wait")
	_check(Commands.cue(0x1C0, [12, 1]) == {"c": "sync", "id": 12, "of": "alpha"}, "0x1C0 with 1 still holds the queue")

	# Importer side: cues and durations.
	Commands.movies = {"a.nmv": {"kind": "nmv", "ms": 1366, "w": 960, "h": 540, "scale": 200},
		"b.wmv": {"kind": "video", "ms": 663, "w": 0, "h": 0, "scale": 100}}
	var cue: Variant = Commands.cue(0x180, [10, "A.nmv", 0, 0, 1033])
	_check(cue is Dictionary and cue.c == "movie" and cue.frames == 82 and cue.name == "a.nmv", "nmv cue: %s" % [cue])
	_check(Commands.cue(0x180, [10, "a.nmv", 0, 0, 8]) == null, "unknown flags stop the story")
	_check(Commands.cue(0x180, [10, "missing.nmv", 0, 0, 1033]) == null, "unknown file stops the story")
	_check(Commands.cue(0x180, [10, "b.wmv", 0, 0, 9]) is Dictionary, "video flags 9")
	_check(Commands.cue(0x180, [10, "b.wmv", 0, 0, 32768 | 8]) == null, "video flags 32768|8 are not accepted")
	_check(Commands.cue(0x1C5, [10, 0]) == {"c": "movie_wait", "id": 10, "click": false}, "wait cue")
	_check(Commands.cue(0x1C5, [10, 1]) == null, "skippable wait stops the story")
	for flags in [1033, 1024, 9]:
		_check(Commands.cue(0x180, [10, "b.wmv", 0, 0, flags]) is Dictionary, "video flags %d" % flags)
	_check(Commands.cue(0x180, [10, "a.nmv", 0, 0, 9]) == null and Commands.cue(0x180, [10, "a.nmv", 0, 0, 1024]) == null,
		"an NMV takes only 1033")
	_check(Commands.cue(0x180, [10, "pic.png", 0, 0, 8]) == {"c": "object", "id": 10, "name": "pic.png", "x": 0, "y": 0, "mask": false},
		"a picture object with flags 8 (the additional episode's) is drawn like the one with flags 9")
	_check(Commands.cue(0x180, [10, "pic.png", 0, 0, 1033]) == null, "a picture with other flags stops the story")
	_check(Commands.cue(0x4B, [-1, 1]).locked and not Commands.cue(0x4A, []).locked, "input cues")
	Commands.movies = {}

	# ASF header durations (needs the installed game; skipped without it).
	var dir := ProjectSettings.globalize_path("user://game/movie")
	var want := {"attack01.wmv": 663, "attack02.wmv": 1096, "cg03movie.wmv": 5066, "end02.wmv": 45397, "house01.wmv": 5296,
		"mov_05_打撃3b.wmv": 763, "op_title.wmv": 112212, "sdcg01b_movie2.wmv": 5479, "sky01.wmv": 16730}
	if DirAccess.dir_exists_absolute(dir):
		for file: String in want:
			_check(MovieInfo.asf_duration_ms(dir.path_join(file)) == want[file], "asf " + file)
	# PlayMovie (0x3): a full-screen video with sound, which holds the script until it ends.
	Commands.movies = {"op.mp4": {"kind": "video", "ms": 1000, "w": 1920, "h": 1080, "scale": 100}}
	var play: Variant = Commands.cue(0x3, ["OP.mp4", 30, 0, 0, 0, 10, 20, 30])
	if ClassDB.class_exists("VLCMediaPlayer"):
		_check(play is Dictionary and play.get("full") == true and play.id == 10 and play.frames == 60 and play.volume == 30
			and play.color == [10, 20, 30] and play.wait, "0x3 is a full-screen movie: %s" % [play])
		_check(Commands.cue(0x3, ["OP.mp4", 0, 0, 0, 0, 0, 0, 0]).volume == 100, "volume 0 is the default")
		_check(Commands.cue(0x3, ["missing.mp4", 100, 0, 0, 0, 0, 0, 0]) == null, "an unknown file stops the story")
		s = Stage.new()
		s.play([play, {"c": "movie_wait", "id": 10, "click": false}, {"c": "input", "locked": false}])
		_check(s.busy() and s.picture().layers[10].full, "it holds the script")
		s.advance(60.0)
		s.advance(1.0)
		_check(not s.busy(), "and lets go at the end")
		s = Stage.new()
		s.play([play])
		s.complete()
		_check(not s.busy(), "skipping lands on its end")
	else:
		_check(play is Dictionary and play.is_empty(), "no decoder: nothing is shown or waited for")
	var clip := MovieInfo.mp4_info(ProjectSettings.globalize_path("res://tests/story_movie.gd"))
	_check(clip.is_empty(), "a file that is not an MP4 gives nothing")

	print("story_movie: ", "OK" if _failed == 0 else "%d FAILED" % _failed)
	quit(1 if _failed > 0 else 0)
