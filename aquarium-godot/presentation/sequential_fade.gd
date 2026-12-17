extends RefCounted
## Fixed-position reveal used for both dialogue glyphs and save cards.


static func alpha(elapsed: float, delay: float, duration: float) -> float:
	return clampf((floorf(elapsed) - delay) / duration, 0.0, 1.0)
