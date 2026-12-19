extends RefCounted
## CSavePanelItem draws the bank prefix and the digits from Save.spm, not a system font.

const Pages := preload("res://presentation/sprite_pages.gd")
const Saves := preload("res://story/story_saves.gd")


static func draw(canvas: CanvasItem, atlas: Pages, point: Vector2, slot: int, protected: bool) -> void:
	atlas.draw_page(canvas, atlas.first_page(2 if protected else 1), point, 1)
	var digits := 5
	var number := slot
	var top := 25
	if slot >= Saves.AUTO_FIRST:
		var quick := slot >= Saves.QUICK_FIRST
		number -= (Saves.QUICK_FIRST if quick else Saves.AUTO_FIRST) - 1
		atlas.draw_page(canvas, atlas.first_page(36 if quick else 25), point + Vector2(15, 19), 1)
		digits = 26 if quick else 15
		top += 8
	var first := 15 if number < 10 else (10 if number < 100 else 6)
	for digit: String in str(number):
		atlas.draw_page(canvas, atlas.first_page(digits + int(digit)), point + Vector2(first, top), 1)
		first += 9
