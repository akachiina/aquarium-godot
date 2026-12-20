extends Control
## INSTALL MENU: a page in the grammar of the original CONFIG. Built once; a window of another shape only
## changes container properties (rows become columns), never rebuilds nodes, so focus and state survive.
##
##   [brand: logo, welcome] [Game Folder: field, status, Choose]
##   [Language: 日本語 English] [Install: space, welcome scene option, INSTALL | progress, Cancel]
##   legal line ............................................................... EXIT
##
## The install runs in an InstallJob (its own thread); this screen polls it, can stop it, shows errors in
## the confirmation window, and hands a welcome scene over to the prologue when one is asked for.

signal installed
signal language_changed(code: String)

const Job := preload("res://installation/install_job.gd")
const Installer := preload("res://installation/game_installer.gd")
const Theme_ := preload("res://installation/ui/port_theme.gd")
const Art := preload("res://installation/ui/installer_art.gd")
const Backdrop := preload("res://installation/ui/wave_backdrop.gd")
const Sheet := preload("res://installation/ui/sheet.gd")
const Heading := preload("res://installation/ui/section_heading.gd")
const ConfigText := preload("res://installation/ui/config_text.gd")
const Widgets := preload("res://installation/ui/widgets.gd")
const PillButton := preload("res://installation/ui/pill_button.gd")
const ProgressLine := preload("res://installation/ui/progress_line.gd")
const CheckWindow := preload("res://installation/ui/check_window.gd")
const InstallerAudio := preload("res://installation/ui/installer_audio.gd")
const Strings := preload("res://installation/ui/port_strings.gd")
const FolderCheck := preload("res://installation/folder_check.gd")
const InputEvents := preload("res://presentation/input_events.gd")
const BarMotion := preload("res://presentation/bar_motion.gd")
const PcTabGroup := preload("res://presentation/pc_tab_group.gd")

const NARROW_BELOW := 1.25 ## width / height under which the blocks stack in one column
const WIDE_SHEET := 2112.0 ## the sheet stops growing here (16:9 + 10 %); the waves fill the sides
const MENU_SPEED := 50.0 ## the original's default menu animation speed
const LEAVE := 0.6 ## seconds of darkening before the game takes over

## False in tests and galleries: no entrance motion.
var animate := true
var language := "en"
## How the screen ends the program (tests replace it to watch a close without ending the test).
var quit_program := Callable()
## Whether the welcome scene option starts ticked (main: only on a first install).
var welcome_default := true
## Whether a welcome scene can be shown at all; off until the prologue exists (main turns it on).
var welcome_available := false

var _strings: Strings
var _english := Strings.new("en")
var _japanese := Strings.new("jp")
var _target := ""
var _notice := ""
var _startup_block := ""
var _notice_is_error := false
var _repair_title := false
var _folder := ""
var _result := {"state": "none"}
var _job := Job.new()
static var _unfinished: Array = []
var _mode := "menu" # menu, installing, stopping, leaving
var _quit_after_stop := false
var _narrow := false
var _ready_done := false
var _saved_window := {}
var _last_stage := ""
var _audio: InstallerAudio
var _picker: FileDialog

var _backdrop: Control
var _sheet: Sheet
var _title: ConfigText
var _body: MarginContainer
var _rows: Array[BoxContainer] = []
var _gap: Control
var _logo: TextureRect
var _welcome: ConfigText
var _folder_heading: Heading
var _language_heading: Heading
var _install_heading: Heading
var _field: Control
var _path: ConfigText
var _status: ConfigText
var _change: PillButton
var _pills: Array[PillButton] = []
var _setup_box: VBoxContainer
var _progress_box: VBoxContainer
var _need_label: ConfigText
var _need_value: ConfigText
var _free_label: ConfigText
var _free_value: ConfigText
var _welcome_option: Control
var _install: PillButton
var _stage: ConfigText
var _bar: ProgressLine
var _percent: ConfigText
var _cancel: PillButton
var _footer: HBoxContainer
var _legal: ConfigText
var _link: ConfigText
var _exit: PillButton
var _window: CheckWindow
var _curtain: ColorRect


