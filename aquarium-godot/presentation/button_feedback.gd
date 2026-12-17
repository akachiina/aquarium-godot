extends RefCounted
## Shared CButton focus envelope, pulse and additive color.

var progress := 0
var phase := 0
var _remainder := 0.0


func advance(delta: float, focused: bool) -> void:
	_remainder += minf(delta, 0.1)
	while _remainder >= 1.0 / 60.0:
		_remainder -= 1.0 / 60.0
		progress = step(progress, focused)
		phase = (phase + 1) % 64


func strength() -> float:
	return opacity(progress, phase)


func tick(focused: bool) -> void:
	progress = step(progress, focused)
	phase = (phase + 1) % 64


static func step(progress: int, focused: bool) -> int:
	return clampi(progress + (1 if focused else -1), 0, 8)


static func opacity(progress: int, phase: int) -> float:
	var wave := (1.0 + sin(TAU * phase / 64.0)) * 0.5
	return floorf(wave * progress * 32.0) / 256.0


static func additive(strength: float) -> Color:
	return Color(strength * 192.0 / 255.0, strength * 128.0 / 255.0, 0.0, 1.0)
