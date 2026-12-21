extends RefCounted

const FramePage := preload("frame_page.gd")
const Haptics := preload("haptics.gd")
const FrameImage := preload("frame_image.gd")
const DEFAULTS := {"panel_reveal": "hold", "hold_ms": 450, "advance": "native",
	"touch_targets": "roomy", "panel_size": "large",
	"frame_mode": "black", "frame_color": "#addff3", "frame_theme": "",
	"frame_payload": "", "frame_format": "", "haptic_interface": 0, "haptic_story": 0, "text_scale": 1.0,
	"reading_palette": "original", "reduce_motion": false, "reduce_flashes": false}
const ACCESS_KEYS := ["text_scale", "reading_palette", "reduce_motion", "reduce_flashes"]
var _api: RefCounted
var _prefs := DEFAULTS.duplicate()
var _subtab := 0
var _supports_layout := false
var _supports_frame := false
var _supports_haptics := false
var _supports_accessibility := false
var _haptics := Haptics.new()
var _frame_cache := {}
var _frame_texture: ImageTexture


func activate(api: RefCounted) -> bool:
	var capabilities: PackedStringArray = api.capabilities()
	for capability: String in ["ui.config_pages", "story.touch_policy", "ui.kit", "mod.data"]:
		if capability not in capabilities:
			return false
	_api = api
	_supports_layout = "story.touch_layout" in capabilities
	_supports_frame = "presentation.window_frames" in capabilities
	_supports_haptics = "input.feedback" in capabilities
	_supports_accessibility = "story.accessibility" in capabilities
	_restore()
	if _supports_haptics and (not api.register_feedback_listener(_on_feedback) or
			not api.register_service("haptics", 1, _request_haptic)):
		return false
	if _supports_accessibility and not api.register_story_accessibility("reading", _accessibility):
		return false
	var own_prefix: String = api.mod_id() + "/"
	if _prefs.frame_theme.is_empty() or (_prefs.frame_theme.begins_with(own_prefix) and
			_prefs.frame_theme != own_prefix + FramePage.TITLE_ART):
		_prefs.frame_theme = own_prefix + FramePage.TITLE_ART
	if _supports_frame and (not FramePage.register(api) or not api.register_window_frame_policy("margins", _frame_policy)):
		return false
	if not api.register_story_touch_policy("touch", _touch_policy):
		return false
	var registered: bool
	if "ui.config_restore" in capabilities:
		registered = api.register_config_page("QoL", _page, 1, _restore_defaults)
	else:
		registered = api.register_config_page("QoL", _page)
	return registered and api.register_settings_page(_page)


func _restore() -> void:
	var result: Dictionary = _api.read_data()
	if result.error != OK:
		return
	var data: Variant = JSON.parse_string(result.data.get_string_from_utf8())
	if not data is Dictionary or (data.get("schema") != 1 and data.get("schema") != 2 and data.get("schema") != 3):
		return
	_prefs.advance = "dialogue_only" if data.get("advance") == "dialogue_only" else "native"
	var ms: Variant = data.get("hold_ms")
	if ms == 350 or ms == 450 or ms == 650:
		_prefs.hold_ms = int(ms)
	if data.get("touch_targets") in ["native", "roomy"]:
		_prefs.touch_targets = data.touch_targets
	if data.get("panel_size") in ["native", "large"]:
		_prefs.panel_size = data.panel_size

	if data.get("frame_mode") in FramePage.MODES:
		_prefs.frame_mode = data.frame_mode
	var color: Variant = data.get("frame_color")
	if color is String and color.length() == 7 and color.begins_with("#") and Color.html_is_valid(color):
		_prefs.frame_color = color
	var theme: Variant = data.get("frame_theme")
	if theme is String and theme.length() <= 180:
		_prefs.frame_theme = theme
	if data.get("frame_format") in ["png", "jpg"]:
		var payload: Variant = data.get("frame_payload")
		if payload is String and payload.length() <= FrameImage.MAX_STORED * 4 / 3 + 4:
			_prefs.frame_payload = payload
			_prefs.frame_format = data.frame_format

	for key in ["haptic_interface", "haptic_story"]:
		if data.get(key) in [0, 35, 65, 100]:
			_prefs[key] = int(data[key])

	var text_scale: Variant = data.get("text_scale")
	if (text_scale is float or text_scale is int) and float(text_scale) in [1.0, 1.15, 1.3]:
		_prefs.text_scale = float(text_scale)
	if data.get("reading_palette") in ["original", "dark", "light"]:
		_prefs.reading_palette = data.reading_palette
	elif data.get("reading_plate") == true:
		_prefs.reading_palette = "dark"
	for key in ["reduce_motion", "reduce_flashes"]:
		if data.get(key) is bool:
			_prefs[key] = data[key]


