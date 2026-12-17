extends RefCounted
## PC button.dat groups and their binding to settings in the Godot port.

const ImageSource := preload("res://presentation/image_source.gd")
const Table := preload("res://config/button_table.gd")
const Pages := preload("res://presentation/sprite_pages.gd")
const Assets := preload("res://presentation/game_assets.gd")
const Localized := preload("res://presentation/localized_paths.gd")
const ATLAS_NAMES := ["config", "tabbar", "slider", "keyboardbutton", "systembar", "command",
	"save", "messagewindow", "messageicon", "speedcontrolbar", "newicon", "checkwindow",
	"timegauge", "bgmname", "quickconfigbar"]
const RANGES := [
	[[146, 174], [248, 253]], [[176, 215]], [[217, 246], [255, 259]],
	[[261, 301]], [[303, 326], [530, 533], [545, 546]], [[470, 470]],
	[[472, 482]], [[492, 492]], [[504, 504]],
]
const ASSIGNMENT_SLOTS := [[388, 469], [483, 490], [493, 502], [505, 519]]
const KEYS := {
	146: "save_panel", 148: "quick_config_panel", 166: "textbox_opacity",
	176: "window_mode", 179: "window_size", 191: "tooltips",
	197: "audio_when_unfocused", 198: "confine_mouse_fullscreen", 203: "lock_window",
	233: "confirm_reset", 243: "confirm_exit", 248: "menu_red", 249: "menu_green",
	250: "menu_blue", 252: "menu_opacity", 259: "menu_animation_speed",
	261: "text_speed", 265: "text_gradient", 269: "text_bold", 272: "text_outline",
	275: "text_shadow", 278: "skip_mode", 287: "text_red", 288: "text_green",
	289: "text_blue", 294: "auto_speed", 299: "skip_speed",
	303: "master_volume", 304: "music_volume", 306: "effects_volume",
	308: "character_voice_volume", 312: "system_sound_volume", 314: "system_voice_volume",
	316: "duck_music_for_voice", 317: "duck_effects_for_voice", 319: "voice_speed",
	320: "voice_direction", 321: "keep_voice", 322: "wait_for_voice",
	324: "character_voice_enabled", 326: "speaker_volume", 530: "sound_character",
	470: "numpad_arrows", 472: "mouse_wheel_speed", 478: "mouse_cursor",
	492: "disable_touch_gestures", 504: "disable_controller",
	545: "system_voice_enabled",
}
const SOUND_ACTIONS := {
	305: ["bgm/01回想.ogg", "Music"],
	307: ["se/bird25#.ogg", "Effects"],
	309: ["system/02081.ogg", "CharacterVoice"],
	313: ["system/systemse_select.ogg", "SystemSound"],
	315: ["system/02079.ogg", "SystemVoice"],
}

var rows: Array
var atlases := {}
var keyboard_defaults: Array
var additional := [[], []]
var swatches: Array
var backdrop: Texture2D
var sample_background: Texture2D
var _root := ""
var _language := ""
var _tab_images: Array = [] # per tab, the picture its page is cut from; they are large
var _tabs_loaded := {} # tab -> true


## The pictures load_assets takes, for preparing them beforehand.
static func pictures(root: String, language: String) -> Array:
	var names: Array = []
	for atlas_name: String in ATLAS_NAMES:
		var atlas := Pages.new()
		if not atlas.open(root.path_join("system/" + atlas_name + ".spm")):
			continue
		for entry: String in atlas.image_names():
			if atlas_name == "config" and _tab_pictures(atlas).find(entry.to_lower()) > 0:
				continue # loaded when its tab is first shown
			var source := Localized.image(root, language, entry.to_lower())
			if ImageSource.has(source) and not names.has(source):
				names.append(source)
	return names + ["stand/aqua_0101aw.png", "stand/aqua_0101tj.png", "system/configbase", "visual/bg14a"]


## Loads the page of `tab`. The first tab's stays; of the others only the one asked for last.
func tab_page(tab: int) -> void:
	var atlas: Pages = atlases.config
	for other: int in _tabs_loaded.keys():
		if other != 0 and other != tab:
			atlas.set_texture(_tab_images[other], null)
			_tabs_loaded.erase(other)
	if tab < 0 or tab >= _tab_images.size() or _tabs_loaded.has(tab):
		return
	var source := Localized.image(_root, _language, _tab_images[tab])
	# The first is prepared with the interface; the others are let go of when another is shown.
	atlas.set_texture(_tab_images[tab], Assets.ui_image(source) if tab == 0 else Assets.load_image(source))
	_tabs_loaded[tab] = true


func loaded_tab_pages() -> int:
	return _tabs_loaded.size()


static func _tab_pictures(atlas: Pages) -> Array:
	var names: Array = []
	for tab in RANGES.size():
		var chips := atlas.regions(atlas.first_page(tab))
		names.append("" if chips.is_empty() else str(atlas.image_names()[int(chips[0].image_index)]).to_lower())
	return names


func load_assets(root: String, language: String = "en") -> bool:
	if not _load_tables(root, language):
		return false
	var textures := {}
	for name: String in ATLAS_NAMES:
		if not _load_atlas(root, language, name, textures):
			return false
	tab_page(0)
	_load_portrait(root)
	_load_backdrop(root)
	_load_sample_background(root)
	return true


