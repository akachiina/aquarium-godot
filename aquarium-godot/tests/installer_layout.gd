extends SceneTree
## The installer's texts, fonts, folder check and INSTALL MENU behaviour (no window needed).
## godot --headless --path aquarium-godot --script res://tests/installer_layout.gd

const Strings := preload("res://installation/ui/port_strings.gd")
const Art := preload("res://installation/ui/installer_art.gd")
const FolderCheck := preload("res://installation/folder_check.gd")
const Installer := preload("res://installation/game_installer.gd")
const ScreenScene := preload("res://installation/install_screen.tscn")
const Screen := preload("res://installation/install_screen.gd")
const Theme_ := preload("res://installation/ui/port_theme.gd")
const ConfigText := preload("res://installation/ui/config_text.gd")

var _failed := false
var _finished := false


func _initialize() -> void:
	create_timer(30.0).timeout.connect(func() -> void:
		if not _finished:
			printerr("installer_layout: checks did not finish")
			quit(1))
	_texts()
	_fonts()
	_folder()
	await _screen()
	Theme_.release()
	_finished = true
	print("installer_layout: ", "FAILED" if _failed else "ok")
	quit(1 if _failed else 0)


func _texts() -> void:
	var parsed := Strings.parse("msgid \"a\\nb\"\nmsgstr \"x\"\n\nmsgid \"\"\n\"long \"\n\"id\"\nmsgstr \"\"\n\"two \"\n\"parts\"\n\n# c\nmsgid \"empty\"\nmsgstr \"\"\n")
	_check(parsed.get("a\nb") == "x", "po escapes")
	_check(parsed.get("long id") == "two parts", "po continuation lines")
	_check(not parsed.has("empty"), "an untranslated text is not stored")
	for id: String in Strings.all_ids():
		_check(not Strings.table()[id].is_empty(), "Japanese text for " + id)
		_check(not id.contains("…"), "English uses three dots, not the centred ellipsis: " + id)
	# every text the screen asks for is in the table, including both sides of a conditional id
	var source := FileAccess.get_file_as_string("res://installation/install_screen.gd")
	var used := RegEx.create_from_string(r'(?:_strings|words)\.t\(("[^"]+"(?:\s+if\s+[^"]+\s+else\s+"[^"]+")?)\)')
	var quoted := RegEx.create_from_string(r'"([^"]+)"')
	var count := 0
	for found in used.search_all(source):
		for part in quoted.search_all(found.get_string(1)):
			count += 1
			_check(Strings.table().has(part.get_string(1)), "text used by the screen is translated: " + part.get_string(1))
	_check(count > 30, "the screen's texts were found (%d)" % count)
	for code in ["en", "jp"]:
		_check(Strings.new(code).legal_lines().size() == 3, "three legal lines in " + code)
	_check(Strings.new("jp").t("INSTALL") != "INSTALL", "Japanese differs from English")
	_check(Strings.new("en").t("INSTALL") == "INSTALL", "English is the msgid")
	for code in ["en", "jp"]:
		for caption in ["INSTALL MENU", "EXIT", "YES", "NO"]:
			_check(Strings.new(code).t(caption) == caption, "stock caption in " + code + ": " + caption)
	# the welcome option must not hint at what it shows (Style Guide: no names, no routes)
	var option: String = Strings.new("en").t("Show a welcome scene while installing") + Strings.table()["Show a welcome scene while installing"]
	for word in ["Aqua", "Marine", "Fubuki", "route", "random", "あくあ", "マリン", "フブキ", "ルート"]:
		_check(not option.contains(word), "the welcome option names nothing: " + word)