func _accessibility() -> Dictionary:
	var result := {}
	for key: String in ACCESS_KEYS:
		result[key] = _prefs[key]
	return result


## Published as a Callable: no hardware override, exact-timing queue, or arbitrary strength.
func _request_haptic(category: String, pattern: String) -> bool:
	var target: Dictionary = _api.feedback_target()
	var action := Haptics.service_action(category, pattern, target)
	if action.is_empty():
		return false
	target.merge({"category": category, "action": action})
	return _haptics.feedback(target, _prefs)


func _on_feedback(event: Dictionary) -> void:
	_haptics.feedback(event, _prefs)


func _save_preferences(next: Dictionary) -> bool:
	var payload := next.duplicate()
	payload["schema"] = 3
	if _api.write_data(JSON.stringify(payload).to_utf8_buffer()) != OK:
		return false
	var frame_changed := false
	for key: String in ["frame_mode", "frame_theme", "frame_color", "frame_payload", "frame_format"]:
		frame_changed = frame_changed or next.get(key) != _prefs.get(key)
	if next.haptic_interface != _prefs.haptic_interface or next.haptic_story != _prefs.haptic_story:
		_haptics.stop()
	var access_changed := false
	for key: String in ACCESS_KEYS:
		access_changed = access_changed or _prefs[key] != next[key]
	_prefs = next
	if _supports_accessibility and access_changed:
		_api.refresh_story_accessibility()
	if _supports_frame and frame_changed:
		if _prefs.frame_mode != "image" or _frame_cache.get("payload") != _prefs.frame_payload \
				or _frame_cache.get("format") != _prefs.frame_format:
			_frame_texture = null
			_frame_cache.clear()
		_api.refresh_window_frame()
	return true


func _restore_defaults() -> bool:
	var defaults := DEFAULTS.duplicate()
	defaults.frame_theme = _api.mod_id() + "/" + FramePage.TITLE_ART
	return _save_preferences(defaults)


func _touch_policy() -> Dictionary:
	var policy := {}
	for key: String in ["panel_reveal", "hold_ms", "advance", "touch_targets", "panel_size"]:
		policy[key] = _prefs[key]
	return policy


func _frame_policy() -> Dictionary:
	match _prefs.frame_mode:
		"solid":
			return {"color": Color.from_string(_prefs.frame_color, Color.BLACK)}
		"theme":
			return {"theme": _prefs.frame_theme}
		"image":
			if _frame_cache.is_empty():
				_frame_cache = {"payload": _prefs.frame_payload, "format": _prefs.frame_format}
				_frame_texture = FrameImage.texture(_prefs.frame_format, _prefs.frame_payload)
			if _frame_texture != null:
				return {"texture": _frame_texture, "color": Color.BLACK, "fit": "cover"}
	return {}


func _read_prefs() -> Dictionary:
	return _prefs


