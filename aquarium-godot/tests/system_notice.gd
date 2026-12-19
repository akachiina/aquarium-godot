extends SceneTree
## The native CInfoMessage clock, palette, replacement and preference behavior.
const Settings := preload("res://config/settings.gd")
const Notice := preload("res://presentation/system_notice.gd")
const Saves := preload("res://story/story_saves.gd")
const SavingIndicator := preload("res://presentation/saving_indicator.gd")
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var alpha: Array[int] = []
	for tick in range(7):
		alpha.append(Notice._glyph_opacity(16, tick))
	_check(alpha == [255, 214, 171, 128, 86, 43, 0],
		"glyph entry is immediate and its six-tick exit quantizes toward zero")
	var settings := Settings.new("user://test-system-notice.cfg")
	settings.set_values({"ui_language": "en", "option_193": 193, "menu_animation_speed": 50})
	var toast := Notice.new()
	toast.setup("user://game", ThemeDB.fallback_font, 16, settings)
	root.add_child(toast)
	_check([Saves.slot_label(120), Saves.slot_label(121), Saves.slot_label(144),
		Saves.slot_label(145), Saves.slot_label(156)] == ["120", "AUTO 1", "AUTO 24", "QUICK 1", "QUICK 12"],
		"the three original slot numbering schemes do not overlap")
	_check(not toast.visible and not toast.is_processing(), "the idle notice neither draws nor processes")
	toast.present_key("MSG_SAVE_LOAD", ["AUTO 5"], false, "Loaded to slot %s.")
	_check(toast.message == "Loaded to slot AUTO 5." and toast._ink() == Color8(0, 255, 0),
		"load is localized and transient green")
	var first: Dictionary = toast._notice_frame(0)
	var mid: Dictionary = toast._notice_frame(4)
	var hold: Dictionary = toast._notice_frame(8)
	var peak: Dictionary = toast._notice_frame(40)
	_check(first.rect.size.y == 0 and mid.rect.size.y == 22
		and hold.rect == Rect2(toast.notice_bounds()) and peak.fill == Color8(63, 63, 95),
		"triangular entry and native hold pulse")
	_tick(toast, 135)
	_check(not toast.message.is_empty(), "128-tick hold has not ended at age 135")
	_tick(toast, 1)
	_check(toast.message.is_empty() and toast.visible and toast._leaving.size() == 1,
		"the notice becomes outgoing at age 136")
	_tick(toast, 8)
	_check(not toast.visible and not toast.is_processing(), "a full exit takes eight ticks")

	# A new CONFIG speed changes the outgoing plate, not the glyph clock created with the notice.
	toast.present("Before CONFIG speed change")
	settings.set_value("menu_animation_speed", 100)
	toast.dismiss()
	_check(toast._leaving[0].speed == 32 and toast._leaving[0].get("glyph_speed", -1) == 16,
		"the plate closes at the current speed, the glyphs keep their creation speed")
	_tick(toast, 1)
	_check(not toast.visible, "glyphs are removed when the faster outgoing plate is retired")
	toast.clear()
	settings.set_value("menu_animation_speed", 50)
	toast.present("Move", false, -1, true)
	_tick(toast, 400)
	_check(toast.message == "Move" and toast._ink() == Color8(0, 255, 255),
		"persistent instructions use cyan and repeat the hold")
	toast.present("Unavailable", true)
	_check(toast._leaving.size() == 1 and toast._leaving[0].text == "Move"
		and toast._leaving[0].age == 136 and toast._ink() == Color8(255, 0, 0),
		"the old notice exits while a red failure begins")
	settings.set_value("option_193", 194)
	toast.present("Should not be shown")
	_check(toast.message.is_empty() and toast._leaving.size() == 2,
		"hidden System messages still release the old notice, but do not open a new one")
	_tick(toast, 8)
	_check(not toast.visible, "no hidden notification is kept active")

	settings.set_values({"ui_language": "jp", "option_193": 193, "menu_animation_speed": 100})
	if FileAccess.file_exists("user://game/language/nexas_japanese.lngt"):
		toast.set_blocked(true)
		toast.present_key("MSG_SAVE_AUTOSAVE")
		_check(toast.message == "オートセーブしました" and not toast.visible and not toast.is_processing(),
			"the original Japanese catalogue is used; a load hold delays first paint")
		toast.set_blocked(false)
		_check(toast.visible and toast._notice_tick == 0.0 and toast._entrance_speed == 32,
			"delivery starts from the first animation frame after the load")
	var marker := SavingIndicator.new()
	marker.setup("user://game")
	root.add_child(marker)
	if FileAccess.file_exists("user://game/system/saving.spm"):
		_check(marker._page == 0 and marker._atlas.bounds(0) == Rect2(0, -19, 20, 20),
			"the real saving sprite is one 20 × 20 page at the native local offset")
	var finished: Array[String] = []
	marker.finished.connect(func(kind: String) -> void: finished.append(kind))
	marker.begin("auto")
	for tick in 60:
		marker._process(1.0 / 60.0)
	_check(marker.visible and marker._phase == ((60 * 0x71C) & 0xFFFF) and finished.is_empty(),
		"the icon rotates at the native rate for the full 60 ticks")
	marker._process(1.0 / 60.0)
	_check(not marker.visible and finished == ["auto"], "the autosave message is released on the following tick")
	marker.begin("auto")
	marker._process(1.0 / 60.0)
	marker.begin("quick")
	_check(marker._phase == 0x71C and marker._age == 0, "a new queued save reuses the current rotation")
	for tick in 61:
		marker._process(1.0 / 60.0)
	_check(finished == ["auto", "quick"], "the last queued kind picks the completion notice")
	marker.queue_free()
	toast.queue_free()
	await process_frame
	print("System notice: %d failures" % _failures)
	quit(int(_failures > 0))


func _tick(notice: Notice, frames: int) -> void:
	for frame in frames:
		notice._process(1.0 / 60.0)


func _check(condition: bool, note: String) -> void:
	if not condition:
		_failures += 1
		push_error(note)
