extends RefCounted
## The installer's texts. English is the msgid itself; Japanese comes from installation/i18n/installer.po,
## read by hand (no editor import) so a script run and a fresh clone see the same texts. A text with no
## Japanese falls back to its English, and the layout test fails on any such text it knows about.

const UiLocale := preload("res://presentation/ui_locale.gd")
const FILE := "res://installation/i18n/installer.po"
const LEGAL := "res://installation/legal.json"

static var _table := {}

var language := "en"


func _init(code := "en") -> void:
	language = code
	if _table.is_empty():
		_table = parse(FileAccess.get_file_as_string(FILE))


## "jp" shows the Japanese text; anything else the msgid.
func t(msgid: String) -> String:
	var original: String = _table.get(msgid, msgid) if language == "jp" else msgid
	return UiLocale.template("installer." + msgid, original)


## {title, caption}: the text in the current language and the same in the other, for headings.
func pair(msgid: String) -> Array:
	var jp: String = _table.get(msgid, msgid)
	return [t(msgid), msgid] if language == "jp" else [t(msgid), jp]


## The Japanese layout has a small secondary caption. Keep it independently
## addressable instead of drawing the same translation twice.
func heading_forms(msgid: String) -> Array[String]:
	if language == "jp":
		return [UiLocale.text("installer.caption." + msgid, msgid), t(msgid)]
	return [t(msgid), str(_table.get(msgid, msgid))]


func legal() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(LEGAL))
	return data if data is Dictionary else {}


func legal_lines() -> Array:
	return legal().get(language, [])


static func all_ids() -> Array:
	if _table.is_empty():
		_table = parse(FileAccess.get_file_as_string(FILE))
	return _table.keys()


static func table() -> Dictionary:
	all_ids()
	return _table


## msgid → msgstr for a .po text: quoted continuation lines, \n \t \" \\ escapes, # comments, no plurals.
static func parse(source: String) -> Dictionary:
	var result := {}
	var id := ""
	var value := ""
	var into := 0 # 1 = msgid, 2 = msgstr
	for raw in source.split("\n"):
		var line := raw.strip_edges()
		if line.begins_with("#") or line.is_empty():
			if line.is_empty() and into == 2:
				_store(result, id, value)
				into = 0
			continue
		if line.begins_with("msgid "):
			if into == 2:
				_store(result, id, value)
			id = _unquote(line.trim_prefix("msgid "))
			value = ""
			into = 1
		elif line.begins_with("msgstr "):
			value = _unquote(line.trim_prefix("msgstr "))
			into = 2
		elif line.begins_with("\""):
			if into == 1:
				id += _unquote(line)
			elif into == 2:
				value += _unquote(line)
	if into == 2:
		_store(result, id, value)
	return result


static func _store(table: Dictionary, id: String, value: String) -> void:
	if not id.is_empty() and not value.is_empty():
		table[id] = value


static func _unquote(quoted: String) -> String:
	var body := quoted.strip_edges().trim_prefix("\"").trim_suffix("\"")
	return body.replace("\\n", "\n").replace("\\t", "\t").replace("\\\"", "\"").replace("\\\\", "\\")