func _page(context := {}) -> Control:
	var jp: bool = context.get("language") == "jp"
	var ui: RefCounted = _api.ui()
	if not _supports_layout:
		var legacy := _content(ui, jp, context.get("host_restore", false))
		legacy.theme = ui.make_theme()
		return legacy
	var shell := VBoxContainer.new()
	shell.theme = ui.make_theme()
	shell.add_theme_constant_override("separation", 18)
	var navigation := VBoxContainer.new()
	navigation.add_theme_constant_override("separation", 14)
	shell.add_child(navigation)
	var tabs := HBoxContainer.new()
	tabs.name = "QoLSections"
	tabs.custom_minimum_size.y = 54
	tabs.add_theme_constant_override("separation", 10)
	navigation.add_child(tabs)
	var rule := ColorRect.new()
	rule.color = Color("#fac3d5")
	rule.custom_minimum_size.y = 2
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	navigation.add_child(rule)
	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shell.add_child(body)
	var buttons: Array[Button] = []
	var group := ButtonGroup.new()
	var sections := ["touch"]
	var names := ["タッチ"] if jp else ["Touch"]
	if _supports_frame:
		sections.append("frames")
		names.append("枠" if jp else "Frames")
	if _supports_haptics:
		sections.append("haptics")
		names.append("振動" if jp else "Haptics")
	if _supports_accessibility:
		sections.append("accessibility")
		names.append("読みやすさ" if jp else "Accessibility")
	var select_page := func(index: int) -> void:
		_subtab = index
		for child: Node in body.get_children():
			body.remove_child(child)
			child.queue_free()
		for i in buttons.size():
			buttons[i].set_pressed_no_signal(i == index)
			ui.set_tab_selected(buttons[i], i == index)
		var host_restore: bool = context.get("host_restore", false)
		match sections[index]:
			"frames":
				body.add_child(FramePage.make(_api, jp, _read_prefs, _save_preferences, _frame_policy, _restore_defaults, host_restore))
			"haptics":
				body.add_child(_haptics_page(ui, jp, host_restore))
			"accessibility":
				body.add_child(_accessibility_page(ui, jp, host_restore))
			_:
				body.add_child(_content(ui, jp, host_restore))
	for i in names.size():
		var button: Button = ui.make_option(names[i], select_page.bind(i))
		button.toggle_mode = true
		button.button_group = group
		tabs.add_child(button)
		buttons.append(button)
	select_page.call(clampi(_subtab, 0, names.size() - 1))
	return shell


func _accessibility_page(ui: RefCounted, jp: bool, host_restore: bool) -> Control:
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 70)
	var left := _column(cols)
	var right := _column(cols)
	left.add_child(ui.make_section("文字と操作" if jp else "Text and controls"))
	right.add_child(ui.make_section("動きと点滅" if jp else "Motion and flashes"))
	var status := _label(ui, "", 24)
	var options := ["オフ", "オン"] if jp else ["Off", "On"]
	_access_selector(left, ui, status, jp, "text_scale", "会話の文字サイズ" if jp else "Dialogue size",
		["100%", "115%", "130%"], [1.0, 1.15, 1.3])
	_access_selector(left, ui, status, jp, "reading_palette", "会話の配色" if jp else "Dialogue palette",
		["標準", "紺色", "アイボリー"] if jp else ["Original", "Navy", "Ivory"],
		["original", "dark", "light"])
	_access_selector(right, ui, status, jp, "reduce_motion", "画面の揺れを抑える" if jp else "Reduce camera shakes", options, [false, true])
	_access_selector(right, ui, status, jp, "reduce_flashes", "画面の閃光を抑える" if jp else "Dim stage flashes", options, [false, true])
	right.add_child(_label(ui, "演出のタイミングと動画は変更しません。" if jp else
		"These options keep story timing intact and do not change movies.", 24))
	if not host_restore:
		right.add_child(ui.make_option("初期設定に戻す" if jp else "Restore defaults", func() -> void:
			if _restore_defaults():
				for pane: VBoxContainer in [left, right]:
					for child: Node in pane.get_children():
						if child is OptionButton:
							child.select(0)
			else:
				status.text = "設定を保存できませんでした。" if jp else "Could not save preferences."))
	right.add_child(status)
	return cols