func setup(target: String, message: String, code := "en", blocker := "", repair_title := false) -> void:
	_target = target
	_startup_block = blocker
	_notice = message
	_notice_is_error = not message.is_empty()
	_repair_title = repair_title
	language = code


func _ready() -> void:
	_strings = Strings.new(language)
	_audio = InstallerAudio.new()
	add_child(_audio)
	_picker = %FolderPicker
	_picker.dir_selected.connect(_choose_folder)
	_build()
	if _startup_block.is_empty() and _notice.is_empty() and Installer.was_interrupted(_target):
		_notice = _strings.t("A previous installation was interrupted. Install again to finish it: what was already unpacked is kept.")
		_notice_is_error = false
	_fit_window()
	if get_window() != null and get_viewport() == get_window():
		get_window().size_changed.connect(_fit_window)
	resized.connect(_arrange)
	_arrange()
	if _folder.is_empty():
		var suggestion := FolderCheck.suggest()
		if not suggestion.is_empty():
			_set_folder(suggestion)
	_apply()
	_settle_pointer()
	_ready_done = true
	if animate:
		_enter()


# ---------------------------------------------------------------- window

## The project stretches 1920x1080 with "keep"; the installer wants the whole window, so while it is shown
## the design box grows to the window's shape ("expand"), and a narrow or tall window gets a smaller base so
## that text stays readable. Restored when the screen leaves. A SubViewport (tests) is left alone.
func _fit_window() -> void:
	var window := get_window()
	# Mobile keeps the display mode selected by Settings, including its letterboxing.
	if OS.has_feature("mobile") or window == null or get_viewport() != window or window.size.y <= 0:
		return
	if _saved_window.is_empty():
		_saved_window = {"aspect": window.content_scale_aspect, "size": window.content_scale_size}
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = design_base(float(window.size.x) / window.size.y)


## The base size the design box grows from, for a window of this width / height.
static func design_base(aspect: float) -> Vector2i:
	return Vector2i(1200, 1200) if aspect < NARROW_BELOW else Vector2i(1920, 1080)


# ---------------------------------------------------------------- building (once)

func _build() -> void:
	_backdrop = Backdrop.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_backdrop)
	_sheet = Sheet.new()
	_sheet.max_width = WIDE_SHEET
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_sheet)
	_title = ConfigText.new()
	_title.style = "title"
	add_child(_title)

	_body = MarginContainer.new()
	add_child(_body)
	var scroll := ScrollContainer.new() # only a very short window needs it
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_style_scrollbar(scroll.get_v_scroll_bar())
	_body.add_child(scroll)
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override(&"separation", 0)
	scroll.add_child(stack)
	var top := BoxContainer.new()
	var bottom := BoxContainer.new()
	_rows = [top, bottom]
	_gap = Control.new()
	_gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(top)
	stack.add_child(_gap)
	stack.add_child(bottom)
	top.add_child(_brand_block())
	top.add_child(_folder_block())
	bottom.add_child(_language_block())
	bottom.add_child(_install_block())
	for row: BoxContainer in _rows:
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for block: Control in row.get_children():
			block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			block.size_flags_stretch_ratio = 1.0

	_footer = HBoxContainer.new()
	_footer.add_theme_constant_override(&"separation", 22)
	add_child(_footer)
	_legal = ConfigText.new()
	_legal.style = "legal"
	_legal.wrap = true
	_legal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_legal.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_footer.add_child(_legal)
	_link = ConfigText.new()
	_link.style = "legal"
	_link.mouse_filter = Control.MOUSE_FILTER_STOP
	_link.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_link.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_link.gui_input.connect(_link_input)
	_link.mouse_entered.connect(func() -> void: _link.color_override = Theme_.STATUS)
	_link.mouse_exited.connect(func() -> void: _link.color_override = Color(0, 0, 0, 0))
	_footer.add_child(_link)
	_exit = Widgets.system("EXIT")
	_exit.name = "Exit"
	_exit.size_flags_vertical = Control.SIZE_SHRINK_END
	_wire(_exit, _ask_exit)
	add_child(_exit)

	_window = CheckWindow.new()
	_window.audio = _audio
	_window.answered.connect(_answered)
	add_child(_window)
	_curtain = ColorRect.new()
	_curtain.color = Color.BLACK
	_curtain.modulate.a = 0.0
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_curtain)
	move_child(_picker, -1)
	_change.owner = self # %Choose: tests and tooling find it by that name
	_change.unique_name_in_owner = true


