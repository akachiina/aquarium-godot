extends RefCounted
## NewIcon bobs independently of the menu-speed fade. Its page supplies its own pivot.
const BarMotion := preload("res://presentation/bar_motion.gd")
const PERIOD := 48

var tick := 0
var level := 0
var duration: int


func _init(fade_ticks: int) -> void:
	duration = maxi(fade_ticks, 1)


func advance(frames: int, wanted: bool) -> void:
	tick = (tick + frames) % PERIOD
	level = clampi(level + (frames if wanted else -frames), 0, duration)


func opacity() -> float:
	return floorf(256.0 * BarMotion.travel(level, duration)) / 256.0


static func offset(age: int) -> int:
	var turn := (65536 * (age % PERIOD)) / PERIOD
	var cosine := int(1024.0 * cos(TAU * turn / 65536.0))
	return 4 - (8 + ((8 * cosine + 512) >> 10)) / 2