func _access_selector(pane: VBoxContainer, ui: RefCounted, status: Label, jp: bool, key: String,
		caption: String, labels: Array, values: Array) -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 7)
	block.add_child(_label(ui, caption, 26))
	var selector: OptionButton = ui.make_selector()
	selector.name = key
	selector.accessibility_name = caption
	for label: String in labels:
		selector.add_item(label)
	selector.select(values.find(_prefs[key]))
	selector.item_selected.connect(func(index: int) -> void:
		var next := _prefs.duplicate()
		next[key] = values[index]
		if _save_preferences(next):
			status.text = ""
		else:
			status.text = "設定を保存できませんでした。" if jp else "Could not save preferences."
			selector.select(values.find(_prefs[key])))
	block.add_child(selector)
	pane.add_child(block)


func _haptics_page(ui: RefCounted, jp: bool, host_restore: bool) -> Control:
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 70)
	var form := _column(cols)
	var guide := _column(cols)
	form.add_child(ui.make_section("振動フィードバック" if jp else "Haptic feedback"))
	guide.add_child(ui.make_section("対応機器" if jp else "Supported devices"))
	guide.add_child(_label(ui, ("タッチ操作では端末、コントローラー操作では対応するコントローラーが振動します。"
		+ "マウスやキーボードでは振動しません。") if jp else
		"Touch uses the phone; gamepad input uses that controller. Mouse and keyboard do not vibrate.", 25))
	guide.add_child(_label(ui, "物語の振動は画面の揺れに連動します。スキップ中とロード時は振動しません。" if jp else
		"Story feedback follows authored screen shakes. Skip and loading do not trigger it.", 25))
	var status := _label(ui, "", 25)
	var picks := {}
	var levels := [0, 35, 65, 100]
	var refresh := func() -> void:
		for key: String in picks:
			picks[key].select(levels.find(_prefs[key]))
	var labels := ["オフ", "弱", "中", "強"] if jp else ["Off", "Low", "Medium", "High"]
	for key: String in ["haptic_interface", "haptic_story"]:
		var caption := ("インターフェース" if jp else "Interface") if key == "haptic_interface" else ("物語" if jp else "Story")
		form.add_child(_label(ui, caption, 27))
		var choice: OptionButton = ui.make_selector()
		choice.name = "InterfaceIntensity" if key == "haptic_interface" else "StoryIntensity"
		choice.accessibility_name = caption
		for label: String in labels:
			choice.add_item(label)
		picks[key] = choice
		form.add_child(choice)
		choice.item_selected.connect(func(index: int) -> void:
			var next := _prefs.duplicate()
			next[key] = levels[index]
			status.text = "" if _save_preferences(next) else ("設定を保存できませんでした。" if jp else "Could not save preferences.")
			refresh.call())
	var test := Button.new()
	test.theme = ui.make_theme()
	test.text = "振動を試す" if jp else "Test vibration"
	test.custom_minimum_size = Vector2(220, 52)
	test.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	test.pressed.connect(func() -> void:
		var target: Dictionary = _api.feedback_target()
		var prefs := {"haptic_interface": maxi(_prefs.haptic_interface, _prefs.haptic_story)}
		if prefs.haptic_interface == 0:
			status.text = "振動をオンにしてください。" if jp else "Enable one type of feedback to try it."
			return
		if target.get("input") not in ["controller", "touch"]:
			status.text = "タッチ操作かコントローラーでお試しください。" if jp else "Try with touch or a controller."
			return
		target.merge({"category": "interface", "action": "confirm"})
		_haptics.feedback(target, prefs)
		status.text = "振動には対応機器が必要です。" if jp else "Your device needs to support vibration.")
	form.add_child(test)
	if not host_restore:
		form.add_child(ui.make_option("初期設定に戻す" if jp else "Restore defaults", func() -> void:
			status.text = "" if _restore_defaults() else ("設定を保存できませんでした。" if jp else "Could not save preferences.")
			refresh.call()))
	form.add_child(status)
	refresh.call()
	return cols


