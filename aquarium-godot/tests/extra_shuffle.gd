extends SceneTree
## Uses the real music player and caller-supplied synthetic tracks. See docs/fidelity-followup.md.
const Player := preload("res://extra/extra_player.gd")
const OPEN := [0, 2, 3]
var failures := 0
var temporary := "user://fidelity-shuffle-%d" % OS.get_process_id()

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL: " + message)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not _copy_tracks(args[0]):
		printerr("Expected a directory with synthetic 0.ogg, 1.ogg, 2.ogg and 3.ogg")
		quit(2)
		return
	var player := _player(OPEN)
	check(player.play_track(2), "real synthetic recording starts")
	player._player.finished.emit()
	check(player.current == 2 and player.state == Player.State.PLAYING, "repeat-one replays the track")
	player.step(1)
	check(player.current == 3, "repeat-one manual Next keeps the original list order")
	player.step(1)
	check(player.current == 0, "ordinary Next wraps and skips locked rows")
	player.step(-1)
	check(player.current == 3, "ordinary Previous wraps")
	player.cycle_mode()
	check(player.mode == Player.Mode.REPEAT_ALL, "repeat-all remains available")
	player.toggle()
	player._player.finished.emit()
	check(player.current == 3 and player.state == Player.State.PAUSED, "pause prevents automatic advance")
	player.toggle()
	player._player.finished.emit()
	check(player.current == 0, "repeat-all advances to the first unlocked track")
	player.cycle_mode()
	check(player.mode == Player.Mode.SHUFFLE and player.shuffled().front() == player.current,
		"entering shuffle preserves the port's mode-selection behavior")
	_dispose(player)

	var next_counts := [0, 0] # different / same as the previous track
	var prev_counts := [0, 0]
	for seed_value in 16:
		for direction in [1, -1]:
			var p := _player(OPEN)
			p._random.seed = 1
			p.cycle_mode()
			p.cycle_mode()
			var old: Array[int] = p.shuffled().duplicate()
			var edge: int = old.back() if direction > 0 else old.front()
			check(p.play_track(edge), "track at the edge starts")
			p._random.seed = seed_value
			var expected := _permutation(seed_value)
			var first: int = expected.front() if direction > 0 else expected.back()
			if seed_value >= 8 and direction > 0:
				p._player.finished.emit() # the automatic path goes through the same Next contract
			else:
				p.step(direction)
			check(p.shuffled() == expected and p.current == first,
				"seed %d / direction %d: new permutation and edge track" % [seed_value, direction])
			var counts := next_counts if direction > 0 else prev_counts
			counts[int(p.current == edge)] += 1
			p.step(direction)
			check(p.current == (expected[1] if direction > 0 else expected[-2]),
				"moving within the new cycle follows its existing order")
			p.step(-direction)
			check(p.current == first and p.shuffled() == expected, "reversing inside a cycle does not reshuffle")
			_dispose(p)
	check(next_counts.all(func(n: int) -> bool: return n > 0), "Next permits, but does not force, repeat")
	check(prev_counts.all(func(n: int) -> bool: return n > 0), "Previous permits, but does not force, repeat")

	for permitted in [[], [2]]:
		var p := _player(permitted)
		p.cycle_mode()
		p.cycle_mode()
		p.step(1)
		p.step(-1)
		var expected: int = -1 if permitted.is_empty() else 2
		check(p.current == expected and p.shuffled() == permitted, "zero and one unlocked track remain valid")
		_dispose(p)

	await create_timer(0.05).timeout
	var directory := ProjectSettings.globalize_path(temporary)
	for i in 4:
		DirAccess.remove_absolute(directory.path_join("bgm/%d.ogg" % i))
	DirAccess.remove_absolute(directory.path_join("bgm"))
	DirAccess.remove_absolute(directory)
	print("Extra shuffle: %d failures; Next %s, Previous %s (changed/repeated)" %
		[failures, next_counts, prev_counts])
	quit(1 if failures else 0)

func _copy_tracks(source: String) -> bool:
	var target := ProjectSettings.globalize_path(temporary.path_join("bgm"))
	if DirAccess.make_dir_recursive_absolute(target) != OK:
		return false
	for i in 4:
		var name := "%d.ogg" % i
		var from := source.path_join(name)
		if AudioStreamOggVorbis.load_from_file(from) == null or DirAccess.copy_absolute(from, target.path_join(name)) != OK:
			return false
	return true

func _player(permitted: Array) -> Player:
	var player := Player.new()
	root.add_child(player)
	player.setup(temporary, [{"file": "0", "loop": 0}, {"file": "1", "loop": 0},
		{"file": "2", "loop": 0}, {"file": "3", "loop": 0}],
		func(index: int) -> bool: return index in permitted)
	return player

func _dispose(player: Player) -> void:
	player.stop()
	player._player.stream = null
	player.queue_free()

func _permutation(seed_value: int) -> Array[int]:
	var order: Array[int] = [0, 2, 3]
	var oracle := RandomNumberGenerator.new()
	oracle.seed = seed_value
	for i in range(order.size() - 1, 0, -1):
		var j := oracle.randi_range(0, i)
		var previous := order[i]
		order[i] = order[j]
		order[j] = previous
	return order
