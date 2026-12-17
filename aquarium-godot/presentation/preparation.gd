extends Node
## Prepares what screens will need, by priority: what is essential while NOW LOADING shows, then what
## comes soon, then the rest. A task's `work` runs on a worker thread (files and Images only); its
## `apply` takes the result on the main thread, a few milliseconds a frame. A tier is finished before
## the next is begun, and within it things are applied in the order they were asked, so a task may rely
## on what was asked before it.

enum Tier { ESSENTIAL, SOON, IDLE }

const SLICE_USEC := 8000

var _tiers: Array = [[], [], []] # of {id, work, apply, task, result, cancelled}
var _workers := clampi(OS.get_processor_count() - 1, 1, 4)


func add(tier: Tier, id: String, work: Callable, apply := Callable()) -> void:
	_tiers[tier].append({"id": id, "work": work, "apply": apply, "task": -1, "result": {}, "cancelled": false})


## Whether `tier` and every one before it have nothing left.
func done(tier: Tier) -> bool:
	for index in tier + 1:
		if not _tiers[index].is_empty():
			return false
	return true


## How many pieces of work are on a worker.
func running() -> int:
	var count := 0
	for tier: Array in _tiers:
		for entry: Dictionary in tier:
			if entry.task >= 0:
				count += 1
	return count


## Forgets the tasks whose id begins with `prefix`; work already under way ends and is not applied.
func cancel(prefix: String) -> void:
	for tier: Array in _tiers:
		for index in range(tier.size() - 1, -1, -1):
			var entry: Dictionary = tier[index]
			if not str(entry.id).begins_with(prefix):
				continue
			if entry.task >= 0:
				entry.cancelled = true
			else:
				tier.remove_at(index)


## A frame's share: starts work and applies what is ready, for up to `usec` (one thing at least).
func step(usec := SLICE_USEC) -> void:
	var started := Time.get_ticks_usec()
	var applied := false
	for tier: Array in _tiers:
		_start(tier)
		while not tier.is_empty():
			var entry: Dictionary = tier[0]
			if entry.task >= 0 and not WorkerThreadPool.is_task_completed(entry.task):
				return
			if applied and Time.get_ticks_usec() - started >= usec:
				return
			if entry.task >= 0:
				WorkerThreadPool.wait_for_task_completion(entry.task)
				entry.task = -1
			elif entry.work.is_valid() and entry.result.is_empty():
				_start(tier)
				return
			tier.pop_front()
			if not entry.cancelled and entry.apply.is_valid():
				applied = true
				entry.apply.call(entry.result.get("value"))
		# The next tier begins only once this one is empty, which it now is.


## Waits for the work under way and forgets everything.
func shutdown() -> void:
	for tier: Array in _tiers:
		for entry: Dictionary in tier:
			if entry.task >= 0:
				WorkerThreadPool.wait_for_task_completion(entry.task)
		tier.clear()


func _process(_delta: float) -> void:
	step()


func _exit_tree() -> void:
	shutdown()


func _start(tier: Array) -> void:
	var free := _workers - running()
	for entry: Dictionary in tier:
		if free <= 0:
			return
		if entry.task >= 0 or not entry.work.is_valid() or not entry.result.is_empty():
			continue
		# The worker only writes into its own dictionary, read after the task is waited for.
		var result: Dictionary = entry.result
		var work: Callable = entry.work
		result["pending"] = true
		entry.task = WorkerThreadPool.add_task(func() -> void: result["value"] = work.call())
		free -= 1