## Only a very short window scrolls; its bar takes the slider colours (pale pink track, pink grabber).
static func _style_scrollbar(bar: ScrollBar) -> void:
	var track := StyleBoxFlat.new()
	track.bg_color = Theme_.HAIRLINE
	track.set_corner_radius_all(4)
	track.content_margin_left = 4
	track.content_margin_right = 4
	var grabber := StyleBoxFlat.new()
	grabber.bg_color = Theme_.PINK
	grabber.set_corner_radius_all(4)
	bar.add_theme_stylebox_override(&"scroll", track)
	for state: StringName in [&"grabber", &"grabber_highlight", &"grabber_pressed"]:
		bar.add_theme_stylebox_override(state, grabber)


func _brand_block() -> Control:
	var block := VBoxContainer.new()
	block.add_theme_constant_override(&"separation", 28)
	_logo = TextureRect.new()
	_logo.texture = Art.texture("logo")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.custom_minimum_size = Vector2(0, 250)
	block.add_child(_logo)
	_welcome = ConfigText.new()
	_welcome.style = "lead"
	_welcome.wrap = true
	_welcome.line_spacing = 10.0
	block.add_child(_welcome)
	return block


func _folder_block() -> Control:
	var block := VBoxContainer.new()
	block.add_theme_constant_override(&"separation", 22)
	_folder_heading = Heading.new()
	block.add_child(_folder_heading)
	_field = NinePatchRect.new()
	_field.texture = Art.texture("field")
	for side: int in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_field.set_patch_margin(side, 16)
	_field.custom_minimum_size = Vector2(0, 80)
	_field.resized.connect(_fit_path)
	block.add_child(_field)
	_path = ConfigText.new()
	_path.style = "path"
	_path.position = Vector2(26, 0)
	_field.add_child(_path)
	_status = ConfigText.new()
	_status.style = "muted"
	_status.wrap = true
	block.add_child(_status)
	_change = Widgets.small("")
	_change.name = "Choose"
	_wire(_change, _open_picker)
	block.add_child(_change)
	return block


func _language_block() -> Control:
	var block := VBoxContainer.new()
	block.add_theme_constant_override(&"separation", 26)
	_language_heading = Heading.new()
	block.add_child(_language_heading)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 0) # lang.png's cells already space the pills as CONFIG does
	for code: String in ["jp", "en"]:
		var pill := Widgets.language(code)
		_wire(pill, _set_language.bind(code))
		row.add_child(pill)
		_pills.append(pill)
	block.add_child(row)
	return block


