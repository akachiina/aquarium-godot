extends SceneTree
## The title printed over a save card: the event's name in the language's event.dat.

const Cards := preload("res://story/story_save_cards.gd")

var _failures := 0


func _initialize() -> void:
	var en := Cards.new(null, null, null, null, "en")
	check(en._title_of("aqu_01_01:0004") == "The Usual Dream", "The opening is named")
	check(en._title_of("aqu_01_02:0120") == "A Hectic Day", "The second event is named")
	check(en._title_of("AQU_02_14B:0001") == "Night of Celebration", "Every script of the table, whatever its case")
	check(en._title_of("hub_01_01:0001") == "", "A script with no event row has no title")
	var jp := Cards.new(null, null, null, null, "jp")
	check(jp._title_of("aqu_01_01:0004") == "いつもの夢", "The Japanese table names it in Japanese")
	if _failures == 0:
		print("Story title checks passed")
	quit(1 if _failures else 0)


func check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
