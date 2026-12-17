extends RefCounted
## Common tab construction and selection; screen transitions remain with each screen.

const AtlasButton := preload("res://presentation/atlas_button.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const ENTRANCE_DISTANCE := 45.0


static func entrance_offset(elapsed: float, ticks: int) -> float:
	return -ENTRANCE_DISTANCE * (1.0 - BarMotion.travel(floorf(elapsed), ticks))


static func create_button(atlas: Pages, row: Array, origin: Vector2, row_index: int) -> AtlasButton:
	var button := AtlasButton.new()
	var states: Array[int] = [int(row[3]), int(row[4]), int(row[5])]
	if not button.setup(atlas, states, origin + Vector2(row[0], row[1])):
		button.free()
		return null
	button.name = "Row%d" % row_index
	button.steady_highlight = states[2] >= 0
	return button


static func select(buttons: Array[AtlasButton], index: int) -> void:
	for i in buttons.size():
		if buttons[i] != null:
			buttons[i].active = i == index