## Every character that can appear on the installer must be in the shipped fonts (the subsets are small).
func _fonts() -> void:
	var texts: Array[String] = []
	for id: String in Strings.all_ids():
		texts.append(id)
		texts.append(Strings.table()[id])
	for code in ["en", "jp"]:
		texts.append_array(Strings.new(code).legal_lines())
	texts.append(Strings.new().legal().link_text)
	texts.append("0123456789.,:;!?()[]/~%·…-—'\"© GB INSTALL MENU EXIT YES NO")
	var fonts := [Art.font("GenJyuuGothic-P-Bold.ttf"), Art.font("GenJyuuGothic-P-Heavy.ttf")]
	var missing := {}
	for text in texts:
		for character in text:
			if character == "\n" or character == "\t":
				continue
			for font: FontFile in fonts:
				if not font.has_char(character.unicode_at(0)):
					missing[character] = true
	_check(missing.is_empty(), "fonts cover every installer character; missing: " + "".join(missing.keys()))
	var fredoka := Art.font("Fredoka.ttf")
	for character in "INSTALL MENU Game Folder Language Install 0123456789%":
		_check(fredoka.has_char(character.unicode_at(0)), "Fredoka has " + character)
	# the text font is the one the game installs (its half-width Latin is the original's look): no squeezing
	_check(Theme_.width_of("label", "en") == 1.0 and Theme_.width_of("label", "jp") == 1.0, "text is not condensed")


