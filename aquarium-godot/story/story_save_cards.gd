extends RefCounted
## Shared original slot artwork for the edge preview and the full save/load menu.

const Table := preload("res://config/button_table.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const Runner := preload("res://story/story_runner.gd")
const Library := preload("res://story/story_library.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Saves := preload("res://story/story_saves.gd")
const Visuals := preload("res://story/story_visuals.gd")
const CARD_SIZE := Vector2(631, 226)

var _atlas: Pages
var store: Saves
var _font: Font
var _visuals: Visuals
var _language: String
var _titles := {} # language -> {script: title}
var _pumped := -1 # the frame the cache was last pumped for the cards


func _init(atlas: Pages, saves: Saves, font: Font, visuals: Visuals, language: String) -> void:
	_atlas = atlas
	store = saves
	_font = font
	_visuals = visuals
	_language = language


func set_language(language: String) -> void:
	_language = language
	forget()


## Asks again about saves that did not resolve: the story data may only have been missing.
func forget() -> void:
	store.cards.forget()


func set_visuals(visuals: Visuals) -> void:
	_visuals = visuals


## The title the original prints over a card: the event's name in the language's event.dat (column 1) for the
## script the saved line belongs to. Scripts with no event row (the hubs, the extra episodes) have none.
func _title_of(line_id: String) -> String:
	var script := line_id.get_slice(":", 0).to_lower()
	if not _titles.has(_language):
		var titles := {}
		var table: Dictionary = Table.new().load_table(Localized.table("user://game", _language, "event.dat"))
		if table.get("ok", false):
			for row: Array in table.rows:
				var key := str(row[4]).get_basename().to_lower()
				if not titles.has(key): # the first row of a script names it
					titles[key] = str(row[1])
		_titles[_language] = titles
	return str(_titles[_language].get(script, ""))


func comment_text(slot: int) -> String:
	var entry := store.peek(slot)
	if not str(entry.get("comment", "")).is_empty():
		return entry.comment
	var snapshot: Dictionary = entry.get("snapshot", {})
	var line: Dictionary = {} if snapshot.is_empty() else store.cards.get_card(snapshot, _language)
	if line.is_empty():
		line = Runner.describe(_language, snapshot)
	return str(line.get("text", "")).replace("\n", " ").strip_edges()


static func format_timestamp(value: String) -> String:
	return value.replace("-", "/").replace("T", " ")


func draw_card(canvas: CanvasItem, slot: int, position: Vector2, edge := false,
		highlighted := false, opacity := 1.0, editing := false, outer := Transform2D.IDENTITY) -> void:
	if opacity <= 0.0:
		return
	var entry := store.stored(slot)
	var found: Variant = _line_of(canvas, entry.get("snapshot", {}))
	var line: Dictionary = found if found != null else {}
	if found != null and line.is_empty() and entry.has("snapshot"):
		entry = {"locked": true} # an unresolvable save reads as locked
	var thumbnail := Rect2(position + (Vector2(8, 43) if edge else Vector2(24, 48)), Vector2(278, 156))
	if edge:
		var panel := Rect2(position, CARD_SIZE)
		canvas.draw_rect(panel, Color("#f9f8f5"))
		canvas.draw_rect(panel, Color("#ee88a8"), false, 2)
	else:
		var number := slot if slot <= Saves.SLOT_COUNT else (slot - 1) % 24 + 1
		if slot > 144:
			number = slot - 144
		canvas.draw_string(_font, position + Vector2(14, 33), str(number), HORIZONTAL_ALIGNMENT_LEFT,
			-1, 22, Color(Color("#ee88a8"), opacity))
		canvas.draw_line(position + Vector2(14, 37), position + Vector2(625, 37), Color(Color("#d9d9d9"), opacity))
	_atlas.draw_page(canvas, _atlas.first_page(4 if entry.get("locked", false) else 3), position, opacity)
	if found == null: # its turn has not come
		return
	if line.is_empty():
		_atlas.draw_page(canvas, _atlas.first_page(37), thumbnail.position, opacity)
		var empty := "<<  NO DATA  >>" if edge else "<<   N O  D A T A   >>"
		_label(canvas, position + (Vector2(300, 70) if edge else Vector2(333, 80)), empty, 24, Color("#fff074"), opacity)
		var locked := bool(entry.get("locked", false))
		var note := "Middle-click to %s save data." % ("unlock" if locked else "lock")
		if _language != "en":
			note = "中クリックでセーブデータを%s" % ("ロック解除" if locked else "ロック")
		if edge:
			note = ("Left-click to save\nRight-click to load\n" if _language == "en" else "左クリックでセーブ\n右クリックでロード\n") + note
		elif _language == "en":
			note = "*Middle-click\nto %s save data." % ("unlock" if locked else "lock")
		var note_position := position + (Vector2(286, 108) if edge else Vector2(297, 130))
		if not edge and _language == "en":
			for part in note.split("\n"):
				var width := _font.get_string_size(part, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
				_label(canvas, note_position + Vector2((333.0 - width) / 2.0, 0), part, 24, Color("#21e8fa"), opacity)
				note_position.y += 26
			return
		canvas.draw_multiline_string_outline(_font, note_position, note,
			HORIZONTAL_ALIGNMENT_CENTER, 333, 24, 4, 5, Color(Color.BLACK, opacity))
		canvas.draw_multiline_string(_font, note_position, note,
			HORIZONTAL_ALIGNMENT_CENTER, 333, 24, 4, Color(Color("#21e8fa"), opacity))
		return
	_picture(canvas, line.stage, thumbnail, opacity, outer)
	var title := _title_of(str(line.id))
	if not title.is_empty():
		_label(canvas, position + (Vector2(7, 29) if edge else Vector2(32, 29)), title, 24, Color("#fa85a9"), opacity)
	var excerpt := str(line.text).replace("\n", " ").strip_edges()
	if not str(entry.get("comment", "")).is_empty():
		excerpt = entry.comment
	var visible_excerpt := excerpt.left(64)
	if excerpt.length() > visible_excerpt.length():
		visible_excerpt += "…"
	var text_position := position + (Vector2(300, 64) if edge else Vector2(330, 72))
	if not editing:
		canvas.draw_multiline_string_outline(_font, text_position, visible_excerpt,
			HORIZONTAL_ALIGNMENT_LEFT, 295, 24, 6, 5, Color(Color.BLACK, opacity))
		canvas.draw_multiline_string(_font, text_position, visible_excerpt,
			HORIZONTAL_ALIGNMENT_LEFT, 295, 24, 6, Color(Color("#fff074"), opacity))
	var time := format_timestamp(Time.get_datetime_string_from_unix_time(int(entry.saved_at)))
	_label(canvas, position + (Vector2(300, 207) if edge else Vector2(325, 207)),
		time, 24, Color("#00e8ed"), opacity)


func draw_thumbnail(canvas: CanvasItem, slot: int, position: Vector2, outer := Transform2D.IDENTITY) -> void:
	var thumbnail := Rect2(position + Vector2(24, 48), Vector2(278, 156))
	var found: Variant = _line_of(canvas, store.stored(slot).get("snapshot", {}))
	if found == null:
		return
	var line: Dictionary = found
	if line.is_empty():
		_atlas.draw_page(canvas, _atlas.first_page(37), thumbnail.position, 1.0)
	else:
		_picture(canvas, line.stage, thumbnail, 1.0, outer)


## A slot's screen, once its pictures are there: the menu opens at once and they appear as they
## arrive, as the original's thumbnails do.
func _picture(canvas: CanvasItem, stage: Dictionary, destination: Rect2, opacity: float, outer: Transform2D) -> void:
	if _visuals.ready(stage):
		_visuals.draw_picture(canvas, stage, destination, opacity, outer)
		return
	_visuals.request(stage, 1)
	if _pumped != Engine.get_process_frames():
		_pumped = Engine.get_process_frames()
		Visuals.cache().pump(0) # one picture a frame: a thumbnail is not worth a late one
	_redraw_later(canvas)


## What a slot shows: its card, {} when it cannot be resolved, or null while a worker finds out
## (only saves from before there were cards, once).
func _line_of(canvas: CanvasItem, snapshot: Dictionary) -> Variant:
	if snapshot.is_empty():
		return {}
	var card := store.cards.get_card(snapshot, _language)
	if not card.is_empty():
		return card
	if not store.cards.request(snapshot, _language):
		return {}
	store.cards.pump()
	_redraw_later(canvas)
	return null


func _redraw_later(canvas: CanvasItem) -> void:
	var tree := canvas.get_tree()
	if not tree.process_frame.is_connected(canvas.queue_redraw):
		tree.process_frame.connect(canvas.queue_redraw, CONNECT_ONE_SHOT)


func _label(canvas: CanvasItem, position: Vector2, text: String, height: int, color: Color, opacity := 1.0) -> void:
	canvas.draw_string_outline(_font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1, height, 5, Color(Color.BLACK, opacity))
	canvas.draw_string(_font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1, height, Color(color, opacity))
