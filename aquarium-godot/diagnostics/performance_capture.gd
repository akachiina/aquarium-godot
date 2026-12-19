extends RefCounted
## Aggregates foreground callback intervals, not GPU/display presentation timestamps.
## No collection, disk access or per-frame allocations are needed while inactive.

const FINE_BINS := 128 # one millisecond per bucket
const LONG_BINS := [250, 500, 1000, 2000] # final overflow bucket uses the observed max
const SPIKE_LIMIT := 12
const SAMPLE_LIMIT := 90
const EVENT_LIMIT := 128
const INTERVAL_USEC := 5_000_000

# Main-thread instrumentation is attached only while a recording is active.
static var current: RefCounted
var beat := ""
const CUES := [&"icon", &"layer", &"stand", &"stand_move", &"expression", &"movie", &"object", &"move", &"window", &"shake", &"background", &"flash", &"filter_flash", &"raster", &"blur", &"crossfade", &"wipe", &"zoom", &"pan", &"screen_zoom", &"mosaic_reveal", &"fade", &"plane_move", &"wait"]
var commands: Array[StringName] = []
var executed := {}
var totals := {}
var _worker_cost := {}
var operations := {}
var _rd_pipelines := false
var _accepted := -1
var _inputs := 0
var active := false
var _start := 0
var _last := -1
var _next_sample := 0
var _frames := 0
var _total := 0
var _max := 0
var _slow_60 := 0
var _slow_30 := 0
var _hitches := 0
var _bins := PackedInt64Array()
var _spikes: Array = []
var _events: Array = []
var _samples: Array = []
var _peaks := {}
var _events_lost := 0
var _samples_lost := 0

func start(now: int) -> void:
	active = true
	_rd_pipelines = RenderingServer.get_rendering_device() != null
	reset_clock()
	beat = ""
	commands.clear()
	totals.clear()
	_worker_cost.clear()
	_start = now
	_last = -1
	_next_sample = now
	_frames = 0
	_total = 0
	_max = 0
	_slow_60 = 0
	_slow_30 = 0
	_hitches = 0
	_bins.resize(FINE_BINS + LONG_BINS.size() + 1)
	_bins.fill(0)
	_spikes.clear()
	_events.clear()
	_samples.clear()
	_peaks.clear()
	_events_lost = 0
	_samples_lost = 0

func reset_clock() -> void:
	_last = -1
	operations.clear()
	executed.clear()
	_accepted = -1
	_inputs = 0

## RenderingDevice counters are cumulative, not GPU timings.
func pipeline_counts() -> Variant:
	if not _rd_pipelines:
		return null
	return {"canvas": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)),
		"draw": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)),
		"specialization": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION))}

## Keep only generated script positions, never dialogue or resource paths.
func story_step(id: String, cues: Array) -> void:
	beat = ""
	var fields := id.split(":")
	if fields.size() == 2 and fields[0].length() <= 24 and fields[1].length() == 4 and fields[1].is_valid_int():
		var safe := not fields[0].is_empty()
		for i in fields[0].length():
			var c := fields[0].unicode_at(i)
			safe = safe and ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95)
		if safe:
			beat = id
	commands.clear()
	for cue: Dictionary in cues:
		var kind: StringName = cue.get("c", "")
		if kind in CUES and kind not in commands:
			commands.append(kind)

func cue_run(kind: StringName) -> void:
	if kind in CUES:
		executed[kind] = int(executed.get(kind, 0)) + 1

## Called on the main thread with fixed operation names.
func span(label: StringName, elapsed: int) -> void:
	_add_span(operations, label, elapsed)
	_add_span(totals, label, elapsed)

func _add_span(table: Dictionary, label: StringName, elapsed: int) -> void:
	var row: Dictionary = table.get(label, {})
	if row.is_empty():
		row = {"calls": 0, "usec": 0, "max_usec": 0}
		table[label] = row
	row.calls += 1
	row.usec += elapsed
	row.max_usec = maxi(row.max_usec, elapsed)

# Worker results arrive after a join. Never book their elapsed wall time to
# the collecting frame as main-thread work. Keep the original timestamps.
func worker_completed(begin: int, end: int) -> void:
	if begin < _start or end < begin:
		return
	var elapsed := end - begin
	_add_span(totals, &"worker_image_build", elapsed)
	if elapsed >= int(_worker_cost.get("usec", 0)):
		_worker_cost = {"start_ms": (begin - _start) / 1000.0,
			"end_ms": (end - _start) / 1000.0, "usec": elapsed}