func _install_block() -> Control:
	var block := VBoxContainer.new()
	block.add_theme_constant_override(&"separation", 22)
	_install_heading = Heading.new()
	block.add_child(_install_heading)

	_setup_box = VBoxContainer.new()
	_setup_box.add_theme_constant_override(&"separation", 14)
	block.add_child(_setup_box)
	var need := _row_of()
	_need_label = need[0]
	_need_value = need[1]
	_setup_box.add_child(need[2])
	var free := _row_of()
	_free_label = free[0]
	_free_value = free[1]
	_setup_box.add_child(free[2])
	_welcome_option = Widgets.check("")
	_welcome_option.name = "WelcomeScene"
	_welcome_option.focus_entered.connect(_focus_sound)
	_welcome_option.pressed.connect(_audio.select)
	_setup_box.add_child(_welcome_option)

	_progress_box = VBoxContainer.new()
	_progress_box.add_theme_constant_override(&"separation", 16)
	_progress_box.visible = false
	block.add_child(_progress_box)
	_stage = ConfigText.new()
	_stage.style = "status"
	_stage.wrap = true
	_progress_box.add_child(_stage)
	var bar_row := HBoxContainer.new()
	bar_row.add_theme_constant_override(&"separation", 22)
	_bar = ProgressLine.new()
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar_row.add_child(_bar)
	_percent = ConfigText.new()
	_percent.style = "percent"
	_percent.custom_minimum_size = Vector2(96, 0)
	_percent.align = HORIZONTAL_ALIGNMENT_RIGHT
	bar_row.add_child(_percent)
	_progress_box.add_child(bar_row)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override(&"separation", 24)
	_cancel = Widgets.small("")
	_cancel.name = "Cancel"
	_cancel.visible = false
	_wire(_cancel, _ask_stop)
	actions.add_child(_cancel)
	_install = Widgets.big("")
	_install.name = "Install"
	_wire(_install, _start)
	actions.add_child(_install)
	block.add_child(actions)
	return block


## [label, value, row]: a CONFIG row, label on the left, value on the right.
func _row_of() -> Array:
	var row := HBoxContainer.new()
	var label := ConfigText.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var value := ConfigText.new()
	value.style = "value"
	value.align = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(label)
	row.add_child(value)
	return [label, value, row]


## One button's sounds and action: the cursor sound when it gains focus (pointer or keys), the selection
## sound when pressed.
func _wire(button: BaseButton, action: Callable) -> void:
	button.focus_entered.connect(_focus_sound)
	button.pressed.connect(func() -> void:
		if _window.visible:
			return
		_audio.select()
		action.call())


func _focus_sound() -> void:
	if _ready_done and not _window.visible:
		_audio.cursor()


# ---------------------------------------------------------------- arrangement (no rebuilding)

func _arrange() -> void:
	if size.y <= 0.0:
		return
	_narrow = size.x < size.y * NARROW_BELOW
	for row: BoxContainer in _rows:
		row.vertical = _narrow
		row.add_theme_constant_override(&"separation", 40 if _narrow else 88)
	_gap.custom_minimum_size = Vector2(0, 40)
	# side by side, the two rows sit at the top and bottom of the sheet; stacked, they follow each other
	_gap.size_flags_vertical = Control.SIZE_FILL if _narrow else Control.SIZE_EXPAND_FILL
	_logo.custom_minimum_size = Vector2(0, 160 if _narrow else 250)
	# the footer: the legal line under the sheet, wrapped when the window is narrow; EXIT in the corner
	var exit_size := _exit.get_combined_minimum_size()
	var footer_width := size.x - 46.0 - 24.0 - exit_size.x - 30.0
	var link_size := _link.get_combined_minimum_size()
	var legal_width := maxf(200.0, footer_width - link_size.x - 22.0)
	var footer_height := maxf(link_size.y, _legal.height_for(legal_width))
	var strip := maxf(62.0, footer_height + 24.0)
	_sheet.bottom = strip
	_footer.size = Vector2(footer_width, footer_height)
	_footer.position = Vector2(46.0, size.y - strip + (strip - footer_height) / 2.0)
	_exit.position = Vector2(size.x - 24.0 - exit_size.x, size.y - exit_size.y)
	var sheet := _sheet.rect()
	_title.position = Vector2(sheet.position.x + 22.0, 18.0)
	var inset := Vector2(48.0, 36.0) if _narrow else Vector2(72.0, 40.0)
	_body.position = sheet.position + inset
	_body.size = sheet.size - inset * 2.0
	_sheet.queue_redraw()
	_link_focus()