func _content(ui: RefCounted, jp: bool, host_restore: bool) -> Control:
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 70)
	var form := _column(cols)
	var guide := _column(cols)
	form.add_child(ui.make_section("タッチ操作" if jp else "Touch controls"))
	guide.add_child(ui.make_section("パネルを開く" if jp else "Open a panel"))
	guide.add_child(_label(ui, "左下にクイック設定。右端にセーブ。右下に物語の操作。" if jp else
		"Lower left: Quick Config. Right edge: Save. Lower right: Story controls.", 26))
	_add_guide(guide, ui, "長押し" if jp else "Touch and hold",
		"長押しで開いたら、指を離してから操作します。" if jp else
		"Hold the edge until the ring fills. Lift your finger before using a control.")
	if _supports_layout:
		_add_guide(guide, ui, "タッチ補助" if jp else "Touch assistance",
			"パネルの配置はそのまま、ボタンやスライダーを大きくできます。" if jp else
			"Enlarged controls keep the original panel layout. Touch assistance also shortens flick shortcuts.")
	var status := _label(ui, "", 25)
	var picks := {}
	var refresh := func() -> void:
		for key: String in picks:
			for item: Dictionary in picks[key]:
				ui.set_tab_selected(item.button, item.value == _prefs[key])
	var save := func(next: Dictionary) -> void:
		if _save_preferences(next):
			status.text = ""
		else:
			status.text = "設定を保存できませんでした。" if jp else "Could not save the touch preferences."
		refresh.call()
	_add_options(form, ui, picks, save, "hold_ms", "長押しの時間" if jp else "Hold duration",
			["0.35 s", "0.45 s", "0.65 s"], [350, 450, 650])
	_add_options(form, ui, picks, save, "advance", "タップで読み進める" if jp else "Tap to advance",
			["画面", "テキスト欄のみ"] if jp else ["Anywhere", "Textbox only"], ["native", "dialogue_only"])
	if _supports_layout:
		_add_options(form, ui, picks, save, "touch_targets", "タッチ補助" if jp else "Touch assistance",
				["標準", "有効"] if jp else ["Original", "Enabled"], ["native", "roomy"])
		_add_options(form, ui, picks, save, "panel_size", "パネル操作部の大きさ" if jp else "Panel control size",
				["標準", "拡大"] if jp else ["Original", "Enlarged"], ["native", "large"])
	if not host_restore:
		var reset: BaseButton = ui.make_option("初期設定に戻す" if jp else "Restore defaults",
				func() -> void: save.call(DEFAULTS.duplicate()))
		reset.custom_minimum_size = Vector2(220, 48)
		reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		form.add_child(reset)
	form.add_child(status)
	refresh.call()
	return cols


func _column(parent: HBoxContainer) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 26)
	parent.add_child(column)
	return column


func _label(ui: RefCounted, text: String, font_size: int) -> Label:
	var label: Label = ui.make_label(text)
	label.add_theme_font_size_override("font_size", font_size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _add_guide(parent: VBoxContainer, ui: RefCounted, title: String, detail: String) -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 7)
	block.add_child(_label(ui, title, 29))
	block.add_child(_label(ui, detail, 24))
	parent.add_child(block)


func _add_options(parent: VBoxContainer, ui: RefCounted, picks: Dictionary, save: Callable,
		key: String, title: String, captions: Array, values: Array) -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 9)
	block.add_child(_label(ui, title, 27))
	var options := HBoxContainer.new()
	options.add_theme_constant_override("separation", 12)
	block.add_child(options)
	var group := ButtonGroup.new()
	var items: Array = []
	for index in captions.size():
		var value: Variant = values[index]
		var button: Button = ui.make_option(captions[index], func() -> void:
			var next := _prefs.duplicate()
			next[key] = value
			save.call(next))
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size.y = 56
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		options.add_child(button)
		items.append({"button": button, "value": value})
	picks[key] = items
	parent.add_child(block)
