extends RefCounted
## Shared original slot artwork for the edge preview and the full save/load menu.

const Notice := preload("res://presentation/system_notice.gd")
const Table := preload("res://config/button_table.gd")
const UiLocale := preload("res://presentation/ui_locale.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const Runner := preload("res://story/story_runner.gd")
const Library := preload("res://story/story_library.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Saves := preload("res://story/story_saves.gd")
const Visuals := preload("res://story/story_visuals.gd")
const CARD_SIZE := Vector2(631, 226)


## The scene extends beyond the camera. Only the part in the thumbnail belongs on a card.
class PictureBox extends Control:
	var ink := Node2D.new()
	var visuals: Visuals
	var stage: Dictionary
	var opacity := 1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		use_parent_material = true
		ink.use_parent_material = true
		add_child(ink)
		ink.draw.connect(func() -> void:
			visuals.draw_picture(ink, stage, Rect2(Vector2.ZERO, size), opacity, Transform2D.IDENTITY, true))

	func show_picture(renderer: Visuals, picture: Dictionary, rect: Rect2, alpha: float) -> void:
		position = rect.position
		if visuals != null and visuals != renderer:
			visuals.let_go(ink)
		size = rect.size
		visuals = renderer
		stage = picture
		opacity = alpha
		show()
		ink.queue_redraw()

	func retire() -> void:
		hide()
		if visuals != null:
			visuals.let_go(ink)
			visuals = null
		stage = {}

	func _exit_tree() -> void:
		retire()


## Reused by this canvas: at most one box per visible card, never one per save or animation frame.
class PictureRow extends Node2D:
	var used := 0

	func next_box() -> PictureBox:
		if used == get_child_count():
			add_child(PictureBox.new())
		used += 1
		return get_child(used - 1)

	func finish() -> void:
		for index in range(used, get_child_count()):
			var box: PictureBox = get_child(index)
			if box.visible:
				box.retire()
		used = 0

var _atlas: Pages
var store: Saves
var _font: Font
var _visuals: Visuals
var _language: String
var _titles := {} # language -> {script: title}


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
func _title_of(line_id: String, scene := "") -> String:
	var campaign_title := Runner.Campaigns.title_for_scene(scene)
	if not campaign_title.is_empty():
		return UiLocale.text(str(Runner.Campaigns.requirement(scene).id) + ".title", campaign_title)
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
	return UiLocale.text("save.chapter." + script.trim_suffix("_en"), str(_titles[_language].get(script, "")))


func comment_text(slot: int) -> String:
	var entry := store.peek(slot)
	if not str(entry.get("comment", "")).is_empty():
		return entry.comment
	var snapshot: Dictionary = entry.get("snapshot", {})
	var script_language := Runner.language_of(snapshot, _language)
	var line: Dictionary = {} if snapshot.is_empty() else store.cards.get_card(snapshot, script_language)
	if line.is_empty():
		line = Runner.describe(script_language, snapshot)
	return str(line.get("text", "")).replace("\n", " ").strip_edges()


static func format_timestamp(entry: Dictionary) -> String:
	# The original saves local civil time. Existing port saves have only a UTC timestamp.
	var local: Variant = entry.get("saved_local")
	var value: String = local if local is String and not local.is_empty() else \
		Time.get_datetime_string_from_unix_time(int(entry.saved_at))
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
		# CSaveInfo grows/shrinks the backing plate around its center. Its text
		# and thumbnail fade at fixed positions rather than scaling with the plate.
		var grow_by := CARD_SIZE * ((32.0 - floorf(32.0 * opacity)) / 512.0)
		var panel := Rect2(position - grow_by, CARD_SIZE + 2.0 * grow_by)
		canvas.draw_rect(panel, Color(Color("#f9f8f5"), opacity))
		canvas.draw_rect(panel, Color(Color("#ee88a8"), opacity), false, 2)
	else:
		var number := slot if slot <= Saves.SLOT_COUNT else (slot - 1) % 24 + 1
		if slot > 144:
			number = slot - 144
		canvas.draw_string(_font, position + Vector2(14, 33), str(number), HORIZONTAL_ALIGNMENT_LEFT,
			-1, 22, Color(Color("#ee88a8"), opacity))
		canvas.draw_line(position + Vector2(14, 37), position + Vector2(625, 37), Color(Color("#d9d9d9"), opacity))
	_atlas.draw_page(canvas, _atlas.first_page(4 if slot >= Saves.AUTO_FIRST or entry.get("locked", false) else 3), position, opacity)
	if found == null: # its turn has not come
		return
	if line.is_empty():
		_atlas.draw_page(canvas, _atlas.first_page(37), thumbnail.position, opacity)
		var empty := UiLocale.text("save.empty", "<<  NO DATA  >>" if edge else "<<   N O  D A T A   >>")
		_label(canvas, position + (Vector2(300, 70) if edge else Vector2(333, 80)), empty, 24, Color("#fff074"), opacity)
		var locked := bool(entry.get("locked", false))
		var note := "Middle-click to %s save data." % ("unlock" if locked else "lock")
		if _language != "en":
			note = "中クリックでセーブデータを%s" % ("ロック解除" if locked else "ロック")
		if slot >= Saves.AUTO_FIRST:
			var key := "MSG_SAVE_INFO_HELP_LOAD" if edge else (
				"MSG_SAVE_HELP_AUTO" if slot < Saves.QUICK_FIRST else "MSG_SAVE_HELP_QUICK")
			note = Notice.text_for("user://game", _language, key).trim_prefix("@c").trim_prefix("@n").replace("@n", "\n")
		elif edge:
			note = ("Left-click to save\nRight-click to load\n" if _language == "en" else "左クリックでセーブ\n右クリックでロード\n") + note
		elif _language == "en":
			note = "*Middle-click\nto %s save data." % ("unlock" if locked else "lock")
		if slot < Saves.AUTO_FIRST:
			var context := "sidebar" if edge else "card"
			note = UiLocale.text("save.help.%s.%s" % [context, "unlock" if locked else "lock"], note)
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
	var title := _title_of(str(line.id), Runner.scene_of(entry.get("snapshot", {})))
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
	var time := format_timestamp(entry)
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
	if _visuals.thumbnail_ready(stage):
		var row: PictureRow = canvas.get_node_or_null("SlotPictures")
		if row == null:
			row = PictureRow.new()
			row.name = "SlotPictures"
			row.use_parent_material = true
			canvas.add_child(row)
			canvas.move_child(row, 0) # below the controls, including the additive hover overlay
		row.next_box().show_picture(_visuals, stage, outer * destination, opacity)
		return
	_visuals.request_thumbnail(stage)
	Visuals.cache().pump_frame(0) # fallback for a card outside the main process pump
	_redraw_later(canvas)


## Hide previews from the previous paint which were not used this time (empty slots, another page, etc.).
static func finish_pictures(canvas: CanvasItem) -> void:
	var row: PictureRow = canvas.get_node_or_null("SlotPictures")
	if row != null:
		row.finish()


## What a slot shows: its card, {} when it cannot be resolved, or null while a worker finds out
## (only saves from before there were cards, once).
func _line_of(canvas: CanvasItem, snapshot: Dictionary) -> Variant:
	if snapshot.is_empty():
		return {}
	var script_language := Runner.language_of(snapshot, _language)
	var card := store.cards.get_card(snapshot, script_language)
	if not card.is_empty():
		return card
	if not store.cards.request(snapshot, script_language):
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