## Tab / Shift+Tab follow reading order; arrows use the layout (pills are at their own size, so Godot's
## nearest-neighbour search is reliable), with the sheet's bottom row leading to EXIT.
func _link_focus() -> void:
	var order: Array[Control] = []
	order.append_array(_pills)
	order.append(_change)
	if _mode == "menu":
		order.append(_welcome_option)
		order.append(_install)
	else:
		order.append(_cancel)
	order.append(_exit)
	for i in order.size():
		var here := order[i]
		here.focus_next = here.get_path_to(order[(i + 1) % order.size()])
		here.focus_previous = here.get_path_to(order[posmod(i - 1, order.size())])
	_exit.focus_neighbor_top = _exit.get_path_to(_install if _mode == "menu" else _cancel)
	_exit.focus_neighbor_left = _exit.get_path_to(_install if _mode == "menu" else _cancel)


# ---------------------------------------------------------------- state

## Everything that shows state, redrawn from the fields: language, folder check, mode, notices.
func _apply() -> void:
	_title.text = _strings.t("INSTALL MENU")
	if _exit.art == null:
		_exit.text = _strings.t("EXIT") # The ordinary tab carries its label in its texture.
	_say(_welcome, func(words: Strings) -> String:
		return words.t("Welcome aboard! Let's get everything ready. Just a little preparation, and you'll be all set to enjoy AQUARIUM!"))
	_apply_heading(_folder_heading, "Game Folder")
	_apply_heading(_language_heading, "Language")
	_apply_heading(_install_heading, "Install")
	for text: ConfigText in [_welcome, _path, _status, _need_label, _need_value, _free_label, _free_value, _stage, _percent, _legal, _link]:
		text.language = language
	for button: Control in [_change, _install, _cancel, _exit, _welcome_option]:
		button.language = language
	for index in _pills.size():
		Widgets.set_chosen(_pills[index], language == ["jp", "en"][index])
	var state: String = _result.state
	_path.rivals = {} if state != "none" else {"en": _english.t("No folder chosen yet."), "jp": _japanese.t("No folder chosen yet.")}
	_path.style = "path" if state != "none" else "muted"
	_fit_path()
	_status.style = _status_text(_strings)[1]
	_say(_status, func(words: Strings) -> String: return _status_text(words)[0])
	_say(_change, func(words: Strings) -> String:
		return words.t("Choose folder..." if _folder.is_empty() else "Change folder..."))
	_say(_need_label, func(words: Strings) -> String: return words.t("Space needed"))
	_say(_free_label, func(words: Strings) -> String: return words.t("Free space"))
	_need_value.text = FolderCheck.gigabytes(_result.need) if _result.has("need") else "—"
	_free_value.text = FolderCheck.gigabytes(_result.have) if _result.has("have") else "—"
	_say(_welcome_option, func(words: Strings) -> String: return words.t("Show a welcome scene while installing"))
	_welcome_option.visible = welcome_available
	_say(_install, func(words: Strings) -> String: return words.t("INSTALL"))
	_say(_cancel, func(words: Strings) -> String: return words.t("Cancel"))
	_say(_legal, func(words: Strings) -> String: return "   ".join(words.legal_lines()))
	_say(_link, func(words: Strings) -> String: return words.legal().get("link_text", ""))
	_picker.title = _strings.t("Original AQUARIUM folder")
	_picker.ok_button_text = _strings.t("Use this folder")
	var busy := _mode != "menu"
	_setup_box.visible = not busy
	_progress_box.visible = busy
	_install.visible = not busy
	_cancel.visible = busy
	_cancel.set_enabled(_mode == "installing")
	_change.set_enabled(not busy)
	_install.set_enabled(not busy and state == "ok" and _startup_block.is_empty())
	_arrange() # texts changed length: the footer's height and focus links follow


