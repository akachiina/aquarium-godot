extends RefCounted
## Common tab construction and selection; screen transitions remain with each screen.

const AtlasButton := preload("res://presentation/atlas_button.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const ENTRANCE_DISTANCE := 45.0
const Table := preload("res://config/button_table.gd")


static func entrance_offset(elapsed: float, ticks: int) -> float:
	return -ENTRANCE_DISTANCE * (1.0 - BarMotion.travel(floorf(elapsed), ticks))


## System.dat's native menu-skip mask can make the side bar snap on its first tick.
static func instant_native_entrance(root: String) -> bool:
	return (native_timing_flags(root) & 8) != 0


static func native_timing_flags(root: String) -> int:
	var data := Table.new().load_table(root.path_join("config/system.dat"))
	return int(data.rows[0][773]) if data.ok and not data.rows.is_empty() and data.rows[0].size() > 773 else 0


static func native_entrance_offset(elapsed: float, count: int) -> int:
	return -int(ENTRANCE_DISTANCE) + floori(ENTRANCE_DISTANCE * BarMotion.travel(floorf(elapsed), count))


## CTabBar samples the live position on BACK. Stock System.dat keeps the
## bar home during the fade; without bit 8 it slides back out to the left.
static func native_exit_offset(start: float, elapsed: float, ticks: int, instant: bool) -> int:
	var target := 0.0 if instant else -ENTRANCE_DISTANCE
	var progress := BarMotion.travel(floorf(elapsed), 1 if instant else ticks)
	return roundi(start) + int((target - roundi(start)) * progress)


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
