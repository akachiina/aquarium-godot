extends RefCounted
## Shared PC system-bar geometry, artwork and disabled state.

const AtlasButton := preload("res://presentation/atlas_button.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const ORIGIN := Vector2(1118, 1043)


static func setup_button(button: AtlasButton, atlas: Pages, row: Array) -> bool:
	var sequence := int(row[3])
	var states: Array[int] = [sequence, sequence, -1]
	return button.setup(atlas, states, ORIGIN + Vector2(row[0], row[1]))


static func set_enabled(button: AtlasButton, enabled: bool) -> void:
	button.disabled = not enabled
	button.modulate = Color.WHITE if enabled else Color(0.5, 0.5, 0.5)