func _apply_heading(node: Heading, msgid: String) -> void:
	var pair := _strings.heading_forms(msgid)
	node.set_texts(pair[0], pair[1], language)


## Sets a text in the current language and tells it its other-language form, so that the layout keeps the
## room of the larger and nothing moves when the language changes (as in CONFIG).
func _say(node: Control, make: Callable) -> void:
	node.text = make.call(_strings)
	node.rivals = {"en": make.call(_english), "jp": make.call(_japanese)}


## [text, style] for the line under the folder.
func _status_text(words: Strings) -> Array:
	if not _startup_block.is_empty():
		return [words.t(_startup_block), "error"]
	if not _notice.is_empty():
		return [_notice, "error" if _notice_is_error else "muted"]
	match str(_result.state):
		"ok":
			return [words.t("Found it! Aquarium.exe and %d archives.") % _result.count, "status"]
		"no_exe":
			return [words.t("That folder has no Aquarium.exe."), "error"]
		"missing_pac":
			return [words.t("That folder is missing %s.") % _result.file, "error"]
		"no_space":
			return [words.t("Not enough free space: %s needed, %s free.") % [FolderCheck.gigabytes(_result.need), FolderCheck.gigabytes(_result.have)], "error"]
	return [words.t("Choose the folder with Aquarium.exe and the PAC files."), "muted"]


## A long path keeps its end (the folder's own name) and loses its start.
func _fit_path() -> void:
	if _path == null or _field.size.x <= 0.0:
		return
	var room := _field.size.x - 52.0
	var full := _folder if str(_result.state) != "none" else _strings.t("No folder chosen yet.")
	_path.text = full
	var cut := 0
	while _path.measure(_path.text, language).x > room and cut < full.length() - 4:
		cut += 1
		_path.text = ("…" if language == "jp" else "...") + full.substr(cut)
	_path.size = Vector2(minf(_path.custom_minimum_size.x, room), _path.custom_minimum_size.y)
	_path.position = Vector2(26.0, (_field.size.y - _path.size.y) / 2.0 - 2.0)


func _set_language(code: String) -> void:
	if code == language:
		_apply()
		return
	language = code
	_strings = Strings.new(code)
	if not _notice.is_empty() and not _notice_is_error:
		_notice = _strings.t("A previous installation was interrupted. Install again to finish it: what was already unpacked is kept.")
	_apply()
	language_changed.emit(code)


func _choose_folder(directory: String) -> void:
	_set_folder(directory)
	_apply()


func _set_folder(directory: String) -> void:
	_folder = directory
	if _notice_is_error:
		_notice = ""
		_notice_is_error = false
	var space := FolderCheck.space_left(_target if not _target.is_empty() else "user://")
	_result = FolderCheck.check(directory, space, _target, _repair_title)
	if not _result.has("have"):
		_result.have = space


func _open_picker() -> void:
	if not _folder.is_empty():
		_picker.current_dir = _folder
	_picker.popup_centered()


## Shows a state without a real folder: the gallery and the tests.
func preview(folder: String, result: Dictionary) -> void:
	_folder = folder
	_result = result
	_notice = ""
	_apply()


# ---------------------------------------------------------------- install

func _start() -> void:
	if _mode != "menu" or str(_result.state) != "ok" or not _startup_block.is_empty():
		return
	if not _job.start(_folder, _target, _repair_title):
		_show_error("start", "")
		return
	_mode = "installing"
	_notice = ""
	_notice_is_error = false
	_last_stage = ""
	_bar.restart()
	_apply()
	_cancel.grab_focus.call_deferred()


