extends RefCounted
## The PC bar's travel decelerates as its remaining ticks count down.

static func ticks(speed: float) -> int:
	return maxi(1, (32 - roundi(clampf(speed, 0.0, 100.0) * 32.0 / 100.0)) / 2)


static func travel(elapsed: float, count: int) -> float:
	var tick := clampf(elapsed, 0.0, count)
	return tick * (2 * count + 1 - tick) / float(count * (count + 1))
