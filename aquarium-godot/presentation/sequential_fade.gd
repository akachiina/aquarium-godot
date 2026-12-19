extends RefCounted
## Character timing shared by the story and the CONFIG message sample.

const GLYPH_TICKS := 6


static func speed_level(percent: float) -> int:
	return roundi(clampf(percent, 0.0, 100.0) * 32.0 / 100.0)


## Drawn glyphs have a start tick; ASCII spaces take time but do not draw. Wrapping
## is already resolved by the caller. Each segment starts its own delay clock.
static func starts(lines: Array[String], speed: int, punctuation: bool, span: Vector2i) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	var delay := 0
	for line in lines:
		for character in line:
			var inside := result.size() >= span.x and result.size() < span.y
			if character != " ":
				result.append(ceili(delay / 8.0) if inside and speed < 32 else 0)
			if inside:
				var step := 32 - speed
				# FUN_00683bb0 handles the half-width comma even when the Japanese marks are off.
				if character == "," or (punctuation and character in ["。", "、", "…"]):
					delay += 4 * step
				else:
					delay += step / (2 if character.unicode_at(0) < 128 else 1)
	return result


static func end_tick(ticks: PackedFloat32Array, speed: int, span: Vector2i) -> int:
	var end := mini(ticks.size(), span.y)
	return int(ticks[end - 1]) + GLYPH_TICKS if speed < 32 and end > span.x else 0


static func half_widths(text: String) -> int:
	var count := 0
	for character in text:
		var code := character.unicode_at(0)
		count += 1 if code < 128 or (code >= 0xff61 and code <= 0xff9f) else 2
	return count


static func auto_hold_ticks(text: String, percent: float) -> int:
	return (half_widths(text.replace("\n", "")) + 100) * (32 - speed_level(percent)) / 20 + 1


static func alpha(elapsed: float, delay: float, duration: float) -> float:
	return clampf((floorf(elapsed) - delay) / duration, 0.0, 1.0)