func _process(_delta: float) -> void:
	if _mode != "installing" and _mode != "stopping":
		return
	var now := _job.snapshot()
	_bar.value = now.fraction
	_percent.text = "%d%%" % floori(now.fraction * 100.0)
	var stage := _stage_text(now)
	if stage != _last_stage:
		_last_stage = stage
		_stage.text = stage
	if now.done:
		_job.collect()
		_finished(now)


func _stage_text(now: Dictionary) -> String:
	if _mode == "stopping":
		return _strings.t("Stopping...")
	match str(now.stage):
		"check":
			return _strings.t("Checking the original files...")
		"unpack":
			return _strings.t("Unpacking %s...") % now.detail
		"title":
			return _strings.t("Preparing the title screen...")
		"story":
			return _strings.t("Preparing the story...")
		"finish":
			return _strings.t("Finishing...")
		"done":
			return _strings.t("Ready!")
	return _strings.t("Checking the original files...")


func _finished(now: Dictionary) -> void:
	if now.ok:
		_mode = "leaving"
		_stage.text = _strings.t("Ready!")
		_percent.text = "100%"
		_bar.value = 1.0
		_leave()
		return
	_mode = "menu"
	if _quit_after_stop:
		_quit()
		return
	if now.code == "cancelled":
		_notice = _strings.t("The installation was cancelled.") + " " \
			+ _strings.t("What was already unpacked is kept, and the next installation goes on from there.")
		_notice_is_error = false
		_apply()
		_install.grab_focus.call_deferred()
		return
	_set_folder(_folder) # the folder may be what went away
	_apply()
	_show_error(str(now.code), str(now.error), str(now.message))


func _quit() -> void:
	if quit_program.is_valid():
		quit_program.call()
	else:
		get_tree().quit()


func _leave() -> void:
	_cancel.set_enabled(false)
	var fade := create_tween()
	fade.tween_interval(0.3)
	fade.tween_property(_curtain, "modulate:a", 1.0, LEAVE)
	await fade.finished
	installed.emit()


func _ask_stop() -> void:
	if _mode != "installing":
		return
	_window.ask(_strings.t("Stop the installation?"),
		_strings.t("What was already unpacked is kept, and the next installation goes on from there."),
		[{"id": "stop", "text": _strings.t("YES")}, {"id": "keep", "text": _strings.t("NO")}], "keep", "keep", language)


func _ask_exit() -> void:
	_window.ask(_strings.t("Exit AQUARIUM?"),
		_strings.t("What was already unpacked is kept, and the next installation goes on from there.") if _mode == "installing" else "",
		[{"id": "exit", "text": _strings.t("YES")}, {"id": "stay", "text": _strings.t("NO")}], "stay", "stay", language)


func _stop(then_quit: bool) -> void:
	_quit_after_stop = then_quit
	if _mode == "installing":
		_mode = "stopping"
		_job.stop()
		_apply()
	elif then_quit:
		_quit()


func _show_error(code: String, detail: String, message := "") -> void:
	_window.set_meta("details", "%s\n%s\n%s" % [code, detail, message])
	_window.ask(_strings.t("The installation stopped."), _reason(code, detail),
		[{"id": "retry", "text": _strings.t("Retry"), "kind": "small"},
		{"id": "folder", "text": _strings.t("Change folder..."), "kind": "small"},
		{"id": "copy", "text": _strings.t("Copy details"), "kind": "small"}], "retry", "close", language)


func _reason(code: String, detail: String) -> String:
	match code:
		"source":
			return _strings.t("The folder is no longer usable. Choose it again.")
		"missing":
			return _strings.t("%s is missing.") % detail
		"open":
			return _strings.t("%s could not be opened.") % detail
		"corrupt":
			return _strings.t("%s is damaged or from another version.") % detail
		"space":
			return _strings.t("Not enough free space.")
		"write":
			return _strings.t("Could not write to the game data folder.")
		"extract":
			return _strings.t("Could not unpack %s.") % detail
		"title":
			return _strings.t("Could not prepare the title screen.")
		"story":
			return _strings.t("Could not prepare the story.")
		"finish":
			return _strings.t("Could not finish the installation.")
	return _strings.t("Could not start the installation.")


