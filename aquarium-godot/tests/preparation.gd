extends SceneTree
## Preparing by priority. Headless, no installed game needed.

var _failures := 0
var _completed := 0
var Preparation: GDScript


func _initialize() -> void:
	await process_frame
	Preparation = load("res://presentation/preparation.gd")
	if Preparation == null:
		push_error("There is no preparation")
		quit(1)
		return
	_check_order()
	_check_budget()
	_check_cancel()
	_check_shutdown()
	check(_completed == 4, "A check stopped before its end (%d of 4 finished)" % _completed)
	if _failures == 0:
		print("Preparation checks passed")
	quit(1 if _failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)


func _run(prep: Node, until: Callable) -> void:
	var limit := Time.get_ticks_msec() + 5000
	while not until.call() and Time.get_ticks_msec() < limit:
		prep.step()
		OS.delay_msec(1)


## A tier is finished before the next one is begun, and within a tier things are applied as asked.
func _check_order() -> void:
	var prep: Node = Preparation.new()
	var applied: Array = []
	var started: Array = []
	var note := func(name: String) -> Callable:
		return func(_result: Variant) -> void: applied.append(name)
	prep.add(prep.Tier.IDLE, "idle", func() -> int:
		started.append("idle")
		return 1, note.call("idle"))
	prep.add(prep.Tier.SOON, "soon", Callable(), note.call("soon"))
	prep.add(prep.Tier.ESSENTIAL, "slow", func() -> int:
		OS.delay_msec(40)
		return 1, note.call("slow"))
	prep.add(prep.Tier.ESSENTIAL, "after", Callable(), note.call("after"))
	var given := []
	prep.add(prep.Tier.ESSENTIAL, "value", func() -> String: return "made", func(result: Variant) -> void: given.append(result))
	prep.add(prep.Tier.ESSENTIAL, "nothing", func() -> Variant: return null, note.call("nothing"))
	prep.step()
	check(not prep.done(prep.Tier.ESSENTIAL) and started.is_empty(), "What can wait does not start meanwhile")
	_run(prep, func() -> bool: return prep.done(prep.Tier.IDLE))
	check(applied == ["slow", "after", "nothing", "soon", "idle"], "In order, tier by tier: %s" % [applied])
	check(given == ["made"], "The result of the work is handed over")
	check(prep.done(prep.Tier.ESSENTIAL) and prep.done(prep.Tier.SOON), "All done")
	prep.free()
	_completed += 1


## A step stops once its time is up: at most one thing beyond it.
func _check_budget() -> void:
	var prep: Node = Preparation.new()
	var applied := []
	for index in 5:
		prep.add(prep.Tier.ESSENTIAL, "slow%d" % index, Callable(), func(_result: Variant) -> void:
			OS.delay_msec(6)
			applied.append(index))
	prep.step(8000)
	check(applied.size() == 2, "Two of 6 ms fit a step of 8 ms and one beyond: %d" % applied.size())
	prep.step(0)
	check(applied.size() == 3, "A step always does one")
	prep.free()
	_completed += 1


func _check_cancel() -> void:
	var prep: Node = Preparation.new()
	var applied := []
	var note := func(name: String) -> Callable:
		return func(_result: Variant) -> void: applied.append(name)
	prep.add(prep.Tier.ESSENTIAL, "lang:one", func() -> int:
		OS.delay_msec(20)
		return 1, note.call("lang:one"))
	prep.add(prep.Tier.ESSENTIAL, "lang:two", Callable(), note.call("lang:two"))
	prep.add(prep.Tier.ESSENTIAL, "other", Callable(), note.call("other"))
	prep.step(0) # "lang:one" is on a worker now
	prep.cancel("lang:")
	_run(prep, func() -> bool: return prep.done(prep.Tier.IDLE))
	check(applied == ["other"], "What was cancelled is never applied: %s" % [applied])
	prep.free()
	_completed += 1


func _check_shutdown() -> void:
	var prep: Node = Preparation.new()
	var applied := []
	var finished := []
	var finished_lock := Mutex.new()
	for index in 12:
		prep.add(prep.Tier.ESSENTIAL, "work%d" % index, func() -> int:
			OS.delay_msec(5)
			finished_lock.lock()
			finished.append(index)
			finished_lock.unlock()
			return index, func(_result: Variant) -> void: applied.append(index))
	prep.step(0)
	var running: int = prep.running()
	prep.shutdown()
	check(running > 0 and prep.running() == 0 and prep.done(prep.Tier.IDLE), "Nothing is left under way")
	check(finished.size() == running, "What had begun was waited for: %d of %d" % [finished.size(), running])
	prep.step()
	check(applied.size() <= 1, "And nothing more is applied: %d" % applied.size())
	prep.free()
	_completed += 1