func _folder() -> void:
	var base := OS.get_environment("TMPDIR") if not OS.get_environment("TMPDIR").is_empty() else "/tmp"
	var root := base.path_join("aq_folder_check_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(root)
	_check(FolderCheck.check("", 1 << 40).state == "none", "no folder")
	_check(FolderCheck.check(root, 1 << 40).state == "no_exe", "empty folder has no exe")
	FileAccess.open(root.path_join("Aquarium.exe"), FileAccess.WRITE).close()
	var first: Dictionary = FolderCheck.check(root, 1 << 40)
	_check(first.state == "missing_pac" and first.get("file") == "Bgm.pac", "without a manual, the first missing archive is named")
	for pack: String in Installer.PACKS:
		var file := FileAccess.open(root.path_join(pack + ".pac"), FileAccess.WRITE)
		if pack != "Voice":
			file.store_string("x")
		file.close()
	_check(FolderCheck.check(root, 1 << 40).get("file") == "Voice.pac", "an empty archive counts as missing")
	var voice := FileAccess.open(root.path_join("Voice.pac"), FileAccess.WRITE)
	voice.store_string("x")
	voice.close()
	var expected_need := 50 * 1024 * 1024 + 14 # one byte per PAC, plus the fixed reserve
	var ok: Dictionary = FolderCheck.check(root, 1 << 40)
	_check(ok.state == "ok" and ok.get("count") == 14 and ok.get("need") == expected_need, "the source without a manual is valid and reports the required space")
	var tight: Dictionary = FolderCheck.check(root, expected_need - 1)
	_check(tight.state == "no_space" and tight.get("need") == expected_need and tight.get("have") == expected_need - 1, "not enough space reports both numbers")
	var manual := root.path_join("Manual")
	DirAccess.make_dir_recursive_absolute(manual)
	var notice := FileAccess.open(manual.path_join("readme.txt"), FileAccess.WRITE)
	notice.store_string("Optional game documentation")
	notice.close()
	_check(FolderCheck.check(root, 1 << 40) == ok, "adding a manual changes neither validity nor required space")
	_check(FolderCheck.gigabytes(1073741824) == "1.0 GB", "size text")
	for pack: String in Installer.PACKS:
		DirAccess.remove_absolute(root.path_join(pack + ".pac"))
	DirAccess.remove_absolute(manual.path_join("readme.txt"))
	DirAccess.remove_absolute(manual)
	DirAccess.remove_absolute(root.path_join("Aquarium.exe"))
	DirAccess.remove_absolute(root)


func _screen() -> void:
	var port := SubViewport.new()
	port.size = Vector2i(1920, 1080)
	root.add_child(port)
	var screen: Control = ScreenScene.instantiate()
	screen.animate = false
	screen.setup("user://game_layout_test", "", "en")
	var changes: Array[String] = []
	screen.language_changed.connect(func(code: String) -> void: changes.append(code))
	port.add_child(screen)
	await _frames(4)
	var path: Control = screen.get("_path")
	_check(path.text == "No folder chosen yet.", "fresh English placeholder fits after layout")
	var long_path := "/original".repeat(30) + "/Aquarium"
	screen.preview(long_path, {"state": "no_exe"})
	_check(path.text.begins_with("...") and path.text.ends_with("/Aquarium"), "long paths keep the folder name")
	var audio: Node = screen.get("_audio")
	var choose: BaseButton = screen.get_node_or_null("%Choose")
	_check(choose != null and choose == screen.get("_change"), "%Choose is the folder button")
	_check(screen.get_node_or_null("%FolderPicker") != null, "%FolderPicker is found by its unique name")
	_check(not screen.get("_narrow"), "a 16:9 window is the wide arrangement")

	screen.preview("", {"state": "none"})
	var install: BaseButton = screen.get("_install")
	var status: Control = screen.get("_status")
	_check(status.text == "Choose the folder with Aquarium.exe and the PAC files.", "English folder hint only names the required files")
	_check(status.rivals.jp == "Aquarium.exe と PAC ファイルのあるフォルダを選んでください。", "Japanese folder hint only names the required files")
	_check(install.disabled, "Install is off without a folder")
	_check(choose.text == "Choose folder...", "the folder button asks to choose")
	screen.preview("/x", {"state": "no_exe"})
	_check(install.disabled, "Install is off for a wrong folder")
	_check(screen.get("_status").style == "error", "a wrong folder is an error")
	screen.preview("/x", {"state": "ok", "count": 14, "need": 3 << 30, "have": 4 << 30})
	_check(not install.disabled, "Install is on for a good folder")
	_check(choose.text == "Change folder...", "the folder button offers a change")
	_check(screen.get("_status").text.begins_with("Found it!"), "good folder text")
	_check(screen.get("_need_value").text == "3.0 GB" and screen.get("_free_value").text == "4.0 GB", "space rows")

	# language: the title stays English; headings follow, with the English caption in Japanese
	var title: ConfigText = screen.get("_title")
	var pills: Array = screen.get("_pills")
	pills[0].pressed.emit()
	_check(changes == ["jp"] and screen.language == "jp", "choosing Japanese is announced once")
	_check(title.text == "INSTALL MENU", "the title stays INSTALL MENU in Japanese")
	_check(screen.get("_folder_heading").get("_title").text == "ゲームフォルダ" and screen.get("_folder_heading").get("_caption").text == "Game Folder", "a Japanese heading carries its English caption")
	_check(pills[0].get_meta("chosen") and not pills[1].get_meta("chosen"), "the chosen pill is marked")
	_check(install.text == "インストール" and install.language == "jp", "buttons follow the language")
	pills[0].pressed.emit()
	_check(changes == ["jp"], "choosing the same language again announces nothing")
	pills[1].pressed.emit()
	_check(changes == ["jp", "en"] and not screen.get("_folder_heading").get("_caption").visible, "and back, without caption")
	_check(audio.played.select == 3, "each press plays the selection sound (%d)" % audio.played.select)

	# keyboard and controller: the first direction lands on the main action; Tab goes in reading order
	_check(port.gui_get_focus_owner() == null, "nothing is focused at first")
	await _press(port, "ui_down")
	_check(port.gui_get_focus_owner() == install, "the first direction key focuses Install")
	_check(audio.played.cursor >= 1, "focus plays the cursor sound")
	await _press(port, "ui_focus_next")
	_check(port.gui_get_focus_owner() == screen.get("_exit"), "Tab after Install goes to EXIT")
	await _press(port, "ui_focus_next")
	_check(port.gui_get_focus_owner() == pills[0], "and round to the first language")
	await _press(port, "ui_right")
	_check(port.gui_get_focus_owner() == pills[1], "right goes to the next language")

	# Esc asks before leaving; Esc again answers NO and gives focus back
	var window: Control = screen.get("_window")
	await _press(port, "ui_cancel")
	_check(window.visible and audio.played.cancel == 1, "Esc opens the exit question with the cancel sound")
	await _frames(20)
	_check(port.gui_get_focus_owner() != null and str(port.gui_get_focus_owner().name) == "stay", "the question starts on NO")
	install.pressed.emit()
	_check(not screen.get("_job").running(), "nothing under the question can be pressed")
	await _press(port, "ui_cancel")
	await _frames(20)
	_check(not window.visible, "Esc answers NO")
	_check(port.gui_get_focus_owner() == pills[1], "focus returns to where it was")

	# another shape reorganises the same nodes
	var nodes := screen.find_children("*", "", true, false)
	port.size = Vector2i(1200, 2533)
	await _frames(4)
	_check(screen.get("_narrow"), "a tall window is the single column")
	_check(screen.find_children("*", "", true, false) == nodes, "nothing is rebuilt")
	_check(port.gui_get_focus_owner() == pills[1], "focus survives the arrangement change")
	_check(screen.get("_status").text.begins_with("Found it!"), "state survives the arrangement change")
	var sheet: Rect2 = screen.get("_sheet").rect()
	var footer: Control = screen.get("_footer")
	_check(footer.position.y >= sheet.end.y and footer.get_rect().end.y <= port.size.y, "the legal lines fit under the sheet")
	port.size = Vector2i(1920, 1080)
	await _frames(4)
	_check(not screen.get("_narrow"), "and back to wide")
	_check(Screen.design_base(0.5) == Vector2i(1200, 1200) and Screen.design_base(1.78) == Vector2i(1920, 1080), "design base by aspect")
	await _language_stays_put(port, screen)
	screen.free()
	var fresh: Control = ScreenScene.instantiate()
	fresh.animate = false
	fresh.setup("user://game_layout_test", "", "jp")
	port.add_child(fresh)
	await _frames(4)
	_check(fresh.get("_path").text == Strings.new("jp").t("No folder chosen yet."), "fresh Japanese placeholder fits after layout")
	fresh.free()
	var blocked: Control = ScreenScene.instantiate()
	blocked.animate = false
	var no_vlc := "VLC could not be loaded. Use a build that includes VLC."
	blocked.setup("user://game_layout_test", "", "jp", no_vlc)
	port.add_child(blocked)
	blocked.preview("/x", {"state": "ok", "count": 14})
	await _frames(2)
	var blocked_status: Control = blocked.get("_status")
	var blocked_button: BaseButton = blocked.get("_install")
	_check(blocked_status.text == "VLC が使えません。VLC つきの AQUARIUM Godot で起動してください。", "missing VLC is translated")
	_check(blocked_button.disabled, "a valid folder cannot fix missing VLC")
	blocked.call("_set_language", "en")
	_check(blocked_status.text == no_vlc, "the blocker follows the language")
	blocked.call("_start")
	_check(not blocked.get("_job").running(), "the installer cannot start while VLC is missing")
	port.free()
	await _frames(3) # the audio server lets go of the last sounds' playbacks


## As in CONFIG, changing the language changes texts only: no element moves or changes size.
func _language_stays_put(port: SubViewport, screen: Control) -> void:
	for shape: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(900, 1200)]:
		port.size = shape
		for state: Array in [["", {"state": "none"}], ["/x", {"state": "no_exe"}],
				["/x", {"state": "ok", "count": 14, "need": 3 << 30, "have": 4 << 30}]]:
			screen.preview(state[0], state[1])
			screen.call("_set_language", "en")
			await _frames(4)
			var before := _boxes(screen)
			screen.call("_set_language", "jp")
			await _frames(4)
			var after := _boxes(screen)
			var moved: Array[String] = []
			for key: String in before:
				if key.ends_with("#"):
					continue
				if after.has(key) and before[key] != after[key]:
					moved.append("%s [%s] %s -> %s" % [key.get_file(), before[key + "#"], before[key], after[key]])
			_check(moved.is_empty(), "%s %s: language change moved %s" % [shape, state[1].state, str(moved)])


func _boxes(node: Node, boxes := {}) -> Dictionary:
	for child in node.get_children():
		if child is Control and child.visible and not (child is ConfigText and child.text.is_empty()):
			boxes[str(child.get_path())] = [child.global_position, child.size.y]
			boxes[str(child.get_path()) + "#"] = child.get_class() + " " + str(child.get("text"))
		_boxes(child, boxes)
	return boxes


func _press(port: SubViewport, action: String) -> void:
	var key := InputEventAction.new()
	key.action = action
	key.pressed = true
	port.push_input(key)
	var release := InputEventAction.new()
	release.action = action
	port.push_input(release)
	await _frames(2)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failed = true
		print("FAIL ", what)