func _answered(id: String) -> void:
	match id:
		"stop":
			_stop(false)
		"exit":
			_stop(true)
		"retry":
			_start()
		"folder":
			_open_picker()
		"copy":
			DisplayServer.clipboard_set(str(_window.get_meta("details", "")))
			_notice = _strings.t("Copied.")
			_notice_is_error = false
			_apply()
		"close":
			_notice = _strings.t("The installation stopped.")
			_notice_is_error = true
			_apply()


# ---------------------------------------------------------------- input and feel

## Controls built at the window's origin before their first layout can catch a pointer parked at (0, 0)
## and keep reporting "hovered" until the mouse next moves. Asking the viewport to re-evaluate the pointer
## once layout is done clears it (E2 report).
func _settle_pointer() -> void:
	await get_tree().process_frame
	if is_inside_tree():
		get_viewport().update_mouse_cursor_state()


func _first_focus() -> Control:
	if _mode != "menu":
		return _cancel
	return _install if not _install.disabled else _change


func _input(event: InputEvent) -> void:
	if not visible or _window.visible or _mode == "leaving":
		return
	if InputEvents.is_cancel(event):
		get_viewport().set_input_as_handled()
		_audio.cancel()
		if _mode == "installing":
			_ask_stop()
		elif _mode == "menu":
			_ask_exit()
		return
	# keyboard and controller: the first direction or accept picks up focus on the main action
	if get_viewport().gui_get_focus_owner() != null:
		return
	for action: String in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_focus_next", "ui_accept"]:
		if event.is_action_pressed(action):
			_first_focus().grab_focus()
			get_viewport().set_input_as_handled()
			return


func _link_input(event: InputEvent) -> void:
	if InputEvents.is_primary(event):
		_audio.select()
		OS.shell_open(_strings.legal().get("link_url", ""))


## The original menus' entrance (CONFIG): the bars go from transparent to opaque in `ticks` steps of the
## menu speed, the title slides in like the tab bar (45 px) and EXIT rises like the system bar (46 px).
func _enter() -> void:
	var ticks := BarMotion.ticks(MENU_SPEED)
	var parts: Array[Control] = [_sheet, _body, _title, _footer, _exit]
	var title_x := _title.position.x
	var exit_y := _exit.position.y
	var step := func(elapsed: float) -> void:
		var alpha := maxi(1, floori(clampf(elapsed, 0.0, ticks) * 256.0 / ticks)) / 256.0
		for part: Control in parts:
			part.modulate.a = alpha
		var remaining := 1.0 - BarMotion.travel(floorf(elapsed), ticks)
		_title.position.x = title_x + PcTabGroup.entrance_offset(elapsed, ticks)
		_exit.position.y = exit_y + int(46.0 * remaining)
	step.call(0.0)
	var tween := create_tween()
	tween.tween_method(step, 0.0, float(ticks), ticks / 60.0)


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST:
		return
	if _mode == "installing" or _mode == "stopping":
		# closing the window stops the install at the next file and quits once it has (never blocking)
		_stop(true)
	else:
		_quit()


func _enter_tree() -> void:
	get_tree().auto_accept_quit = false


func _exit_tree() -> void:
	get_tree().auto_accept_quit = true
	_job.stop()
	if _job.running():
		_unfinished.append(_job) # kept alive until its thread ends at the next file; never waited on here
	else:
		_job.collect()
	var window := get_window()
	if not _saved_window.is_empty() and window != null:
		# changing the scaling emits size_changed: without this, _fit_window would undo the restore
		if window.size_changed.is_connected(_fit_window):
			window.size_changed.disconnect(_fit_window)
		window.content_scale_aspect = _saved_window.aspect
		window.content_scale_size = _saved_window.size
	Theme_.release()
