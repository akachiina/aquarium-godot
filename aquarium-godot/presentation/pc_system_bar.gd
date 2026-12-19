extends RefCounted
## Shared PC system-bar geometry, artwork and disabled state.

const AtlasButton := preload("res://presentation/atlas_button.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const ORIGIN := Vector2(1118, 1043)
const HEIGHT := 37 # SystemBar.spm rises from below the 1080px canvas.
const Motion := preload("res://presentation/bar_motion.gd")


static func entrance_offset(elapsed: float, count: int) -> int:
	return HEIGHT - floori(float(HEIGHT) * Motion.travel(floorf(elapsed), count))


## The native bar's linear 8-bit opacity is separate from its triangular motion.
static func opacity_at(elapsed: float, count: int, opening: bool, initial := 1.0) -> float:
	var age := clampi(floori(elapsed), 0, count)
	var units := 256 if initial >= 1.0 else roundi(clampf(initial, 0.0, 1.0) * 255.0)
	var alpha := 256 * age / count if opening else units - units * age / count
	return mini(255, alpha) / 255.0



static func setup_button(button: AtlasButton, atlas: Pages, row: Array) -> bool:
	var sequence := int(row[3])
	var states: Array[int] = [sequence, sequence, -1]
	return button.setup(atlas, states, ORIGIN + Vector2(row[0], row[1]))


static func set_enabled(button: AtlasButton, enabled: bool) -> void:
	button.disabled = not enabled
	button.modulate = Color.WHITE if enabled else Color(0.5, 0.5, 0.5)