func _load_tables(root: String, language: String) -> bool:
	var table := Table.new().load_table(Localized.table(root, language, "button.dat"))
	if not table.ok or table.rows.size() < 550:
		return false
	rows = table.rows
	additional = [[], []]
	var strings_dir := root.path_join(Localized.table_dir(root, language))
	var extra := Table.new().load_table(strings_dir.path_join("buttonex.dat"))
	var language_options := Table.new().load_table(root.path_join("config/buttonlanguage.dat"))
	var colors := Table.new().load_table(strings_dir.path_join("fontcolor.dat"))
	if not extra.ok or not language_options.ok or not colors.ok:
		return false
	swatches = colors.rows
	for row: Array in extra.rows:
		var page := int(row[1])
		if page < 0 or page >= additional.size() or int(row[8]) < 0:
			continue
		var key: String = {
			Vector2i(0, 0): "exit_message", Vector2i(1, 1): "jump_events",
			Vector2i(1, 2): "jump_movies", Vector2i(1, 3): "autosave_at_events",
		}.get(Vector2i(page, row[2]), "")
		if not key.is_empty():
			_add_option(page, row.slice(5), key, int(row[3]), int(row[4]))
	for row: Array in language_options.rows:
		var code := "en" if int(row[3]) == 2 else "jp"
		_add_option(0, row.slice(4), "ui_language", code, "en")
	var keyboard := Table.new().load_table(root.path_join("config/keycommand.dat"))
	if not keyboard.ok or keyboard.rows.size() != 1 or keyboard.rows[0].size() != 82:
		return false
	keyboard_defaults = keyboard.rows[0]
	atlases.clear()
	_root = root
	_language = language
	_tabs_loaded.clear()
	return true


func _load_atlas(root: String, language: String, name: String, textures: Dictionary) -> bool:
	var atlas := Pages.new()
	if not atlas.open(root.path_join("system/" + name + ".spm")):
		return false
	if name == "config":
		_tab_images = _tab_pictures(atlas)
	for entry: String in atlas.image_names():
		var filename := entry.to_lower()
		if name == "config" and _tab_images.has(filename):
			continue # see tab_page
		if not textures.has(filename):
			var source := Localized.image(root, language, filename)
			textures[filename] = Assets.ui_image(source) if ImageSource.has(source) else null
		atlas.set_texture(filename, textures[filename])
	atlases[name] = atlas
	return true


func _load_portrait(root: String) -> void:
	var portrait := Pages.new()
	if portrait.open(root.path_join("stand/aqua_0101aw.spm")):
		for entry: String in ["aqua_0101aw.png", "aqua_0101tj.png"]:
			portrait.set_texture(entry, Assets.ui_image("stand/" + entry))
		atlases["sample_portrait"] = portrait


func _load_backdrop(_root: String) -> void:
	backdrop = Assets.ui_image("system/configbase")


func _load_sample_background(_root: String) -> void:
	sample_background = Assets.ui_image("visual/bg14a")


func _add_option(page: int, row: Array, key: String, option: Variant, initial: Variant) -> void:
	var index := rows.size()
	rows.append(row)
	additional[page].append({
		"row": index, "kind": "option", "atlas": "config", "key": key, "initial": initial, "option": option,
	})


func controls(tab: int) -> Array[Dictionary]:
	var output: Array[Dictionary] = []
	var group_start := -1
	var previous_y := -99999
	for span: Array in RANGES[tab]:
		for index in range(span[0], span[1] + 1):
			if index == 286: # The color selector uses the names in fontcolor.dat.
				continue
			var row: Array = rows[index]
			if int(row[0]) == -99999:
				group_start = -1
				continue
			var kind := _kind(index, row)
			if kind.is_empty():
				group_start = -1
				continue
			var key_row := index
			if kind == "option":
				if index in range(176, 179):
					key_row = 176
				elif index in range(179, 185):
					key_row = 179
				elif index in range(478, 483):
					key_row = 478
				else:
					if group_start == -1 or previous_y != int(row[1]):
						group_start = index
					key_row = group_start
				previous_y = int(row[1])
			else:
				group_start = -1
			var key := str(KEYS.get(key_row, "option_%d" % key_row))
			var fallback: Variant = key_row
			if kind == "slider":
				fallback = 100 if index == 326 else 50
			elif kind == "check":
				fallback = false
			var atlas := "config"
			if kind == "slider":
				atlas = "slider"
			output.append({"row": index, "kind": kind, "atlas": atlas, "key": key, "initial": fallback})
	if tab < additional.size():
		output.append_array(additional[tab])
	return output


static func _kind(index: int, row: Array) -> String:
	if int(row[2]) > 0 and int(row[0]) > 0 and int(row[3]) >= 0:
		return "slider"
	if int(row[3]) < 0 and int(row[5]) < 0:
		return ""
	if SOUND_ACTIONS.has(index) or index in [263, 264, 290, 323]:
		return "action"
	if int(row[3]) == 103 and int(row[4]) == 104:
		return "check"
	if int(row[4]) >= 0:
		return "option"
	return "action"