func advance_applied(begin: int) -> void:
	if begin >= _start:
		span(&"advance_to_stage_applied", Time.get_ticks_usec() - begin)

func accept_input(now: int) -> void:
	if _accepted < 0:
		_accepted = now
	_inputs += 1

func after_draw() -> void:
	if _accepted < 0:
		return
	span(&"accepted_input_to_post_draw", Time.get_ticks_usec() - _accepted)
	_accepted = -1

## True only when an optional, infrequent engine/cache sample is due.
func frame(now: int) -> bool:
	if not active:
		return false
	var interval := now - _last
	if _last >= 0 and interval > 0:
		_total += interval
		_frames += 1
		_max = maxi(_max, interval)
		if interval > 16667:
			_slow_60 += 1
		if interval > 33333:
			_slow_30 += 1
			if _spikes.size() < SPIKE_LIMIT or interval > int(_spikes.back().usec):
				if _spikes.size() == SPIKE_LIMIT:
					_spikes.pop_back()
				_spikes.append({"at_ms": (now - _start) / 1000.0, "usec": interval,
					"last_beat": beat, "incoming_cue_types": commands.duplicate(),
					"pipeline_counts": pipeline_counts(), "accepted_inputs": _inputs, "executed_cues": executed.duplicate(), "operations": operations.duplicate(true)})
				_spikes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.usec > b.usec)
		if interval >= 100000:
			_hitches += 1
		var ms := ceili(interval / 1000.0)
		var bucket := ms - 1
		if ms > FINE_BINS:
			bucket = FINE_BINS
			while bucket - FINE_BINS < LONG_BINS.size() and ms > LONG_BINS[bucket - FINE_BINS]:
				bucket += 1
		_bins[bucket] += 1
	operations.clear()
	executed.clear()
	_inputs = 0
	_last = now
	if now < _next_sample:
		return false
	_next_sample = now + INTERVAL_USEC
	return true

func mark(label: StringName, now: int) -> void:
	if not active:
		return
	if _events.size() == EVENT_LIMIT:
		_events.pop_front()
		_events_lost += 1
	_events.append({"ms": (now - _start) / 1000.0, "event": label})

func sample(now: int, values: Dictionary) -> void:
	if _samples.size() == SAMPLE_LIMIT:
		_samples.pop_front()
		_samples_lost += 1
	for key: String in values:
		if values[key] is float or values[key] is int:
			_peaks[key] = maxf(float(_peaks.get(key, values[key])), float(values[key]))
	_samples.append({"ms": (now - _start) / 1000.0, "values": values})

func _quantile(percent: float) -> Variant:
	if _frames == 0:
		return null
	var target := ceili(_frames * percent)
	var count := 0
	for index in _bins.size():
		count += _bins[index]
		if count >= target:
			if index < FINE_BINS:
				return index + 1
			if index < FINE_BINS + LONG_BINS.size():
				return LONG_BINS[index - FINE_BINS]
			return ceili(_max / 1000.0)
	return null

func report(now: int) -> Dictionary:
	var histogram := {}
	for index in _bins.size():
		if _bins[index] == 0:
			continue
		var label := str(index + 1)
		if index >= FINE_BINS:
			label = str(LONG_BINS[index - FINE_BINS]) if index < FINE_BINS + LONG_BINS.size() else ">2000"
		histogram[label] = _bins[index]
	return {
		"schema": 2, "platform": OS.get_name(), "engine": Engine.get_version_info().get("string", ""),
		"renderer": RenderingServer.get_current_rendering_method(), "display_driver": DisplayServer.get_name(),
		"capture_start_after_engine_ms": _start / 1000.0, "elapsed_ms": (now - _start) / 1000.0,
		"frame_intervals": _frames, "sampled_foreground_ms": _total / 1000.0,
		"mean_callback_fps": _frames * 1000000.0 / _total if _total > 0 else null,
		"p50_upper_ms": _quantile(0.50), "p95_upper_ms": _quantile(0.95), "p99_upper_ms": _quantile(0.99),
		"max_ms": _max / 1000.0 if _frames > 0 else null, "over_16_667_ms": _slow_60,
		"over_33_333_ms": _slow_30, "at_least_100_ms": _hitches,
		"histogram_upper_ms": histogram, "worst_foreground_intervals": _spikes.duplicate(),
		"longest_worker_image_build": _worker_cost.duplicate(),
		"operation_totals": totals.duplicate(true), "events": _events.duplicate(), "events_discarded": _events_lost,
		"samples": _samples.duplicate(), "samples_discarded": _samples_lost, "sample_peaks": _peaks.duplicate()
	}
